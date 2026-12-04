package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject

/** One answer on an approval request. */
@Serializable
data class ApprovalDecision(
    val step: Int = 0,
    val by: String? = null,
    /** approve or reject */
    val decision: String,
    val comment: String? = null,
    val at: String
)

/** An approval request (`approval_row`, §3.14): More → Approvals and the lead page. */
@Serializable
data class ApprovalRequest(
    val id: String,
    /** discount, refund, fee_change, year_reopen */
    val kind: String,
    val summary: String,
    @SerialName("lead_id") val leadId: String? = null,
    val lead: String? = null,
    val amount: Double? = null,
    val percent: Double? = null,
    /** pending, approved, rejected, cancelled, expired */
    val status: String = "pending",
    /** 0-based */
    val step: Int = 0,
    val steps: Int = 1,
    /** any or all */
    val mode: String = "any",
    val escalated: Boolean = false,
    @SerialName("requested_by") val requestedBy: String? = null,
    @SerialName("requested_at") val requestedAt: String,
    @SerialName("due_at") val dueAt: String? = null,
    @SerialName("decided_at") val decidedAt: String? = null,
    val mine: Boolean = false,
    @SerialName("can_decide") val canDecide: Boolean = false,
    val decisions: List<ApprovalDecision> = emptyList()
)

@Serializable
data class ApprovalsPage(@SerialName("is_admin") val isAdmin: Boolean = false, val rows: List<ApprovalRequest> = emptyList())

@Serializable
data class ApprovalAnswer(val status: String = "pending", val step: Int? = null)

/** One approver in a step: a role (`key`), a person (`id`) or the lead owner's Team Lead (`manager`). */
@Serializable
data class Approver(val type: String, val key: String? = null, val id: String? = null)

@Serializable
data class ApprovalStep(val mode: String = "any", val approvers: List<Approver> = emptyList())

/** The flow of one kind (`approval_flows_list`); `id` is null until it is first saved. */
@Serializable
data class ApprovalFlow(
    val kind: String,
    val id: String? = null,
    /** discount: min_percent; refund and fee_change: min_amount */
    val conditions: JsonObject = JsonObject(emptyMap()),
    val steps: List<ApprovalStep> = emptyList(),
    @SerialName("timeout_hours") val timeoutHours: Int = 24,
    val active: Boolean = false,
    val version: Int? = null,
    val waiting: Int = 0
)

@Serializable
data class RoleName(val key: String, @SerialName("name_en") val nameEn: String, @SerialName("name_bn") val nameBn: String? = null)

@Serializable
data class ApprovalFlows(
    @SerialName("can_edit") val canEdit: Boolean = false,
    val flows: List<ApprovalFlow> = emptyList(),
    val roles: List<RoleName> = emptyList()
)
