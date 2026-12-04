package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** An academic year as a lead or a form names it. */
@Serializable
data class YearRef(val id: String, val name: String, val status: String = "open", @SerialName("is_current") val isCurrent: Boolean = false)

/** The admission on the lead page (`lead_pipeline.admission`, spec §3.3 1.6). */
@Serializable
data class AdmissionInfo(
    @SerialName("admitted_at") val admittedAt: String? = null,
    val by: String? = null,
    val course: String? = null,
    val batch: String? = null,
    val section: String? = null,
    @SerialName("student_ref") val studentRef: String? = null,
    val note: String? = null,
    @SerialName("cancelled_at") val cancelledAt: String? = null,
    @SerialName("cancel_reason") val cancelReason: String? = null,
    @SerialName("cancel_note") val cancelNote: String? = null,
    @SerialName("cancelled_by") val cancelledBy: String? = null
) {
    /** "HSC Science · Morning · A" */
    val place: String get() = listOfNotNull(course, batch, section).joinToString(" · ")
}

/** `admission_form`: what the Mark admitted sheet needs on opening (§3.3 1.3). */
@Serializable
data class AdmissionForm(
    @SerialName("can_mark") val canMark: Boolean = false,
    @SerialName("batch_required") val batchRequired: Boolean = false,
    @SerialName("allow_overbooking") val allowOverbooking: Boolean = false,
    /** auto, manual or off */
    @SerialName("id_mode") val idMode: String = "auto",
    @SerialName("kept_ref") val keptRef: String? = null,
    val year: YearRef? = null,
    val courses: List<AdmissionCourse> = emptyList()
)

@Serializable
data class AdmissionCourse(
    val id: String,
    val name: String,
    @SerialName("name_bn") val nameBn: String? = null,
    @SerialName("short_code") val shortCode: String? = null,
    /** One of the lead's interested courses (★). */
    val interested: Boolean = false
)

/** `admission_batches`: a batch with its seats and sections. */
@Serializable
data class AdmissionBatch(
    val id: String,
    val name: String,
    @SerialName("start_date") val startDate: String? = null,
    @SerialName("class_time") val classTime: String? = null,
    val status: String = "open",
    @SerialName("seat_capacity") val seatCapacity: Int? = null,
    val taken: Int = 0,
    val left: Int? = null,
    val sections: List<SectionRef> = emptyList()
) {
    val full: Boolean get() = left == 0
}

@Serializable
data class SectionRef(val id: String, val name: String)

/** `preview_student_ref`: the ID the admission would give now. */
@Serializable
data class StudentRefPreview(val mode: String = "auto", val ref: String? = null, val full: Boolean = false, val message: String? = null)

/** `mark_admitted`'s answer. */
@Serializable
data class AdmitResult(
    @SerialName("student_ref") val studentRef: String? = null,
    val place: String? = null,
    @SerialName("seats_left") val seatsLeft: Int? = null
)

/** One row of Settings → Academic years (`academic_years_list`). */
@Serializable
data class AcademicYear(
    val id: String,
    val name: String,
    @SerialName("start_date") val startDate: String,
    @SerialName("end_date") val endDate: String,
    @SerialName("admission_opens") val admissionOpens: String? = null,
    @SerialName("admission_closes") val admissionCloses: String? = null,
    val status: String = "open",
    @SerialName("is_current") val isCurrent: Boolean = false,
    val leads: Int = 0,
    val admitted: Int = 0
)

/** One card of the Students tab (`students_list` rows, §3.4 2.3). */
@Serializable
data class StudentRow(
    val id: String,
    val name: String,
    val phone: String? = null,
    @SerialName("student_ref") val studentRef: String? = null,
    @SerialName("admitted_at") val admittedAt: String? = null,
    val course: String? = null,
    @SerialName("course_bn") val courseBn: String? = null,
    val batch: String? = null,
    val section: String? = null,
    @SerialName("assigned_name") val assignedName: String? = null,
    val rating: String? = null,
    val starred: Boolean = false
)

@Serializable
data class StudentsPage(val rows: List<StudentRow> = emptyList(), val total: Int = 0)

/** Seats of one batch on the summary strip. */
@Serializable
data class SeatLine(
    @SerialName("batch_id") val batchId: String,
    val course: String,
    val batch: String,
    val taken: Int = 0,
    val capacity: Int = 0
)

/** `students_summary`: the totals strip and the Home card (§3.4 2.3 item 5, 2.5). */
@Serializable
data class StudentsSummary(
    val students: Int = 0,
    @SerialName("new_month") val newMonth: Int = 0,
    val mine: Int = 0,
    @SerialName("no_section") val noSection: Int = 0,
    val seats: List<SeatLine> = emptyList(),
    val years: List<YearRef> = emptyList()
)
