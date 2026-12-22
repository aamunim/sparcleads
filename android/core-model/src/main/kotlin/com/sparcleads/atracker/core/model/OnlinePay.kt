package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** A payment gateway that can be connected, and the keys it asks for (`fee_gateway_get`, D318). */
@Serializable
data class GatewayChoice(
    val key: String,
    val name: String,
    val fields: List<String> = emptyList(),
    /** The end of the stored key; null when no keys are saved. */
    val hint: String? = null
)

/** Money on its way back through the gateway (D335). */
@Serializable
data class OnlineRefund(
    val id: String,
    val amount: Double = 0.0,
    /** queued, working, done, failed, unknown (somebody has to look in the gateway's panel) */
    val status: String = "queued",
    val note: String? = null,
    val at: String? = null,
    val gateway: String = ""
) {
    val open get() = status == "queued" || status == "working" || status == "unknown"
}

/** An online payment of the lead that can go back the way it came. */
@Serializable
data class OnlineBack(
    @SerialName("payment_id") val paymentId: String,
    @SerialName("receipt_no") val receiptNo: String = "",
    val left: Double = 0.0,
    val gateway: String = ""
)

@Serializable
data class FeeRefundInfo(val online: List<OnlineBack> = emptyList(), val last: OnlineRefund? = null)

/** One try to pay online. */
@Serializable
data class PayAttempt(
    val at: String,
    @SerialName("lead_id") val leadId: String,
    val lead: String = "",
    val amount: Double = 0.0,
    /** pending, succeeded, failed */
    val status: String = "pending",
    val reason: String? = null,
    val live: Boolean = true,
    val id: String? = null,
    /** Money came in but has no receipt, and can be given back online. */
    val loose: Boolean = false,
    val refund: OnlineRefund? = null
)

@Serializable
data class OnlinePay(
    val provider: String? = null,
    val label: String? = null,
    val live: Boolean = false,
    @SerialName("link_hours") val linkHours: Int = 72,
    val ready: Boolean = false,
    @SerialName("can_edit") val canEdit: Boolean = false,
    @SerialName("module_on") val moduleOn: Boolean = false,
    val gateways: List<GatewayChoice> = emptyList(),
    val recent: List<PayAttempt> = emptyList()
)
