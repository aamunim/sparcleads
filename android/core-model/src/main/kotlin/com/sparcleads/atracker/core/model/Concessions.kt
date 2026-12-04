package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** A concession type (§3.17): percent or fixed, with its rules; given from a fee talk as a discount. */
@Serializable
data class ConcessionType(
    val id: String = "",
    val key: String = "",
    @SerialName("label_en") val labelEn: String = "",
    @SerialName("label_bn") val labelBn: String? = null,
    val basis: String = "percent",
    val value: Double = 0.0,
    @SerialName("max_amount") val maxAmount: Double? = null,
    @SerialName("fee_name") val feeName: String? = null,
    @SerialName("course_ids") val courseIds: List<String> = emptyList(),
    @SerialName("eligibility_note") val eligibilityNote: String? = null,
    @SerialName("paper_id") val paperId: String? = null,
    val stacking: String = "additive",
    @SerialName("cap_percent") val capPercent: Double? = null,
    val suggest: String? = null,
    @SerialName("valid_from") val validFrom: String? = null,
    @SerialName("valid_to") val validTo: String? = null,
    val active: Boolean = false,
    val used: Int = 0
)

@Serializable
data class NamedRef(val id: String, val name: String, @SerialName("name_bn") val nameBn: String? = null)

@Serializable
data class ConcessionTypes(
    @SerialName("can_edit") val canEdit: Boolean = false,
    val rows: List<ConcessionType> = emptyList(),
    val papers: List<NamedRef> = emptyList(),
    val courses: List<NamedRef> = emptyList(),
    @SerialName("fee_names") val feeNames: List<String> = emptyList()
)

/** One line of the discount sheet's concessions: what the type gives on this fee talk, or why not. */
@Serializable
data class ConcessionOption(
    val id: String,
    val key: String = "",
    @SerialName("label_en") val labelEn: String = "",
    @SerialName("label_bn") val labelBn: String? = null,
    val basis: String = "percent",
    val value: Double = 0.0,
    @SerialName("eligibility_note") val eligibilityNote: String? = null,
    val suggested: Boolean = false,
    val amount: Double? = null,
    val problem: String? = null
)
