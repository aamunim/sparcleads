package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

// The plan and its meters (§8.2 item 4, §8.5.2) and support access (§8.2 item 6, §8.4.6).

@Serializable
data class PlanMeter(
    val meter: String = "",
    val used: Int = 0,
    val max: Int? = null,
    val mode: String = "soft",
    val percent: Int? = null,
    /** ok, warn (80 %+) or full (100 %+). */
    val level: String = "ok"
) {
    /** 0..1 for a progress bar; null when unlimited. */
    val fraction: Float? get() = max?.let { m -> if (m <= 0) 1f else (used.toFloat() / m).coerceIn(0f, 1f) }
}

@Serializable
data class PlanInfo(
    val key: String = "",
    @SerialName("name_en") val nameEn: String = "",
    @SerialName("name_bn") val nameBn: String = "",
    val version: Int = 1,
    @SerialName("price_monthly_bdt") val priceMonthly: Double? = null,
    @SerialName("price_yearly_bdt") val priceYearly: Double? = null,
    val period: String = "monthly",
    @SerialName("renews_at") val renewsAt: String? = null
) {
    fun name(bangla: Boolean): String = if (bangla) nameBn else nameEn
}

@Serializable
data class PlanStatus(
    val plan: PlanInfo? = null,
    val status: String = "active",
    @SerialName("trial_ends_at") val trialEndsAt: String? = null,
    @SerialName("paid_until") val paidUntil: String? = null,
    val meters: List<PlanMeter> = emptyList()
) {
    /** The meters worth a warning on Home or the plan page. */
    val warnings: List<PlanMeter> get() = meters.filter { it.level != "ok" }
}

@Serializable
data class SupportGrant(
    val id: String = "",
    val purpose: String = "",
    /** view or fix. */
    val access: String = "view",
    @SerialName("act_as_role") val actAsRole: String = "admin",
    val hours: Int = 4,
    /** requested, active, denied, ended or expired. */
    val state: String = "requested",
    @SerialName("requested_by") val requestedBy: String? = null,
    @SerialName("requested_at") val requestedAt: String? = null,
    @SerialName("decided_by") val decidedBy: String? = null,
    @SerialName("ends_at") val endsAt: String? = null
)

@Serializable
data class SupportBanner(
    val id: String = "",
    @SerialName("ends_at") val endsAt: String? = null,
    val access: String = "view",
    val by: String? = null,
    @SerialName("can_end") val canEnd: Boolean = false
)

// Billing (§8.5, 8-F): the institution's invoices, the plans it can buy and a price quote.

@Serializable
data class Invoice(
    val id: String = "",
    val number: String = "",
    /** subscription or renewal. */
    val kind: String = "subscription",
    val period: String = "monthly",
    @SerialName("period_start") val periodStart: String? = null,
    @SerialName("period_end") val periodEnd: String? = null,
    val subtotal: Double = 0.0,
    val discount: Double = 0.0,
    @SerialName("vat_amount") val vatAmount: Double = 0.0,
    val total: Double = 0.0,
    /** open, paid or void. */
    val status: String = "open",
    @SerialName("due_at") val dueAt: String? = null,
    @SerialName("paid_at") val paidAt: String? = null,
    @SerialName("created_at") val createdAt: String? = null,
    val plan: String? = null,
    @SerialName("pay_path") val payPath: String? = null,
    @SerialName("page_path") val pagePath: String? = null,
    @SerialName("slip_sent") val slipSent: Boolean = false
) {
    /** The public page to pay it on, or null when it can't be paid or there is no web host. */
    fun payUrl(webBase: String?): String? = if (status == "open" && payPath != null &&
        webBase != null
    ) {
        webBase.trimEnd('/') + payPath
    } else {
        null
    }
}

@Serializable
data class BillingPlan(
    val key: String = "",
    @SerialName("name_en") val nameEn: String = "",
    @SerialName("name_bn") val nameBn: String = "",
    val monthly: Double? = null,
    val yearly: Double? = null
) {
    fun name(bangla: Boolean): String = if (bangla && nameBn.isNotBlank()) nameBn else nameEn
}

@Serializable
data class BillingPayment(
    val id: String = "",
    val invoice: String = "",
    val method: String = "",
    val amount: Double = 0.0,
    val status: String = "",
    val reference: String? = null,
    val at: String? = null
)

@Serializable
data class BillingStatus(
    val status: String = "active",
    @SerialName("paid_until") val paidUntil: String? = null,
    @SerialName("trial_ends_at") val trialEndsAt: String? = null,
    @SerialName("can_manage") val canManage: Boolean = false,
    val invoices: List<Invoice> = emptyList(),
    val payments: List<BillingPayment> = emptyList(),
    val plans: List<BillingPlan> = emptyList()
) {
    val openInvoices: List<Invoice> get() = invoices.filter { it.status == "open" }
}

@Serializable
data class CouponInfo(val code: String = "", val text: String = "")

@Serializable
data class BillingQuote(
    val subtotal: Double = 0.0,
    val discount: Double = 0.0,
    @SerialName("vat_rate") val vatRate: Double = 0.0,
    @SerialName("vat_amount") val vatAmount: Double = 0.0,
    val total: Double = 0.0,
    val coupon: CouponInfo? = null
)
