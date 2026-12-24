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
    @SerialName("course_id") val courseId: String? = null,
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
    /** block, warn or allow (§3.3 1.8) */
    @SerialName("papers_on_admit") val papersOnAdmit: String = "warn",
    @SerialName("kept_ref") val keptRef: String? = null,
    val year: YearRef? = null,
    val courses: List<AdmissionCourse> = emptyList(),
    /** The lead's branch (D290). */
    @SerialName("branch_id") val branchId: String? = null,
    /** False when Settings → Structure hides the batch level: a class's one batch is picked by itself. */
    @SerialName("show_batches") val showBatches: Boolean = true,
    /** The active branches, only when there are two or more. */
    val branches: List<StructBranch>? = null,
    /** The active departments, only when Settings → Structure has them on (D293). */
    val departments: List<Department>? = null
) {
    val asksBranch: Boolean get() = (branches?.size ?: 0) > 1
    val asksDepartment: Boolean get() = !departments.isNullOrEmpty()

    /** The departments of a branch and those for every branch; all of them with no branch picked. */
    fun departmentsIn(branch: String?): List<Department> =
        departments.orEmpty().filter { branch == null || !asksBranch || it.branchId == null || it.branchId == branch }

    fun departmentName(id: String?): String? = departments?.firstOrNull { it.id == id }?.name

    /**
     * The classes of a branch and those for every branch (all of them with no branch picked), narrowed to a
     * department when one is picked.
     */
    fun coursesIn(branch: String?, department: String? = null): List<AdmissionCourse> = courses.filter {
        (branch == null || !asksBranch || it.branchId == null || it.branchId == branch) &&
            (department == null || !asksDepartment || it.departmentId == department)
    }

    /** The branch the sheet opens on: the lead's, else the picked class's. */
    fun startBranch(courseId: String?): String? = if (!asksBranch) null else branchId ?: courses.firstOrNull { it.id == courseId }?.branchId
}

@Serializable
data class AdmissionCourse(
    val id: String,
    val name: String,
    @SerialName("name_bn") val nameBn: String? = null,
    @SerialName("short_code") val shortCode: String? = null,
    /** The class's branch, or null for every branch (D290). */
    @SerialName("branch_id") val branchId: String? = null,
    /** The class's department, if any (D293). */
    @SerialName("department_id") val departmentId: String? = null,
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
    /** Seats held for waitlist offers that have not run out. */
    val held: Int = 0,
    val waiting: Int = 0,
    val left: Int? = null,
    val sections: List<SectionRef> = emptyList()
) {
    val full: Boolean get() = left == 0
}

/** A section of a batch; with its own seat limit (D295) it says how many seats are left. */
@Serializable
data class SectionRef(val id: String, val name: String, val seats: Int? = null, val left: Int? = null) {
    val full: Boolean get() = left == 0
}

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
    val admitted: Int = 0,
    @SerialName("level_id") val levelId: String? = null,
    val level: String? = null
) {
    /** "2027 · School" for a year of one level (D328), else its name. */
    val label: String get() = listOfNotNull(name, level).joinToString(" · ")
}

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
    val guardian: String? = null,
    @SerialName("whatsapp_number") val whatsappNumber: String? = null,
    @SerialName("whatsapp_username") val whatsappUsername: String? = null,
    @SerialName("next_follow_up_at") val nextFollowUpAt: String? = null,
    val rating: String? = null,
    @SerialName("papers_missing") val papersMissing: Int = 0,
    @SerialName("fee_due") val feeDue: Double? = null,
    @SerialName("fee_paid") val feePaid: Double = 0.0,
    @SerialName("fee_status") val feeStatus: String? = null,
    /** The next confirmation step (§3.6), whether it is ready, and when every step was done. */
    @SerialName("wf_next") val wfNext: String? = null,
    @SerialName("wf_next_ready") val wfNextReady: Boolean = false,
    @SerialName("confirmed_at") val confirmedAt: String? = null,
    val starred: Boolean = false
)

@Serializable
data class StudentsPage(val rows: List<StudentRow> = emptyList(), val total: Int = 0, val steps: List<WfPresetStep> = emptyList())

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
    @SerialName("papers_missing") val papersMissing: Int = 0,
    @SerialName("fee_due") val feeDue: Int = 0,
    @SerialName("steps_ready") val stepsReady: Int = 0,
    @SerialName("not_confirmed") val notConfirmed: Int = 0,
    val confirmed: Int = 0,
    val seats: List<SeatLine> = emptyList(),
    val years: List<YearRef> = emptyList()
)

/** `lead_papers`: the Papers card (§3.7 5.2). */
@Serializable
data class LeadPapers(
    @SerialName("kept_at") val keptAt: String? = null,
    val required: Int = 0,
    val received: Int = 0,
    val missing: Int = 0,
    @SerialName("can_edit") val canEdit: Boolean = false,
    /** Papers the applicant sent that nobody has checked (D316). */
    @SerialName("files_waiting") val filesWaiting: Int = 0,
    val papers: List<LeadPaper> = emptyList()
)

