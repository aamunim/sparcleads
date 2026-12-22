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
    val live: Boolean = true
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
