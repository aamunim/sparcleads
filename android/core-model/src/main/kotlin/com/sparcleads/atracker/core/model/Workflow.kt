package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** The confirmation steps card of an admitted lead (`workflow_card`, spec §3.6, §3.8). */
@Serializable
data class WorkflowCard(
    val enabled: Boolean = false,
    val admitted: Boolean = false,
    @SerialName("confirmed_at") val confirmedAt: String? = null,
    @SerialName("can_act") val canAct: Boolean = false,
    @SerialName("external_ids") val externalIds: List<WfId> = emptyList(),
    val steps: List<WfStep> = emptyList()
) {
    /** The first step not done yet, or null when every step is done. */
    val next get() = steps.firstOrNull { it.doneAt == null }
}

/** An outside ID such as the NU Admission ID. */
@Serializable
data class WfId(val key: String, val label: String, @SerialName("label_bn") val labelBn: String? = null, val value: String? = null)

@Serializable
data class WfStep(
    val key: String,
    val label: String,
    @SerialName("label_bn") val labelBn: String? = null,
    val icon: String? = null,
    @SerialName("undo_reason") val undoReason: Boolean = true,
    @SerialName("needs_ids") val needsIds: List<String> = emptyList(),
    @SerialName("done_at") val doneAt: String? = null,
    @SerialName("done_by") val doneBy: String? = null,
    val note: String? = null,
    /** What is still missing before the step can be done, in both languages. */
    val missing: List<WfMissing> = emptyList(),
    @SerialName("can_act") val canAct: Boolean = false
)

@Serializable
data class WfMissing(
    /** previous_step, external_id, paid_at_least, papers_complete or placement_complete */
    val kind: String,
    val id: String? = null,
    val en: String,
    val bn: String? = null
)

/** A built-in preset (`workflow_presets`, §3.8 6.4). */
@Serializable
data class WfPreset(
    val key: String,
    val name: String,
    @SerialName("name_bn") val nameBn: String? = null,
    val steps: List<WfPresetStep> = emptyList()
)

@Serializable
data class WfPresetStep(val key: String, val label: String, @SerialName("label_bn") val labelBn: String? = null, val icon: String? = null)

/** The result of `workflow_bulk`: how many are ready and, by first reason, how many are not. */
@Serializable
data class WfBulk(
    val ready: Int = 0,
    val already: Int = 0,
    val skipped: Int = 0,
    val blocked: Map<String, Int> = emptyMap(),
    val applied: Boolean = false
)

/** A course with its own admission fee (null = the default in the setting). */
@Serializable
data class CourseAdmissionFee(
    val id: String,
    val name: String,
    @SerialName("name_bn") val nameBn: String? = null,
    @SerialName("admission_fee") val admissionFee: Double? = null,
    @SerialName("is_active") val isActive: Boolean = true
)
