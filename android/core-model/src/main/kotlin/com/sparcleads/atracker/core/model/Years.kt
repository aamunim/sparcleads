package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** One person on the waitlist of a full batch (`waitlist_entries`, spec §3.1 0.9.2 item 1). */
@Serializable
data class WaitlistEntry(
    val id: String,
    @SerialName("lead_id") val leadId: String,
    val lead: String,
    val phone: String? = null,
    @SerialName("course_id") val courseId: String,
    val course: String? = null,
    @SerialName("course_bn") val courseBn: String? = null,
    @SerialName("batch_id") val batchId: String? = null,
    val batch: String? = null,
    /** waiting or offered (a seat is held until [offerExpiresAt]) */
    val status: String = "waiting",
    val priority: Boolean = false,
    val note: String? = null,
    val position: Int? = null,
    @SerialName("added_at") val addedAt: String? = null,
    @SerialName("added_by") val addedBy: String? = null,
    @SerialName("offered_at") val offeredAt: String? = null,
    @SerialName("offer_expires_at") val offerExpiresAt: String? = null,
    @SerialName("assigned_name") val assignedName: String? = null,
    @SerialName("can_edit") val canEdit: Boolean = false
) {
    val offered get() = status == "offered"
}

@Serializable
data class WaitlistPage(@SerialName("can_edit") val canEdit: Boolean = false, val rows: List<WaitlistEntry> = emptyList())

/** A batch "Create next year" would copy (`year_create_next` dry run, §3.2 0.10.2). */
@Serializable
data class NextYearBatch(
    val course: String? = null,
    val from: String,
    val name: String,
    val seats: Int? = null,
    @SerialName("new_seats") val newSeats: Int? = null
)

@Serializable
data class NextYearPlan(val id: String? = null, val batches: List<NextYearBatch> = emptyList())

/** `year_close_preview` (§3.2 0.10.3). */
@Serializable
data class YearClosePreview(
    val year: YearRef,
    @SerialName("next_years") val nextYears: List<YearRef> = emptyList(),
    val stages: List<CloseStage> = emptyList(),
    val waitlist: Int = 0,
    val admitted: Int = 0,
    @SerialName("last_close") val lastClose: LastClose? = null
)

@Serializable
data class CloseStage(
    @SerialName("stage_id") val stageId: String,
    val name: String,
    @SerialName("name_bn") val nameBn: String? = null,
    val leads: Int = 0,
    val hot: Int = 0,
    val warm: Int = 0,
    val cold: Int = 0
)

@Serializable
data class LastClose(
    val id: String,
    @SerialName("closed_at") val closedAt: String,
    val summary: CloseResult = CloseResult(),
    @SerialName("can_undo") val canUndo: Boolean = false
)

@Serializable
data class CloseResult(
    val id: String? = null,
    val carried: Int = 0,
    val bank: Int = 0,
    @SerialName("not_now") val notNow: Int = 0,
    val waitlist: Int = 0,
    val to: String? = null
)

@Serializable
data class YearUndoResult(val back: Int = 0, val changed: Int = 0)
