package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

// The Supervisor's AI parts (§7.3 7.6): reports, today's tip, the coach page, questions, targets and the
// forecast, objections with the playbook, and the before/after numbers.

@Serializable
data class SupNamedNote(val name: String = "", val note: String = "")

/** A day or week report as the AI wrote it. */
@Serializable
data class SupReportBody(
    val headline: String = "",
    val good: List<String> = emptyList(),
    val watch: List<String> = emptyList(),
    val people: List<SupNamedNote> = emptyList(),
    val next: List<String> = emptyList()
)

@Serializable
data class SupReport(
    val period: String? = null,
    val data: SupReportBody = SupReportBody(),
    @SerialName("created_at") val createdAt: String? = null
)

@Serializable
data class SupTipBody(val tip: String = "", val why: String = "")

@Serializable
data class SupTipReport(val period: String? = null, val data: SupTipBody = SupTipBody())

@Serializable
data class SupReports(
    val ready: Boolean = false,
    val daily: SupReport? = null,
    val weekly: SupReport? = null,
    val tip: SupTipReport? = null
)

/** status: done, pending, working, off, limit, failed. */
@Serializable
data class SupTipState(val status: String = "off", val data: SupTipBody? = null)

@Serializable
data class SupImprove(val what: String = "", val how: String = "")

@Serializable
data class SupCoachBody(
    val headline: String = "",
    val strengths: List<String> = emptyList(),
    val improve: List<SupImprove> = emptyList(),
    val say: String = ""
)

/** status: done, pending, working, none, failed. */
@Serializable
data class SupCoachState(val status: String = "none", val data: SupCoachBody? = null, val name: String = "", val ready: Boolean = true)

@Serializable
data class SupAskBody(val answer: String = "", val points: List<String> = emptyList())

@Serializable
data class SupAsk(
    val id: String = "",
    val question: String = "",
    val status: String = "pending",
    val answer: SupAskBody? = null,
    val provider: String? = null,
    val error: String? = null,
    @SerialName("created_at") val createdAt: String? = null
) {
    val waiting: Boolean get() = status == "pending" || status == "working"
}

@Serializable
data class SupAsks(val ready: Boolean = false, val asks: List<SupAsk> = emptyList())

@Serializable
data class SupTarget(@SerialName("course_id") val courseId: String = "", val name: String = "", val target: Int? = null)

@Serializable
data class SupTargets(
    val month: String = "",
    @SerialName("can_edit") val canEdit: Boolean = false,
    val courses: List<SupTarget> = emptyList()
)

@Serializable
data class SupForecastRow(
    @SerialName("course_id") val courseId: String = "",
    val name: String = "",
    val target: Int? = null,
    val admitted: Int = 0,
    val pace: Double? = null,
    @SerialName("needed_per_day") val neededPerDay: Double? = null,
    val pipeline: Int = 0,
    val expected: Double = 0.0
) {
    /** On track when the expected end of month reaches the target. */
    val onTrack: Boolean? get() = target?.let { expected >= it }
}

@Serializable
data class SupForecast(
    val month: String = "",
    @SerialName("days_total") val daysTotal: Int = 0,
    @SerialName("days_gone") val daysGone: Int = 0,
    @SerialName("days_left") val daysLeft: Int = 0,
    val courses: List<SupForecastRow> = emptyList()
)

@Serializable
data class SupObjection(val kind: String = "", val count: Int = 0, val answer: String? = null)

@Serializable
data class SupPlaybookItem(val kind: String = "", val answer: String = "")

@Serializable
data class SupObjections(
    @SerialName("can_edit") val canEdit: Boolean = false,
    val kinds: List<SupObjection> = emptyList(),
    val playbook: List<SupPlaybookItem> = emptyList()
)

@Serializable
data class SupPeriod(
    val days: Int = 0,
    @SerialName("calls_per_day") val callsPerDay: Double? = null,
    @SerialName("follow_ups_late_pct") val followUpsLatePct: Double? = null,
    @SerialName("first_call_hours") val firstCallHours: Double? = null,
    val admitted: Int = 0
)

@Serializable
data class SupImpact(val ready: Boolean = false, val started: String? = null, val before: SupPeriod? = null, val after: SupPeriod? = null)

object SupAiText {
    /** The objection kinds the note reader and the playbook use. */
    val OBJECTIONS = listOf("fee", "family", "distance", "time", "other_college", "job", "doubt", "documents", "other")

    /** The playbook after editing: empty answers dropped, each kept to 1500 characters. */
    fun cleanPlaybook(items: Map<String, String>): List<SupPlaybookItem> = OBJECTIONS.mapNotNull { k ->
        items[k]?.trim()?.takeIf { it.isNotEmpty() }?.let { SupPlaybookItem(k, it.take(1500)) }
    }
}

// The Supervisor chat (§7.3 7.8), for Super Admins.

@Serializable
data class SupChatRow(
    val id: String = "",
    val title: String = "",
    val pinned: Boolean = false,
    @SerialName("updated_at") val updatedAt: String? = null,
    val last: String? = null
)

@Serializable
data class SupChatList(
    val owner: Boolean = false,
    val ready: Boolean = false,
    val used: Int = 0,
    val daily: Int = 0,
    val chats: List<SupChatRow> = emptyList()
)

@Serializable
data class SupChatLink(val type: String = "lead", val id: String = "", val name: String = "")

@Serializable
data class SupChatAction(
    val type: String = "",
    @SerialName("lead_id") val leadId: String? = null,
    @SerialName("lead_name") val leadName: String? = null,
    @SerialName("due_at") val dueAt: String? = null,
    @SerialName("lead_ids") val leadIds: List<String> = emptyList(),
    @SerialName("lead_names") val leadNames: List<String> = emptyList(),
    val to: String? = null,
    @SerialName("to_name") val toName: String? = null,
    val note: String? = null,
    val text: String? = null,
    /** "yes" or "no" once decided. */
    val state: String? = null
)

@Serializable
data class SupChatData(
    val sources: List<String> = emptyList(),
    val links: List<SupChatLink> = emptyList(),
    val actions: List<SupChatAction> = emptyList()
)

@Serializable
data class SupChatMsg(
    val id: String = "",
    val role: String = "user",
    val body: String = "",
    val data: SupChatData = SupChatData(),
    val status: String = "done",
    val error: String? = null,
    val provider: String? = null,
    @SerialName("created_at") val createdAt: String? = null
) {
    val waiting: Boolean get() = status == "pending" || status == "working"
}

@Serializable
data class SupChat(val id: String = "", val title: String = "", val pinned: Boolean = false, val messages: List<SupChatMsg> = emptyList()) {
    val waiting: Boolean get() = messages.any { it.waiting }

    /** The question an answer replies to (the user message just before it). */
    fun questionFor(answerId: String): String? {
        val i = messages.indexOfFirst { it.id == answerId }
        return messages.take(i.coerceAtLeast(0)).lastOrNull { it.role == "user" }?.body
    }
}

@Serializable
data class SupChatSent(@SerialName("chat_id") val chatId: String = "", @SerialName("message_id") val messageId: String = "")
