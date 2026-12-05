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
