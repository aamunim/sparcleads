package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** The fee card of a lead (`lead_fee`, spec §3.9 7.3 and §3.10 8.3; admission-time money only). */
@Serializable
data class LeadFee(
    val enabled: Boolean = false,
    @SerialName("can_use") val canUse: Boolean = false,
    @SerialName("can_edit") val canEdit: Boolean = false,
    @SerialName("can_take") val canTake: Boolean = false,
    @SerialName("can_void") val canVoid: Boolean = false,
    @SerialName("can_change_final") val canChangeFinal: Boolean = false,
    val limit: Double = 0.0,
    @SerialName("stage_kind") val stageKind: String? = null,
    val reasons: List<String> = emptyList(),
    @SerialName("reason_required") val reasonRequired: Boolean = true,
    @SerialName("valid_days") val validDays: Int = 7,
    val methods: List<PayMethod> = emptyList(),
    @SerialName("college_receipt") val collegeReceipt: String = "optional",
    @SerialName("backdate_days") val backdateDays: Int = 7,
    val paid: Double = 0.0,
    val due: Double? = null,
    val courses: List<FeeCourse> = emptyList(),
    val negotiations: List<Negotiation> = emptyList(),
    val payments: List<FeePayment> = emptyList()
)

@Serializable
data class PayMethod(val name: String, val txn: Boolean = false)

@Serializable
data class FeeCourse(
    val id: String,
    val name: String,
    @SerialName("name_bn") val nameBn: String? = null,
    val total: Double = 0.0,
    val mine: Boolean = false
)

@Serializable
data class Negotiation(
    val id: String,
    @SerialName("course_id") val courseId: String,
    val course: String,
    @SerialName("course_bn") val courseBn: String? = null,
    val status: String = "open",
    @SerialName("started_at") val startedAt: String? = null,
    @SerialName("locked_at") val lockedAt: String? = null,
    val numbers: FeeNumbers = FeeNumbers(),
    val paid: Double = 0.0,
    @SerialName("list_changed") val listChanged: Boolean = false,
    val discounts: List<FeeDiscount> = emptyList(),
    val events: List<NegotiationEvent> = emptyList()
) {
    val locked get() = status == "locked"
}

@Serializable
data class FeeNumbers(val full: Double = 0.0, val discount: Double = 0.0, val final: Double = 0.0, val items: List<FeeItem> = emptyList())

@Serializable
data class FeeItem(val id: String? = null, val name: String, val amount: Double = 0.0)

@Serializable
data class FeeDiscount(
    val id: String,
    @SerialName("fee_name") val feeName: String? = null,
    val kind: String = "amount",
    val value: Double = 0.0,
    val amount: Double = 0.0,
    @SerialName("percent_after") val percentAfter: Double = 0.0,
    val reason: String? = null,
    val note: String? = null,
    /** pending, approved, rejected, cancelled or expired */
    val status: String = "pending",
    @SerialName("requested_by") val requestedBy: String? = null,
    @SerialName("requested_at") val requestedAt: String? = null,
    @SerialName("decided_by") val decidedBy: String? = null,
    @SerialName("decision_note") val decisionNote: String? = null,
    @SerialName("expires_at") val expiresAt: String? = null,
    @SerialName("can_cancel") val canCancel: Boolean = false
)

@Serializable
data class NegotiationEvent(
    val id: String,
    /** quoted, lead_asked, offer or note */
    val kind: String,
    val amount: Double? = null,
    val note: String? = null,
    val by: String? = null,
    val at: String? = null
)

@Serializable
data class FeePayment(
    val id: String,
    /** payment or refund */
    val kind: String = "payment",
    @SerialName("receipt_no") val receiptNo: String,
    val amount: Double,
    val method: String,
    @SerialName("txn_id") val txnId: String? = null,
    @SerialName("college_receipt_no") val collegeReceiptNo: String? = null,
    @SerialName("paid_at") val paidAt: String,
    val note: String? = null,
    @SerialName("received_by") val receivedBy: String? = null,
    val course: String? = null,
    @SerialName("voided_at") val voidedAt: String? = null,
    @SerialName("voided_by") val voidedBy: String? = null,
    @SerialName("void_reason") val voidReason: String? = null
)

@Serializable
data class DiscountAnswer(
    val id: String,
    val status: String,
    val amount: Double = 0.0,
    @SerialName("percent_after") val percentAfter: Double = 0.0,
    /** set when the discount waits for an approval flow (§3.14) */
    @SerialName("approval_request_id") val approvalRequestId: String? = null
)

@Serializable
data class PaymentDone(
    val id: String? = null,
    @SerialName("receipt_no") val receiptNo: String? = null,
    val due: Double? = null,
    /** pending_approval when a refund waits for an approval flow (§3.14) */
    val status: String? = null,
    @SerialName("request_id") val requestId: String? = null
) {
    val pendingApproval get() = status == "pending_approval"

    /** On its way back through the gateway (D335). */
    val sending get() = status == "sending"
}

/** The text receipt (`payment_receipt`, §3.10 8.5). */
@Serializable
data class Receipt(
    val fields: List<String> = emptyList(),
    val footer: String? = null,
    val institute: String? = null,
    val address: String? = null,
    val phone: String? = null,
    val kind: String = "payment",
    @SerialName("receipt_no") val receiptNo: String,
    val void: Boolean = false,
    @SerialName("paid_at") val paidAt: String,
    val student: String,
    @SerialName("student_ref") val studentRef: String? = null,
    val course: String? = null,
    val batch: String? = null,
    val amount: Double,
    val method: String,
    @SerialName("txn_id") val txnId: String? = null,
    @SerialName("college_receipt_no") val collegeReceiptNo: String? = null,
    val note: String? = null,
    @SerialName("received_by") val receivedBy: String? = null,
    val total: Double? = null,
    @SerialName("paid_so_far") val paidSoFar: Double = 0.0,
    val due: Double? = null
)

/** One row of the discount requests screen (`discount_queue`, §3.9 7.5). */
@Serializable
data class DiscountRequest(
    val id: String,
    @SerialName("lead_id") val leadId: String,
    val lead: String,
    @SerialName("fee_name") val feeName: String? = null,
    val amount: Double,
    @SerialName("percent_after") val percentAfter: Double = 0.0,
    val course: String,
    @SerialName("course_bn") val courseBn: String? = null,
    val full: Double = 0.0,
    val reason: String? = null,
    val note: String? = null,
    val by: String? = null,
    val at: String? = null,
    val mine: Boolean = false,
    @SerialName("can_approve") val canApprove: Boolean = false,
    @SerialName("can_reject") val canReject: Boolean = false
)

@Serializable
data class DiscountQueue(val limit: Double = 0.0, val rows: List<DiscountRequest> = emptyList())

/** A course fee line in Settings (`course_fees`). */
@Serializable
data class CourseFee(
    val id: String,
    @SerialName("course_id") val courseId: String,
    val name: String,
    val amount: Double = 0.0,
    @SerialName("is_active") val isActive: Boolean = true,
    @SerialName("sort_order") val sortOrder: Int = 0
)
