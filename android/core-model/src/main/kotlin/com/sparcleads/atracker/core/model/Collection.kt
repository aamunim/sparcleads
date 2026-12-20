package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** A payment link (§3.18): open, paid, expired, cancelled, or review when the amount did not match. */
@Serializable
data class PaymentLink(
    val id: String,
    val head: String = "",
    val amount: Double = 0.0,
    val token: String = "",
    val status: String = "open",
    @SerialName("expires_at") val expiresAt: String? = null,
    @SerialName("created_at") val createdAt: String? = null,
    @SerialName("created_by") val createdBy: String? = null,
    @SerialName("paid_amount") val paidAmount: Double? = null,
    @SerialName("paid_at") val paidAt: String? = null,
    @SerialName("receipt_no") val receiptNo: String? = null
)

@Serializable
data class LeadPaymentLinks(
    val online: Boolean = false,
    val gateway: String? = null,
    @SerialName("can_create") val canCreate: Boolean = false,
    val rows: List<PaymentLink> = emptyList()
)

@Serializable
data class CollectionGroup(
    val day: String? = null,
    val method: String? = null,
    val name: String? = null,
    @SerialName("name_bn") val nameBn: String? = null,
    val net: Double = 0.0,
    val count: Int = 0
)

@Serializable
data class CollectionLine(
    val id: String,
    @SerialName("lead_id") val leadId: String,
    val lead: String = "",
    val kind: String = "payment",
    @SerialName("receipt_no") val receiptNo: String = "",
    val amount: Double = 0.0,
    val method: String = "",
    @SerialName("paid_at") val paidAt: String = "",
    val voided: Boolean = false
)

/** The Collection report (§3.10 8.7): admission-time money for a date range. */
@Serializable
data class CollectionReport(
    val received: Double = 0.0,
    val refunded: Double = 0.0,
    val net: Double = 0.0,
    val payments: Int = 0,
    val refunds: Int = 0,
    val voided: Int = 0,
    @SerialName("voided_amount") val voidedAmount: Double = 0.0,
    @SerialName("by_day") val byDay: List<CollectionGroup> = emptyList(),
    @SerialName("by_method") val byMethod: List<CollectionGroup> = emptyList(),
    @SerialName("by_person") val byPerson: List<CollectionGroup> = emptyList(),
    @SerialName("by_course") val byCourse: List<CollectionGroup> = emptyList(),
    val latest: List<CollectionLine> = emptyList()
)

/**
 * The payments of a date range for the Collection export (D261): base cells as `collection_payments` orders
 * them, then one per own payment field ([columns], English and Bangla labels). [more] when over 5,000.
 */
data class PaymentsTable(val columns: List<Pair<String, String>>, val rows: List<List<Any?>>, val more: Boolean)
