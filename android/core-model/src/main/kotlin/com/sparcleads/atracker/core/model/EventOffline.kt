package com.sparcleads.atracker.core.model

import java.time.Duration
import java.time.Instant
import java.time.OffsetDateTime
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

// Capturing at an event without internet (§6.5.4, D319).

/** An event kept on the phone, with the names of its courses. */
@Serializable
data class SavedEvent(val event: EventDetail, val courses: List<LookupItem> = emptyList())

/** A lead written down on the phone that the server does not have yet. */
@Serializable
data class WaitingCapture(
    /** Made on the phone; the server counts an id once, however often it is sent. */
    val clientId: String,
    val eventId: String,
    val eventName: String = "",
    val at: String,
    val body: JsonObject,
    /** The server's answer when it did not accept the lead. */
    val error: String? = null
) {
    val phone: String get() = text("phone")
    val name: String get() = text("name")

    private fun text(key: String) = (body[key] as? JsonPrimitive)?.contentOrNull.orEmpty()

    /** What goes to `event_capture`. */
    fun payload(): JsonObject = JsonObject(body + mapOf("client_id" to JsonPrimitive(clientId), "captured_at" to JsonPrimitive(at)))
}

@Serializable
data class EventBox(val events: List<SavedEvent> = emptyList(), val waiting: List<WaitingCapture> = emptyList())

object EventOffline {
    const val MAX_EVENTS = 20
    private const val MINUTES_AGAIN = 5L

    private fun instant(iso: String): Instant? = runCatching { OffsetDateTime.parse(iso).toInstant() }.getOrNull()

    /** The same rule as the server's: an hour before the start until a day after the end, unless it was closed. */
    fun live(e: EventDetail, now: Instant): Boolean {
        val start = instant(e.startAt) ?: return false
        val end = instant(e.endAt) ?: return false
        return e.status == "open" && now >= start.minus(Duration.ofHours(1)) && now <= end.plus(Duration.ofHours(24))
    }

    /** Worth keeping on the phone: this person may capture there, and it is not over. */
    fun keep(e: EventDetail, now: Instant): Boolean =
        e.status == "open" && instant(e.endAt)?.plus(Duration.ofHours(24))?.isAfter(now) == true

    fun putEvent(box: EventBox, saved: SavedEvent, now: Instant): EventBox {
        val rest = box.events.filter { it.event.id != saved.event.id && keep(it.event, now) }
        val all = if (keep(saved.event, now)) listOf(saved) + rest else rest
        return box.copy(events = all.take(MAX_EVENTS))
    }

    /** The same number written down at the same event in the last five minutes. */
    fun recent(waiting: List<WaitingCapture>, eventId: String, phone: String, now: Instant): WaitingCapture? {
        val number = WhatsAppLink.digits(phone)
        return waiting.lastOrNull {
            it.eventId == eventId && WhatsAppLink.digits(it.phone) == number &&
                instant(it.at)?.isAfter(now.minus(Duration.ofMinutes(MINUTES_AGAIN))) == true
        }
    }
}
