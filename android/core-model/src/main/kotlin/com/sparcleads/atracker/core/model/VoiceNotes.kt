package com.sparcleads.atracker.core.model

import java.time.Instant
import java.time.OffsetDateTime
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.intOrNull

// Voice notes on a lead (§2.44, D369).

/** One line of a transcript: from [s] to [e], in seconds. */
@Serializable
data class VoiceSegment(val s: Double = 0.0, val e: Double = 0.0, val t: String = "") {
    val fromMs: Int get() = (s * 1000).toInt()
}

@Serializable
data class VoiceNote(
    val id: String,
    val path: String,
    val context: String = "note",
    @SerialName("call_id") val callId: String? = null,
    @SerialName("duration_sec") val durationSec: Int = 0,
    @SerialName("size_bytes") val sizeBytes: Int = 0,
    val at: String,
    val by: String? = null,
    /** off, pending, done, failed or limit (D370). */
    val transcript: String = "off",
    val segments: List<VoiceSegment> = emptyList(),
    @SerialName("can_delete") val canDelete: Boolean = false
)

/** `lead_voice_notes`. */
@Serializable
data class LeadVoiceNotes(
    @SerialName("can_record") val canRecord: Boolean = false,
    @SerialName("max_minutes") val maxMinutes: Int = 10,
    /** New voice notes get a transcript here. */
    val transcripts: Boolean = false,
    val notes: List<VoiceNote> = emptyList()
)

/** A recording on the phone that the server does not have yet. */
@Serializable
data class WaitingVoice(
    /** Made on the phone; the server keeps an id once, however often it is sent. */
    val id: String,
    val leadId: String,
    /** `<institution>/<lead>`: where the audio goes. */
    val folder: String,
    val context: String,
    val durationSec: Int,
    val at: String,
    val callId: String? = null,
    /** The server's answer when it did not accept the recording. */
    val error: String? = null
) {
    val path: String get() = "$folder/$id.m4a"
}

/** One recording as the lead page shows it, sent or still on the phone. */
data class VoiceRow(
    val id: String,
    val context: String,
    val callId: String?,
    val durationSec: Int,
    val at: String,
    val by: String?,
    val path: String?,
    val canDelete: Boolean,
    val waiting: Boolean = false,
    val error: String? = null,
    val transcript: String = "off",
    val segments: List<VoiceSegment> = emptyList()
)

object VoiceNotes {
    /** 32 kbps mono speech: about 240 KB a minute. */
    const val BITRATE = 32_000
    const val MIN_FREE_BYTES = 50L * 1024 * 1024
    val SPEEDS = listOf(1f, 1.5f, 2f)

    fun nextSpeed(now: Float): Float = SPEEDS[(SPEEDS.indexOf(now) + 1).mod(SPEEDS.size)]

    fun clock(sec: Int): String = sec.coerceAtLeast(0).let { "${it / 60}:" + (it % 60).toString().padStart(2, '0') }

    private fun time(iso: String): Instant = runCatching { OffsetDateTime.parse(iso).toInstant() }
        .recoverCatching { Instant.parse(iso) }.getOrDefault(Instant.EPOCH)

    /** The transcript line that is said at [ms]; -1 before the first one. */
    fun line(segments: List<VoiceSegment>, ms: Int): Int = segments.indexOfLast { it.fromMs <= ms }

    /** What the lead page lists, newest first. A recording that just arrived shows once, from the server. */
    fun rows(sent: List<VoiceNote>, waiting: List<WaitingVoice>, leadId: String): List<VoiceRow> {
        val known = sent.map { it.id }.toSet()
        val here = waiting.filter { it.leadId == leadId && it.id !in known }.map {
            VoiceRow(it.id, it.context, it.callId, it.durationSec, it.at, null, null, canDelete = true, waiting = true, error = it.error)
        }
        val there = sent.map {
            VoiceRow(
                it.id,
                it.context,
                it.callId,
                it.durationSec,
                it.at,
                it.by,
                it.path,
                it.canDelete,
                transcript = it.transcript,
                segments = it.segments
            )
        }
        return (here + there).sortedByDescending { time(it.at) }
    }

    /** Calls and recordings that belong to no listed call, in one list, newest first. */
    fun timeline(calls: List<CallEntry>, voice: List<VoiceRow>): List<Pair<CallEntry?, VoiceRow?>> {
        val ids = calls.map { it.id }.toSet()
        val own = voice.filter { it.callId == null || it.callId !in ids }
        if (own.isEmpty()) return calls.map { it to null }
        return (calls.map { Triple(time(it.calledAt), it, null) } + own.map { Triple(time(it.at), null, it) })
            .sortedByDescending { it.first }.map { it.second to it.third }
    }
}

/** Settings → Leads → Voice notes: `voice_notes`. */
data class VoiceConfig(val on: Boolean = true, val maxMinutes: Int = 10, val rest: JsonObject = JsonObject(emptyMap())) {
    fun toJson() = JsonObject(rest + mapOf("on" to JsonPrimitive(on), "max_minutes" to JsonPrimitive(maxMinutes.coerceIn(1, 60))))

    companion object {
        val MINUTES = listOf(2, 5, 10, 30, 60)

        fun from(o: JsonObject) = VoiceConfig(
            on = (o["on"] as? JsonPrimitive)?.booleanOrNull ?: true,
            maxMinutes = (o["max_minutes"] as? JsonPrimitive)?.intOrNull ?: 10,
            rest = JsonObject(o - setOf("on", "max_minutes"))
        )
    }
}
