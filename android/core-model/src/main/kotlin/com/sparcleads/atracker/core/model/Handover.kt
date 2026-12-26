package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject

/** One person in the hand-over picker (`handover_people`, §2.16.1). */
@Serializable
data class HandoverPerson(
    @SerialName("user_id") val userId: String,
    val name: String,
    val whatsapp: String? = null,
    @SerialName("role_key") val roleKey: String? = null,
    @SerialName("is_me") val isMe: Boolean = false,
    @SerialName("open_leads") val openLeads: Int = 0
)

@Serializable
data class HandoverTask(
    val id: String,
    val position: Int = 0,
    val title: String,
    @SerialName("due_at") val dueAt: String? = null,
    @SerialName("done_at") val doneAt: String? = null
)

/** A row of `my_handovers`, or the big screen (`handover_detail`, with [tasks]). */
@Serializable
data class Handover(
    val id: String,
    @SerialName("lead_id") val leadId: String,
    @SerialName("lead_name") val leadName: String = "",
    @SerialName("lead_phone") val leadPhone: String? = null,
    @SerialName("lead_whatsapp") val leadWhatsapp: String? = null,
    @SerialName("from_name") val fromName: String? = null,
    @SerialName("to_name") val toName: String? = null,
    val note: String? = null,
    val urgent: Boolean = false,
    val status: String = "open",
    @SerialName("cancel_reason") val cancelReason: String? = null,
    @SerialName("created_at") val createdAt: String? = null,
    @SerialName("seen_at") val seenAt: String? = null,
    @SerialName("acknowledged_at") val acknowledgedAt: String? = null,
    @SerialName("done_at") val doneAt: String? = null,
    @SerialName("cancelled_at") val cancelledAt: String? = null,
    @SerialName("tasks_total") val tasksTotal: Int = 0,
    @SerialName("tasks_done") val tasksDone: Int = 0,
    @SerialName("tasks_late") val tasksLate: Int = 0,
    @SerialName("next_title") val nextTitle: String? = null,
    @SerialName("next_due") val nextDue: String? = null,
    @SerialName("is_receiver") val isReceiver: Boolean = false,
    @SerialName("is_giver") val isGiver: Boolean = false,
    @SerialName("can_tick") val canTick: Boolean = false,
    @SerialName("can_cancel") val canCancel: Boolean = false,
    val tasks: List<HandoverTask> = emptyList()
)

@Serializable
data class HandoverSkip(
    @SerialName("lead_id") val leadId: String,
    val name: String? = null,
    val reason: String,
    val message: String? = null
)

/** `hand_over_leads` result. */
@Serializable
data class HandoverResult(
    val done: Int = 0,
    val skipped: List<HandoverSkip> = emptyList(),
    @SerialName("handover_ids") val handoverIds: List<String> = emptyList()
)

/** `handover_task_toggle` result. */
@Serializable
data class TaskToggle(val done: Int = 0, val total: Int = 0, val status: String = "open")

/** A task being written in the Give-to sheet. [dueAt] is ISO-8601 or null. */
data class TaskDraft(val title: String, val dueAt: String? = null)

/** Where a notice opens (§1.15). Every kind the server sends has a place, except a test notice. */
object NoticeRoute {
    fun destination(data: JsonObject): String? {
        fun str(key: String) = (data[key] as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() }
        str("handover_id")?.let { return "handover/$it" }
        if (data["handover_ids"] is JsonArray || str("open") == "handovers") return "handovers"
        if (str("route") == "/discounts") return "discounts"
        if (str("route") == "/approvals") return "approvals"
        if (str("route") == "/scorecard") return "scorecard"
        if (str("route") == "/leaderboard") return "leaderboard"
        if (str("route") == "/referrals") return "referrals"
        if (str("route") ==
            "/referrer"
        ) {
            return str("referrer_id")?.let { id -> "referrer/$id" + (str("thank")?.let { "?thank=$it" } ?: "") }
        }
        if (str("route") == "/feedback") return "support"
        if (str("route") == "/plan") return "plan"
        if (str("route") == "/support-access") return "supportaccess"
        if (str("route") == "/integrations") return "integrations"
        if (str("route") == "/facebook") return "facebook"
        if (str("route") == "/event") return str("event_id")?.let { "event/$it" } ?: "events"
        if (str("route") == "/sheets") return "sheets"
        if (str("route") == "/drive") return "drive"
        if (str("route") == "/email") return "emailsettings"
        if (str("route") == "/supervisor") return "supervisor" + (str("tab")?.let { "?tab=$it" } ?: "")
        when (str("route")) {
            "/leads" -> return str("lead_id")?.let { "lead/$it" } ?: "list"
            "/visits" -> return "visits"
            "/call-sync" -> return CALL_SYNC
            "/forms/held" -> return FORM_INBOX
        }
        if (str("route") == "/builder") return str("report_id")?.let { "builder/$it" } ?: "builder"
        str("lead_id")?.let { return "lead/$it" }
        // several leads: the list; one: its page
        (data["lead_ids"] as? JsonArray)?.takeIf { it.isNotEmpty() }?.let { ids ->
            return (ids.singleOrNull() as? JsonPrimitive)?.contentOrNull?.let { "lead/$it" } ?: "list"
        }
        return when {
            str("open") == "assignment" -> "assignment"
            str("rule_id") != null -> "automation"
            str("export_id") != null -> EXPORTS
            // a sign-in on a new phone: my phones; somebody's "this was not me": the members
            str("session_id") != null -> SECURITY
            str("user_id") != null -> MEMBERS
            else -> null
        }
    }

    // pages that Home opens itself, not the leads area
    const val CALL_SYNC = "callsync"
    const val FORM_INBOX = "forminbox"
    const val EXPORTS = "dataclosing"
    const val SECURITY = "security"
    const val MEMBERS = "members"

    /** The `payload` string of a push message. */
    fun fromPayload(payload: String?): String? = payload?.let {
        runCatching { destination(Json.parseToJsonElement(it).jsonObject) }.getOrNull()
    }

    /** Task tidying as the server does it (§2.16.2): trimmed, at most 200 characters, empty ones dropped. */
    fun tidyTasks(tasks: List<TaskDraft>): List<TaskDraft> =
        tasks.map { it.copy(title = it.title.trim().take(200)) }.filter { it.title.isNotEmpty() }
}
