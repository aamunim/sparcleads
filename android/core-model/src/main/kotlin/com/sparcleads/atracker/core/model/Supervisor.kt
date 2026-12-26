package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

// The Supervisor (§7.3): findings, today's tasks, the Home card and the team view.

@Serializable
data class SupLead(val id: String = "", val name: String = "")

@Serializable
data class SupFinding(
    val id: String = "",
    val rule: String = "",
    val severity: String = "improve",
    val audience: String = "own",
    val status: String = "open",
    @SerialName("user_id") val userId: String? = null,
    @SerialName("user_name") val userName: String? = null,
    @SerialName("lead_id") val leadId: String? = null,
    @SerialName("lead_count") val leadCount: Int = 0,
    val leads: List<SupLead> = emptyList(),
    val info: JsonObject = JsonObject(emptyMap()),
    val day: String? = null,
    @SerialName("snooze_until") val snoozeUntil: String? = null,
    @SerialName("created_at") val createdAt: String? = null,
    val mine: Boolean = false
) {
    fun text(key: String): String? = (info[key] as? JsonPrimitive)?.contentOrNull
    fun num(key: String): String = text(key)?.let { v -> v.toDoubleOrNull()?.let { SupText.number(it) } ?: v } ?: "0"
}

@Serializable
data class SupTask(
    val kind: String = "",
    @SerialName("lead_id") val leadId: String = "",
    val name: String = "",
    val at: String? = null,
    val why: String? = null,
    val late: Boolean = false,
    @SerialName("answer_hour") val answerHour: Int? = null
)

@Serializable
data class SupCounts(val urgent: Int = 0, val today: Int = 0, val improve: Int = 0) {
    val total: Int get() = urgent + today + improve
}

@Serializable
data class SupAi(val on: Boolean = false, val chat: Boolean = false, val ask: Boolean = false)

@Serializable
data class SupHome(
    val on: Boolean = false,
    val manager: Boolean = false,
    val admin: Boolean = false,
    val mine: SupCounts = SupCounts(),
    val team: SupCounts? = null,
    val findings: List<SupFinding> = emptyList(),
    val tasks: List<SupTask> = emptyList(),
    val ai: SupAi = SupAi()
)

@Serializable
data class SupPerson(
    @SerialName("user_id") val userId: String = "",
    val name: String = "",
    val me: Boolean = false,
    val calls: Int = 0,
    val talks: Int = 0,
    val late: Int = 0,
    @SerialName("open_leads") val openLeads: Int = 0,
    val findings: Int = 0
)

@Serializable
data class SupRuleStat(
    val rule: String = "",
    val raised: Int = 0,
    val done: Int = 0,
    val wrong: Int = 0,
    val fixed: Int = 0,
    @SerialName("right_pct") val rightPct: Int? = null
)

@Serializable
data class SupCheck(val new: Int = 0, val fixed: Int = 0, val open: Int = 0)

object SupText {
    /** The rules in the order Settings shows them, each with its number fields. */
    val RULES: List<Pair<String, List<String>>> = listOf(
        "new_lead" to listOf("minutes"),
        "followup_late" to listOf("hours"),
        "hot_idle" to listOf("days"),
        "stuck" to listOf("days"),
        "no_note" to listOf("calls"),
        "promise" to listOf("days"),
        "interest_down" to listOf("leads"),
        "thin_notes" to listOf("notes"),
        "fee_due" to listOf("days"),
        "no_calls" to listOf("hour"),
        "short_calls" to listOf("seconds", "calls"),
        "not_now_high" to listOf("count"),
        "workload" to listOf("ratio", "min"),
        "unassigned" to listOf("hours"),
        "discount_wait" to listOf("days"),
        "bank_return" to listOf("days"),
        "bank_pull" to listOf("leads")
    )

    /** The allowed range of each number (as the server clamps it). */
    val RANGES: Map<String, Triple<Double, Double, Double>> = mapOf(
        "new_lead.minutes" to Triple(60.0, 10.0, 600.0),
        "followup_late.hours" to Triple(2.0, 1.0, 48.0),
        "hot_idle.days" to Triple(3.0, 1.0, 30.0),
        "stuck.days" to Triple(14.0, 3.0, 90.0),
        "no_note.calls" to Triple(3.0, 1.0, 50.0),
        "promise.days" to Triple(14.0, 3.0, 30.0),
        "interest_down.leads" to Triple(2.0, 1.0, 50.0),
        "thin_notes.notes" to Triple(5.0, 2.0, 100.0),
        "fee_due.days" to Triple(30.0, 7.0, 180.0),
        "no_calls.hour" to Triple(12.0, 9.0, 20.0),
        "short_calls.seconds" to Triple(10.0, 3.0, 60.0),
        "short_calls.calls" to Triple(5.0, 2.0, 50.0),
        "not_now_high.count" to Triple(5.0, 2.0, 100.0),
        "workload.ratio" to Triple(1.8, 1.2, 5.0),
        "workload.min" to Triple(30.0, 5.0, 1000.0),
        "unassigned.hours" to Triple(2.0, 1.0, 72.0),
        "discount_wait.days" to Triple(2.0, 1.0, 30.0),
        "bank_return.days" to Triple(60.0, 14.0, 365.0),
        "bank_pull.leads" to Triple(15.0, 1.0, 200.0)
    )

    fun icon(rule: String): String = when (rule) {
        "new_lead" -> "🆕"
        "followup_late" -> "⏰"
        "hot_idle" -> "🎯"
        "stuck" -> "🧊"
        "no_note" -> "📝"
        "promise" -> "🤝"
        "interest_down" -> "📉"
        "thin_notes" -> "✏️"
        "fee_due" -> "💰"
        "no_calls" -> "📵"
        "short_calls" -> "⏱️"
        "not_now_high" -> "🚫"
        "workload" -> "⚖️"
        "unassigned" -> "👤"
        "discount_wait" -> "💸"
        "bank_return" -> "🏦"
        "bank_pull" -> "📥"
        else -> "•"
    }

    fun severityIcon(s: String): String = when (s) {
        "urgent" -> "🔴"
        "today" -> "🟠"
        else -> "🟢"
    }

    fun taskIcon(kind: String): String = when (kind) {
        "follow_up" -> "⏰"
        "new" -> "🆕"
        "visit" -> "🏫"
        else -> "🎯"
    }

    fun number(v: Double): String = if (v == Math.floor(v)) v.toLong().toString() else "%.1f".format(java.util.Locale.ROOT, v)

    /** A number stepped by [step] and kept in its range. */
    fun step(key: String, now: Double, step: Int): Double {
        val r = RANGES[key] ?: return now
        val by = if (r.first % 1.0 != 0.0) {
            0.1
        } else if (r.third >= 300) {
            5.0
        } else {
            1.0
        }
        val next = Math.round((now + step * by) * 10) / 10.0
        return next.coerceIn(r.second, r.third)
    }

    /** "9 am", "12 pm", "5 pm". */
    fun hour(h: Int): String = when {
        h == 0 -> "12 am"
        h == 12 -> "12 pm"
        h > 12 -> "${h - 12} pm"
        else -> "$h am"
    }
}
