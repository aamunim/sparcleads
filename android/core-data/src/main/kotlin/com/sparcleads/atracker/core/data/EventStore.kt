package com.sparcleads.atracker.core.data

import android.content.Context
import com.sparcleads.atracker.core.model.EventBox
import com.sparcleads.atracker.core.model.EventDetail
import com.sparcleads.atracker.core.model.EventOffline
import com.sparcleads.atracker.core.model.LookupItem
import com.sparcleads.atracker.core.model.SavedEvent
import com.sparcleads.atracker.core.model.WaitingCapture
import java.io.File
import java.security.MessageDigest
import java.time.Instant
import java.util.UUID
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject

/** Whose events these are: one person in one institution. */
data class EventOwner(val userId: String, val institutionId: String)

/**
 * Events and the leads captured without internet (§6.5.4, D319), one encrypted file per person and
 * institution. Leads that were not sent yet stay on the phone through a sign-out, unreadable, and
 * go up when the same person signs in again: nothing a visitor told us is thrown away.
 */
class EventStore private constructor(context: Context) {
    private val app = context.applicationContext
    private val dir = File(app.filesDir, "events")
    private val sealed = SealedFile("event_store")
    private val json = Json { ignoreUnknownKeys = true }
    private val prefs = app.getSharedPreferences("event_owner", Context.MODE_PRIVATE)
    private val sending = Mutex()
    private val state = MutableStateFlow(EventBox())

    /** The current owner's events and waiting leads. */
    val box: StateFlow<EventBox> = state

    /** Who used the app last; known without internet, null after a sign-out. */
    val owner: EventOwner?
        get() {
            val user = prefs.getString("user", null) ?: return null
            val inst = prefs.getString("institution", null) ?: return null
            return EventOwner(user, inst)
        }

    init {
        load()
    }

    private fun file(o: EventOwner): File {
        val hash = MessageDigest.getInstance("SHA-256").digest("${o.userId}|${o.institutionId}".toByteArray())
        return File(dir, hash.joinToString("") { "%02x".format(it) }.take(32) + ".bin")
    }

    @Synchronized
    private fun load() {
        state.value = owner?.let { sealed.read(file(it)) }
            ?.let { runCatching { json.decodeFromString(EventBox.serializer(), it) }.getOrNull() } ?: EventBox()
    }

    @Synchronized
    private fun change(block: (EventBox) -> EventBox) {
        val o = owner ?: return
        val next = block(state.value)
        if (next == state.value) return
        sealed.write(file(o), json.encodeToString(EventBox.serializer(), next))
        state.value = next
    }

    /** The app was opened by this person in this institution. */
    @Synchronized
    fun open(userId: String, institutionId: String) {
        if (owner == EventOwner(userId, institutionId)) return
        prefs.edit().putString("user", userId).putString("institution", institutionId).commit()
        load()
    }

    @Synchronized
    fun signedOut() {
        prefs.edit().clear().commit()
        state.value = EventBox()
    }

    fun putEvent(event: EventDetail, courses: List<LookupItem>) =
        change { EventOffline.putEvent(it, SavedEvent(event, courses), Instant.now()) }

    fun event(id: String): SavedEvent? = state.value.events.firstOrNull { it.event.id == id }

    /** Keeps the lead on the phone. Throws when the phone could not save it, so the form is not cleared. */
    fun add(event: EventDetail, body: JsonObject, clientId: String) {
        checkNotNull(owner) { "Sign in first." }
        change {
            it.copy(waiting = it.waiting + WaitingCapture(clientId, event.id, event.name, Instant.now().toString(), body))
        }
        wake?.invoke(app)
    }

    fun remove(clientId: String) = change { b -> b.copy(waiting = b.waiting.filter { it.clientId != clientId }) }

    private fun refuse(clientId: String, why: String) =
        change { b -> b.copy(waiting = b.waiting.map { if (it.clientId == clientId) it.copy(error = why) else it }) }

    /**
     * Sends what waits, oldest first. Stops at the first sign that there is no internet; a lead the
     * server does not accept stays on the phone with the reason. True when nothing is left to try.
     */
    suspend fun send(repo: LeadRepository, userId: String?): Boolean = sending.withLock {
        val o = owner ?: return@withLock true
        if (userId != o.userId) return@withLock true
        for (w in state.value.waiting) {
            if (owner != o) return@withLock true
            repo.eventCapture(w.eventId, w.payload()).onSuccess {
                if (it.ok) remove(w.clientId) else refuse(w.clientId, "")
            }.onFailure {
                if (it !is UserFacingException) return@withLock false
                refuse(w.clientId, it.message.orEmpty())
            }
        }
        true
    }

    companion object {
        /** Set by the app: starts the background job that sends the leads when there is internet. */
        @Volatile
        var wake: ((Context) -> Unit)? = null

        @Volatile
        private var instance: EventStore? = null

        fun get(context: Context): EventStore = instance ?: synchronized(this) {
            instance ?: EventStore(context).also { instance = it }
        }

        fun newId(): String = UUID.randomUUID().toString()
    }
}
