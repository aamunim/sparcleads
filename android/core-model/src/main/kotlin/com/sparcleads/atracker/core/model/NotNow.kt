package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** A school, college or coaching centre leads go to instead (§2.59 B). */
@Serializable
data class Competitor(
    val id: String,
    val name: String,
    val kind: String = "other",
    val area: String? = null,
    @SerialName("is_active") val isActive: Boolean = true,
    @SerialName("merged_into") val mergedInto: String? = null
)

/** The main reasons of a Not Now list, each with its active sub-reasons, in order. */
fun notNowTree(all: List<LookupItem>, courseIds: List<String> = emptyList()): List<Pair<LookupItem, List<LookupItem>>> {
    val active = all.filter { it.isActive }
    return active.filter { it.parentId == null && (it.courseIds.isEmpty() || it.courseIds.any { c -> c in courseIds }) }
        .sortedBy { it.sortOrder }
        .map { r -> r to active.filter { it.parentId == r.id }.sortedBy { it.sortOrder } }
}

@Serializable
data class NotNowCount(
    val id: String? = null,
    val name: String = "",
    @SerialName("name_bn") val nameBn: String? = null,
    @SerialName("group_key") val groupKey: String? = null,
    val count: Int = 0,
    val subs: List<NotNowCount> = emptyList(),
    val typed: Boolean = false
)

@Serializable
data class NotNowBy(
    val key: String? = null,
    val label: String = "",
    val count: Int = 0,
    @SerialName("top_reason") val topReason: String? = null
)

@Serializable
data class NotNowReport(
    val total: Int = 0,
    @SerialName("avg_days") val avgDays: Int? = null,
    val reasons: List<NotNowCount> = emptyList(),
    val by: List<NotNowBy> = emptyList(),
    val competitors: List<NotNowCount> = emptyList()
)

@Serializable
data class NotNowLead(
    val id: String,
    val name: String,
    @SerialName("lost_at") val lostAt: String? = null,
    val reason: String = "",
    @SerialName("reason_bn") val reasonBn: String? = null,
    @SerialName("sub_reason") val subReason: String? = null,
    val competitor: String? = null,
    val assigned: String? = null
)