@Serializable
data class LeadPaper(
    val id: String,
    val name: String,
    @SerialName("name_bn") val nameBn: String? = null,
    val description: String? = null,
    @SerialName("is_required") val isRequired: Boolean = true,
    /** false: no longer for this lead's course, but ticked before */
    val applies: Boolean = true,
    /** received, not_needed, or null (not received) */
    val status: String? = null,
    @SerialName("copy_type") val copyType: String? = null,
    @SerialName("kept_at") val keptAt: String? = null,
    val note: String? = null,
    @SerialName("received_at") val receivedAt: String? = null,
    @SerialName("received_by") val receivedBy: String? = null,
    @SerialName("returned_at") val returnedAt: String? = null,
    @SerialName("returned_by") val returnedBy: String? = null,
    val files: List<PaperFile> = emptyList()
)

/** One file the applicant sent for a paper (D316). */
@Serializable
data class PaperFile(
    val id: String,
    val name: String = "",
    val mime: String = "application/pdf",
    val size: Int = 0,
    val path: String = "",
    /** waiting, accepted or rejected */
    val status: String = "waiting",
    val reason: String? = null,
    val at: String? = null,
    val by: String? = null
) {
    val isWaiting: Boolean get() = status == "waiting"
    val isPdf: Boolean get() = mime == "application/pdf"
    val extension: String get() = when (mime) {
        "image/jpeg" -> "jpg"
        "image/png" -> "png"
        "image/webp" -> "webp"
        else -> "pdf"
    }
}

/** `set_lead_paper`'s answer: what is still missing, and the Ready stage to offer. */
@Serializable
data class PaperResult(val missing: Int = 0, val ready: ReadyStage? = null)

@Serializable
data class ReadyStage(
    val id: String,
    val name: String,
    @SerialName("name_bn") val nameBn: String? = null,
    @SerialName("needs_more") val needsMore: Boolean = false
)

/** One row of Settings → Required papers. */
@Serializable
data class AdmissionPaper(
    val id: String,
    val name: String,
    @SerialName("name_bn") val nameBn: String? = null,
    val description: String? = null,
    @SerialName("is_required") val isRequired: Boolean = true,
    @SerialName("course_ids") val courseIds: List<String> = emptyList(),
    @SerialName("sort_order") val sortOrder: Int = 0,
    @SerialName("is_active") val isActive: Boolean = true,
    /** The upload rule (D378): any, image or pdf; empty numbers are no limit of its own. */
    @SerialName("upload_accept") val uploadAccept: String = "any",
    @SerialName("img_width") val imgWidth: Int? = null,
    @SerialName("img_height") val imgHeight: Int? = null,
    @SerialName("img_max_kb") val imgMaxKb: Int? = null,
    @SerialName("pdf_max_kb") val pdfMaxKb: Int? = null
)

/**
 * A student ID rule for one course, batch or section (`student_id_rules`, §3.5, D272): its own pattern, or a range
 * of plain numbers. The most exact rule wins (section → batch → course); without one, the general pattern is used.
 */
@Serializable
data class StudentIdRule(
    val id: String,
    @SerialName("course_id") val courseId: String? = null,
    @SerialName("batch_id") val batchId: String? = null,
    @SerialName("section_id") val sectionId: String? = null,
    val kind: String = "pattern",
    val pattern: String? = null,
    @SerialName("range_start") val rangeStart: Long? = null,
    @SerialName("range_end") val rangeEnd: Long? = null
) {
    companion object {
        /** The rule set on exactly this place ("course", "batch" or "section"), not one it inherits. */
        fun at(rules: List<StudentIdRule>, level: String, id: String): StudentIdRule? = rules.firstOrNull {
            when (level) {
                "course" -> it.courseId == id
                "batch" -> it.batchId == id
                else -> it.sectionId == id
            }
        }

        /** The rule that gives IDs for a place: its section's, else its batch's, else its course's. */
        fun effective(rules: List<StudentIdRule>, courseId: String, batchId: String?, sectionId: String?): StudentIdRule? =
            sectionId?.let { at(rules, "section", it) } ?: batchId?.let { at(rules, "batch", it) } ?: at(rules, "course", courseId)

        /** Why a rule cannot be saved: "pattern" (needs {000}, at most 40 letters) or "range"; null when it can. */
        fun problem(kind: String, pattern: String, start: String, end: String): String? = when (kind) {
            "pattern" -> if (Regex("\\{0+\\}").containsMatchIn(pattern) && pattern.trim().length <= 40) null else "pattern"
            "range" -> {
                val a = start.trim().toLongOrNull()
                val b = end.trim().toLongOrNull()
                if (a == null || b == null || a < 0 || b < a || b - a >= 100_000) "range" else null
            }
            else -> null
        }
    }
}
