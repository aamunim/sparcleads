package com.sparcleads.atracker.core.data

import android.content.Context
import com.sparcleads.atracker.core.model.WaitingVoice
import java.io.File
import java.security.MessageDigest
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json

/**
 * Voice notes that the server does not have yet (§2.44, D369): one folder per person and institution
 * in the app's own storage, an audio file and a small description for each. They stay through a
 * sign-out and go up when the same person signs in again; the audio is deleted only after the server
 * has confirmed it.
 */
class VoiceStore private constructor(context: Context) {
    private val app = context.applicationContext
    private val root = File(app.filesDir, "voice")
    private val events = EventStore.get(app)
    private val json = Json { ignoreUnknownKeys = true }
    private val sending = Mutex()
    private val state = MutableStateFlow<List<WaitingVoice>>(emptyList())
    private val arrived = MutableStateFlow(0)

    /** Recordings for a call that is not saved yet: lead id to recording ids. */
    private val forCall = mutableMapOf<String, MutableSet<String>>()

    /** The current person's recordings on the phone, oldest first. */
    val waiting: StateFlow<List<WaitingVoice>> = state

    /** Goes up each time the server took a recording, so an open page can load again. */
    val sent: StateFlow<Int> = arrived

    /** Recordings being made; not part of the queue. */
    val drafts: File get() = File(app.cacheDir, "voice-draft").apply { mkdirs() }

    /** Audio that was played, kept for the next time. */
    private val played: File get() = File(app.cacheDir, "voice").apply { mkdirs() }

    init {
        load()
    }

    private fun dir(): File? = events.owner?.let { o ->
        val hash = MessageDigest.getInstance("SHA-256").digest("${o.userId}|${o.institutionId}".toByteArray())
        File(root, hash.joinToString("") { "%02x".format(it) }.take(32)).apply { mkdirs() }
    }

    /** Reads the folder of the person who uses the app now. */
    @Synchronized
    fun load() {
        state.value = dir()?.listFiles { f -> f.extension == "json" }.orEmpty().mapNotNull { f ->
            runCatching { json.decodeFromString(WaitingVoice.serializer(), f.readText()) }.getOrNull()
                ?.takeIf { audio(it.id)?.exists() == true }
        }.sortedBy { it.at }
    }

    @Synchronized
    fun signedOut() {
        forCall.clear()
        played.listFiles()?.forEach { it.delete() }
        drafts.listFiles()?.forEach { it.delete() }
        load()
    }

    /** The audio of a recording that still waits. */
    fun audio(id: String): File? = dir()?.let { File(it, "$id.m4a") }

    @Synchronized
    private fun write(v: WaitingVoice) {
        val d = checkNotNull(dir()) { "Sign in first." }
        val tmp = File(d, "${v.id}.tmp")
        tmp.writeText(json.encodeToString(WaitingVoice.serializer(), v))
        check(tmp.renameTo(File(d, "${v.id}.json"))) { "The file could not be saved." }
        load()
    }

    /** Takes a finished recording into the queue. [leadId] is the lead it is about. */
    @Synchronized
    fun add(recording: File, id: String, leadId: String, context: String, durationSec: Int, at: String) {
        val o = checkNotNull(events.owner) { "Sign in first." }
        val target = checkNotNull(audio(id))
        recording.copyTo(target, overwrite = true)
        write(WaitingVoice(id, leadId, "${o.institutionId}/$leadId", context, durationSec, at))
        recording.delete()
        if (context == "call" || context == "whatsapp") forCall.getOrPut(leadId) { mutableSetOf() } += id
        wake?.invoke(app)
    }

    @Synchronized
    fun remove(id: String) {
        val d = dir() ?: return
        File(d, "$id.json").delete()
        File(d, "$id.m4a").delete()
        load()
    }

    /** Try a refused recording once more. */
    fun again(id: String) {
        state.value.firstOrNull { it.id == id }?.let { write(it.copy(error = null)) }
        wake?.invoke(app)
    }

    /** A new call sheet is open: recordings of an earlier one that was skipped are not about this call. */
    @Synchronized
    fun newCall(leadId: String) {
        forCall.remove(leadId)
    }

