package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

// WhatsApp opens (§2.41 6.6, decisions D242): the app records each time it opens WhatsApp for a lead and
// asks on return what happened. An open alone is never a contact.

/** One open of WhatsApp for a lead, kept on the phone until the answer goes out. */
@Serializable
data class WaOpen(
    val clientId: String,
    val leadId: String,
    val leadName: String,
    /** lead_page, lead_list, board, template or other */
    val source: String,
    val templateId: String? = null,
    val templateName: String? = null,
    val withText: Boolean = false,
    val edited: Boolean = false,
    val openedAt: Long,
    /** When the app went to the background after the open; null while it has not. */
    val leftAt: Long? = null
)

/** A queued call to the server: the open first, then its answer, in order. */
@Serializable
data class WaOp(
    /** "open" or "result" */
    val kind: String,
    val open: WaOpen,
    val result: String? = null,
    val awaySec: Int? = null,
    val returnedAt: Long? = null
)

/** What to do when the app comes back after an open. */
sealed interface WaReturn {
    /** Ask "What happened on WhatsApp?" */
    data class Ask(val open: WaOpen, val awaySec: Int) : WaReturn

    /** Too late to ask (or asking is off): record the time away only. */
    data class Unknown(val open: WaOpen, val awaySec: Int) : WaReturn

    /** WhatsApp never came up (the app did not leave soon after the open): nothing to ask. */
    data object Forget : WaReturn

    /** The app has not left since the open: wait. */
    data object Wait : WaReturn
}

object WaRules {
    /** The app must leave within this time of the open for WhatsApp to count as opened. */
    const val LEAVE_WITHIN_MS = 2 * 60_000L

    /** After this time away, the sheet is not shown any more. */
    const val ASK_WITHIN_MS = 30 * 60_000L

    /** A second tap on the same lead within this time is the same open. */
    const val DOUBLE_TAP_MS = 4_000L

    fun onReturn(open: WaOpen, now: Long, askAfter: Boolean): WaReturn {
        val left = open.leftAt ?: return WaReturn.Wait
        if (left - open.openedAt > LEAVE_WITHIN_MS) return WaReturn.Forget
        val away = ((now - left).coerceAtLeast(0) / 1000).coerceAtMost(86_400).toInt()
        return if (askAfter && now - left <= ASK_WITHIN_MS) WaReturn.Ask(open, away) else WaReturn.Unknown(open, away)
    }

    /** True when [next] repeats [prev] (same lead, within [DOUBLE_TAP_MS]). */
    fun isRepeat(prev: WaOpen?, leadId: String, now: Long): Boolean =
        prev != null && prev.leadId == leadId && now - prev.openedAt in 0..DOUBLE_TAP_MS

    /** Builds the queue after adding [op]: at most [max] items, the oldest open with its answer dropped first. */
    fun enqueue(queue: List<WaOp>, op: WaOp, max: Int = 200): List<WaOp> {
        var q = queue + op
        while (q.size > max) {
            val drop = q.first().open.clientId
            q = q.filterNot { it.open.clientId == drop }
        }
        return q
    }

    /** A fresh client id: letters, digits, '-' and '_', 8 to 64 long. */
    fun clientId(now: Long, random: Long): String = "wa-" + now.toString(36) + "-" + (random and Long.MAX_VALUE).toString(36)
}

/** `lead_wa_summary`: the lead page's 📲 WhatsApp card. */
@Serializable
data class WaOpenSummary(
    val opens: Int = 0,
    val sent: Int = 0,
    val called: Int = 0,
    val estimated: Int = 0,
    val replies: Int = 0,
    val days: List<WaDay> = emptyList(),
    val unsure: List<WaUnsure> = emptyList()
)

@Serializable
data class WaDay(
    val day: String,
    @SerialName("user_id") val userId: String? = null,
    @SerialName("user_name") val userName: String? = null,
    val opens: Int = 0,
    val sent: Int = 0,
    val called: Int = 0,
    val estimated: Int = 0,
    val unknown: Int = 0,
    val sources: List<String> = emptyList(),
    val templates: List<WaTemplateRef> = emptyList(),
    @SerialName("first_at") val firstAt: String? = null,
    @SerialName("last_at") val lastAt: String? = null
)

@Serializable
data class WaTemplateRef(val id: String, val name: String)

@Serializable
data class WaUnsure(
    val id: String,
    val at: String,
    val source: String? = null,
    /** Whose; only on Home's list (D386). */
    val lead: String? = null,
    val template: String? = null,
    @SerialName("with_text") val withText: Boolean = false,
    val estimated: Boolean = false
)

/** Today's opens on a Leads card ("📲 Today ×3 (✓2)"). */
@Serializable
data class WaToday(val opens: Int = 0, val sent: Int = 0)

/** Opens in numbers (D386): the whole, or one person, day, place or template ([key], [name]) of a [WaOpensReport]. */
@Serializable
data class WaCounts(
    val key: String = "",
    val name: String? = null,
    val opens: Int = 0,
    val sent: Int = 0,
    val called: Int = 0,
    val estimated: Int = 0,
    val unknown: Int = 0,
    val replied: Int = 0
) {
    /** How many of the opens became a message or a call, in percent. */
    val donePct: Int get() = if (opens == 0) 0 else (sent + called) * 100 / opens

    /** Replies out of the opens that reached the lead, probably sent ones too; null when there are none. */
    val replyPct: Int? get() = (sent + called + estimated).takeIf { it > 0 }?.let { (replied * 100 / it).coerceAtMost(100) }
}

/** `wa_opens_report`: a period's opens, added up and by person, day, place and template. */
@Serializable
data class WaOpensReport(
    val total: WaCounts = WaCounts(),
    val people: List<WaCounts> = emptyList(),
    val days: List<WaCounts> = emptyList(),
    val sources: List<WaCounts> = emptyList(),
    val templates: List<WaCounts> = emptyList()
) {
    /**
     * The table to share (D387): the total, then a line for each person, day, place and template.
     * [parts] names the five kinds of line in that order, [source] the places.
     */
    fun table(parts: List<String>, source: (String) -> String): List<List<Any?>> {
        fun line(part: Int, name: String, x: WaCounts): List<Any?> =
            listOf(parts[part], name, x.opens, x.sent, x.called, x.estimated, x.unknown, x.replied)
        return listOf(line(0, "", total)) +
            people.map { line(1, it.name.orEmpty(), it) } +
            days.map { line(2, it.key, it) } +
            sources.map { line(3, source(it.key), it) } +
            templates.map { line(4, it.name.orEmpty(), it) }
    }
}

/** `my_wa_today`: Home's card, my opens today and mine of the last 7 days still "not sure". */
@Serializable
data class WaMine(val total: WaCounts = WaCounts(), val unsure: List<WaUnsure> = emptyList())
