package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** The guardians card (`lead_guardians`, spec §3.1 0.9.2 item 3). */
@Serializable
data class LeadGuardians(
    /** self or child */
    val model: String = "self",
    val max: Int = 4,
    @SerialName("can_edit") val canEdit: Boolean = false,
    val guardians: List<Guardian> = emptyList(),
    val siblings: List<Sibling> = emptyList()
)

@Serializable
data class Guardian(
    val id: String,
    val relation: String? = null,
    val name: String? = null,
    val phone: String? = null,
    val whatsapp: String? = null,
    val occupation: String? = null,
    val nid: String? = null,
    @SerialName("is_primary") val isPrimary: Boolean = false
)

/** Another lead sharing a guardian phone. */
@Serializable
data class Sibling(
    val id: String,
    val name: String,
    val admitted: Boolean = false,
    val stage: String? = null,
    @SerialName("stage_bn") val stageBn: String? = null,
    @SerialName("stage_kind") val stageKind: String? = null,
    val course: String? = null,
    @SerialName("student_ref") val studentRef: String? = null
)