    /** The call was saved: its recordings belong to it, wherever they are by now. */
    suspend fun callSaved(repo: LeadRepository, leadId: String, callId: String) {
        val gone = synchronized(this) {
            val ids = forCall.remove(leadId).orEmpty()
            val here = state.value.filter { it.id in ids }
            here.forEach { write(it.copy(callId = callId)) }
            ids - here.map { it.id }.toSet()
        }
        if (gone.isNotEmpty() && repo.voiceLink(gone, callId).isSuccess) arrived.value++
    }

    /**
     * Sends what waits, oldest first. Stops at the first sign that there is no internet; a recording the
     * server does not accept stays on the phone with the reason. True when nothing is left to try.
     */
    suspend fun send(repo: LeadRepository, userId: String?): Boolean = sending.withLock {
        val o = events.owner ?: return@withLock true
        if (userId != o.userId) return@withLock true
        load()
        for (w in state.value.filter { it.error == null }) {
            if (events.owner != o) return@withLock true
            val file = audio(w.id) ?: return@withLock true
            val bytes = withContext(Dispatchers.IO) { runCatching { file.readBytes() }.getOrNull() } ?: continue
            // the upload may have worked last time without the phone hearing back, so the server decides
            val up = repo.voiceUpload(w.path, bytes)
            repo.voiceAdd(w, bytes.size).onSuccess {
                val call = state.value.firstOrNull { it.id == w.id }?.callId
                if (call != null && call != w.callId) repo.voiceLink(setOf(w.id), call)
                withContext(Dispatchers.IO) { runCatching { file.copyTo(File(played, "${w.id}.m4a"), overwrite = true) } }
                if (events.owner == o) remove(w.id)
                arrived.value++
            }.onFailure { e ->
                val upload = up.exceptionOrNull()
                if (e !is UserFacingException || upload is java.io.IOException || SERVER_BUSY.containsMatchIn(upload?.message.orEmpty())) {
                    return@withLock false
                }
                if (events.owner ==
                    o
                ) {
                    write((state.value.firstOrNull { it.id == w.id } ?: w).copy(error = upload?.message ?: e.message.orEmpty()))
                }
            }
        }
        true
    }

    /** The audio to play: from the phone when it is here, else from the server. */
    suspend fun file(repo: LeadRepository, id: String, path: String?): Result<File> = file(id, path) { repo.voiceFile(it) }

    /** A voice note of the support chat (D381); [path] is where it lies in the `feedback` bucket. */
    suspend fun supportFile(repo: LeadRepository, path: String): Result<File> =
        file("support-" + path.substringAfterLast('/').substringBeforeLast('.'), path) { repo.supportDownload(it) }

    private suspend fun file(id: String, path: String?, get: suspend (String) -> Result<ByteArray>): Result<File> {
        audio(id)?.takeIf { it.exists() }?.let { return Result.success(it) }
        val kept = File(played, "$id.m4a")
        if (kept.exists()) return Result.success(kept)
        if (path == null) return Result.failure(IllegalStateException("The recording is not on this phone."))
        return get(path).mapCatching { bytes ->
            withContext(Dispatchers.IO) {
                val all = played.listFiles().orEmpty().sortedBy { it.lastModified() }
                var over = all.sumOf { it.length() } + bytes.size - KEEP_BYTES
                for (f in all) {
                    if (over <= 0) break
                    over -= f.length()
                    f.delete()
                }
                val tmp = File(played, "$id.tmp").apply { writeBytes(bytes) }
                check(tmp.renameTo(kept)) { "The file could not be saved." }
            }
            kept
        }
    }

    companion object {
        private const val KEEP_BYTES = 100L * 1024 * 1024
        private val SERVER_BUSY = Regex("\\((5\\d\\d|429|408|401)\\)")

        /** Set by the app: starts the background job that sends the recordings when there is internet. */
        @Volatile
        var wake: ((Context) -> Unit)? = null

        @Volatile
        private var instance: VoiceStore? = null

        /** The store when the voice notes of the leads area are in use. */
        fun existing(): VoiceStore? = instance

        fun get(context: Context): VoiceStore = instance ?: synchronized(this) {
            instance ?: VoiceStore(context).also { instance = it }
        }
    }
}
