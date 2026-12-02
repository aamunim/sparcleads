package com.sparcleads.atracker.core.model

import com.sparcleads.atracker.shared.BdMobile
import java.security.MessageDigest
import java.time.Instant
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** One row of the phone's call log, as read from `CallLog.Calls` (§5.2 of the calls area). */
data class PhoneCall(
    val id: String,
    val number: String?,
    /** `CallLog.Calls.TYPE`: 1 incoming, 2 outgoing, 3 missed, 4 voicemail, 5 rejected, 6 blocked, 7 answered elsewhere. */
    val type: Int,
    val durationSec: Int,
    val dateMillis: Long,
    val simLabel: String? = null
)

/** What the phone keeps and sends: never the number, only its hash (§5.2 privacy). */
@Serializable
data class QueuedCall(
    val id: String,
    val hash: String,
    val direction: String,
    @SerialName("duration_sec") val durationSec: Int,
    @SerialName("called_at") val calledAt: String,
    val sim: String? = null
)

object CallCapture {
    /** The most calls kept waiting on the phone; the oldest go first (§5.2). */
    const val QUEUE_LIMIT = 3000

    /** First switch-on reads two days back, not the whole history. */
    const val FIRST_DAYS_BACK = 2L

    fun direction(type: Int): String? = when (type) {
        2 -> "outgoing"
        1, 7 -> "incoming"
        3, 4 -> "missed"
        5 -> "rejected"
        else -> null
    }

    /** SHA-256 of the normalised Bangladesh mobile; null for anything else, which is never kept. */
    fun hash(number: String?): String? {
        val mobile = BdMobile.normalize(number) ?: return null
        return sha256(mobile)
    }

    fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.toByteArray()).joinToString("") { "%02x".format(it) }

    /**
     * New calls for the queue: newer than [sinceMillis], a known direction, a Bangladesh mobile, not
     * already queued. Returns the queue with them added (oldest dropped past the limit) and the
     * newest call time seen.
     */
    fun capture(calls: List<PhoneCall>, sinceMillis: Long, queue: List<QueuedCall>): Pair<List<QueuedCall>, Long> {
        val queued = queue.mapTo(HashSet()) { it.id }
        var newest = sinceMillis
        val added = calls.sortedBy { it.dateMillis }.mapNotNull { c ->
            if (c.dateMillis <= sinceMillis) return@mapNotNull null
            newest = maxOf(newest, c.dateMillis)
            val dir = direction(c.type) ?: return@mapNotNull null
            val h = hash(c.number) ?: return@mapNotNull null
            if (c.id in queued) return@mapNotNull null
            QueuedCall(c.id, h, dir, c.durationSec.coerceAtLeast(0), Instant.ofEpochMilli(c.dateMillis).toString(), c.simLabel)
        }
        return (queue + added).takeLast(QUEUE_LIMIT) to newest
    }
}

/** `sync_phone_calls` answer. */
@Serializable
data class SyncResult(val added: Int = 0, val matched: Int = 0, val held: Int = 0, val ignored: Int = 0)

/** One entry of `my_lead_directory`: what the phone knows about a number's lead. */
@Serializable
data class DirectoryEntry(
    val hash: String,
    @SerialName("lead_id") val leadId: String,
    val name: String,
    val rating: String? = null,
    val stage: String? = null,
    val course: String? = null,
    @SerialName("last_note") val lastNote: String? = null
)
