package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.AdmissionBatch
import com.sparcleads.atracker.core.model.AdmissionForm
import com.sparcleads.atracker.core.model.AdmissionInfo
import com.sparcleads.atracker.core.model.AdmitResult
import com.sparcleads.atracker.core.model.CustomFields
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.model.FormRules
import com.sparcleads.atracker.core.model.StudentRefPreview
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.LinkText
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.TextButton
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZoneOffset
import kotlinx.serialization.json.JsonObject

/** What the Mark admitted sheet hands back. */
data class AdmitChoice(
    val courseId: String,
    val batchId: String?,
    val sectionId: String?,
    val admittedAt: String?,
    val studentRef: String?,
    val note: String?,
    /** The student's own values (D258), or null when the form shows none. */
    val custom: JsonObject? = null
)

/**
 * Mark admitted (§3.3 1.3, mockup #20): course (interested ★ first), batch with seats, section,
 * the student ID (the next one shown, or typed), the admission day and a note.
 */
@OptIn(ExperimentalLayoutApi::class, ExperimentalMaterial3Api::class)
@Composable
internal fun AdmitSheet(
    leadId: String,
    leadName: String,
    zone: ZoneId,
    busy: Boolean,
    error: String?,
    papersMissing: Int,
    rules: FormRules = FormRules(),
    studentFields: List<FieldDef> = emptyList(),
    loadForm: suspend () -> Result<AdmissionForm>,
    loadBatches: suspend (String, String?) -> List<AdmissionBatch>,
    preview: suspend (String, String?, String?) -> StudentRefPreview?,
    onSave: (AdmitChoice) -> Unit,
    onDismiss: () -> Unit,
    onWaitlist: ((String, String?, String?) -> Unit)? = null
) {
    var form by remember { mutableStateOf<AdmissionForm?>(null) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var course by remember { mutableStateOf<String?>(null) }
    var branch by remember { mutableStateOf<String?>(null) }
    var department by remember { mutableStateOf<String?>(null) }
    var batches by remember { mutableStateOf<List<AdmissionBatch>?>(null) }
    var batch by remember { mutableStateOf<String?>(null) }
    var section by remember { mutableStateOf<String?>(null) }
    var next by remember { mutableStateOf<StudentRefPreview?>(null) }
    var typing by remember { mutableStateOf(false) }
    var ref by remember { mutableStateOf("") }
    val today = remember { LocalDate.now(zone) }
    var day by remember { mutableStateOf(today) }
    var picking by remember { mutableStateOf(false) }
    var note by remember { mutableStateOf("") }
    var problem by remember { mutableStateOf<String?>(null) }
    // the student's own fields the Admission form shows (D258), with their conditions (D259)
    var raw by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    val picked = mapOf("course" to listOfNotNull(course))
    val shownFields = rules.visible(studentFields, raw, picked)
    var tried by remember { mutableStateOf(false) }
    val fieldProblems = shownFields.mapNotNull { f -> CustomFields.problem(f, raw[f.key])?.let { f.key to it } }.toMap()

    LaunchedEffect(Unit) {
        loadForm().onSuccess { f ->
            form = f
            course = f.courses.singleOrNull { it.interested }?.id ?: f.courses.singleOrNull()?.id
            branch = f.startBranch(course)
            department = f.courses.firstOrNull { it.id == course }?.departmentId?.takeIf { f.asksDepartment }
        }.onFailure { loadError = it.message }
    }
    LaunchedEffect(course) {
        batches = null
        batch = null
        section = null
        course?.let { c ->
            val list = loadBatches(c, form?.year?.id)
            batches = list
            // with the batch level hidden (D290) a class's one batch is picked by itself, sections and all
            val only = list.singleOrNull()?.takeIf { form?.showBatches == false }
            batch = only?.id ?: list.singleOrNull { !it.full && it.status != "closed" }?.id
            section = list.firstOrNull { it.id == batch }?.sections?.singleOrNull()?.id
        }
    }
    LaunchedEffect(course, batch, section) {
        next = null
        val c = course ?: return@LaunchedEffect
        if (form?.idMode == "auto" && form?.keptRef == null) next = preview(c, batch, section)
    }

    val f = form
    val chosenBatch = batches?.firstOrNull { it.id == batch }
    val errCourse = stringResource(S.string.admit_err_course)
    val errBatch = stringResource(S.string.admit_err_batch)
    val errSection = stringResource(S.string.admit_err_section)
    val errSectionFull = stringResource(S.string.admit_err_section_full)
    val errRef = stringResource(S.string.admit_err_ref)
    val errFull = stringResource(S.string.admit_err_full)
    val errNote = stringResource(S.string.rec_err_note)
    val errFields = stringResource(S.string.rf_err_fields)
    AtSheet(
        title = stringResource(S.string.admit_title),
        subtitle = leadName + (f?.year?.let { " · " + it.name } ?: ""),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy && f != null && f.canMark, onClick = {
                val form0 = f ?: return@Button
                val typedRef = ref.trim().takeIf { it.isNotEmpty() && (typing || form0.idMode == "manual") }
                problem = when {
                    course == null -> errCourse
                    batch == null && form0.batchRequired -> errBatch
                    chosenBatch != null && chosenBatch.sections.isNotEmpty() && section == null -> errSection
                    chosenBatch?.sections?.firstOrNull { it.id == section }?.full == true && !form0.allowOverbooking -> errSectionFull
                    chosenBatch != null && chosenBatch.full && !form0.allowOverbooking -> errFull
                    form0.idMode == "manual" && form0.keptRef == null && typedRef == null -> errRef
                    rules.required("note") && note.isBlank() -> errNote
                    fieldProblems.isNotEmpty() -> errFields
                    else -> null
                }
                tried = true
                if (problem == null) {
                    val at = if (day == today) null else day.atTime(LocalTime.NOON).atZone(zone).toInstant().toString()
                    val custom = if (shownFields.isEmpty()) null else rules.recordValues(studentFields, raw, JsonObject(emptyMap()), picked)
                    onSave(AdmitChoice(course!!, batch, section, at, typedRef, note.trim().ifEmpty { null }, custom))
                }
            }) { Text(stringResource(S.string.admit_button)) }
        }
    ) {
        if (f == null) {
            if (loadError != null) {
                Text(loadError!!, color = At.colors.danger.fg)
            } else {
                CircularProgressIndicator(Modifier.size(24.dp))
            }
            return@AtSheet
        }
        if (!f.canMark) Banner(stringResource(S.string.admit_not_allowed), At.colors.warn, icon = AtIcons.Lock)
        if (f.year?.status == "closed" || f.year?.status == "archived") {
            Banner(stringResource(S.string.admit_year_closed, f.year!!.name), At.colors.warn, icon = AtIcons.TriangleAlert)
        }

        if (papersMissing > 0 && f.papersOnAdmit != "allow") {
            Banner(
                stringResource(if (f.papersOnAdmit == "block") S.string.admit_papers_block else S.string.admit_papers_warn, papersMissing),
                if (f.papersOnAdmit == "block") At.colors.danger else At.colors.warn,
                icon = AtIcons.FileText
            )
        }

        AdmitClassPicks(
            f,
            AdmitPick(branch, department, course),
            onPick = { p ->
                branch = p.branch
                department = p.department
                course = p.course
            }
        )

        val list = batches
        val batchShown = f.showBatches || (list?.size ?: 0) > 1
        if (course != null) {
            if (batchShown) CapText(stringResource(if (f.batchRequired) S.string.admit_batch_required else S.string.admit_batch))
            when {
                !batchShown -> if (list == null) CircularProgressIndicator(Modifier.size(20.dp))
                list == null -> CircularProgressIndicator(Modifier.size(20.dp))
                list.isEmpty() -> Text(stringResource(S.string.admit_no_batches), style = At.type.bodySmall, color = At.colors.textMuted)
                else -> FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    if (!f.batchRequired) {
                        FilterPill(stringResource(S.string.admit_no_batch), selected = batch == null, onClick = {
                            batch = null
                            section = null
                        })
                    }
                    list.forEach { b ->
                        val tag = when {
                            b.status == "closed" -> " · " + stringResource(S.string.admit_closed)
                            b.full -> " · " + stringResource(S.string.admit_full)
                            else -> ""
                        }
                        FilterPill(b.name + tag, selected = batch == b.id, onClick = {
                            if (batch != b.id) {
                                batch = b.id
                                section = b.sections.singleOrNull()?.id
                            }
                        })
                    }
                }
            }
            chosenBatch?.let { b ->
                if (b.sections.isNotEmpty()) {
                    CapText(stringResource(S.string.admit_section))
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        b.sections.forEach { s ->
                            // a section with its own seats says how many are left (D295)
                            val label = when {
                                s.left == null -> s.name
                                s.full -> s.name + " · " + stringResource(S.string.admit_full)
                                else -> s.name + " · " + stringResource(S.string.admit_seats_left, s.left ?: 0)
                            }
                            FilterPill(label, selected = section == s.id, onClick = { section = s.id })
                        }
                    }
                }
                if (b.seatCapacity != null) {
                    AtCard {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                CapText(stringResource(S.string.admit_seats))
                                // with the batch level hidden the class names the seats, not its "Main" batch
                                val seatsOf = if (batchShown) {
                                    b.name
                                } else {
                                    f.courses.firstOrNull { it.id == course }?.let { localName(it.name, it.nameBn) }
                                        ?: b.name
                                }
                                Text(
                                    stringResource(S.string.admit_seats_taken, seatsOf, b.taken, b.seatCapacity ?: 0),
                                    style = At.type.body
                                )
                            }
                            Pill(
                                if (b.full) stringResource(S.string.admit_full) else stringResource(S.string.admit_seats_left, b.left ?: 0),
                                if (b.full) {
                                    At.colors.danger
                                } else if ((b.left ?: 0) <= 5) {
                                    At.colors.warn
                                } else {
                                    At.colors.ok
                                }
                            )
                        }
                        if (b.held > 0 || b.waiting > 0) {
                            Text(
                                stringResource(S.string.wl_batch_line, b.waiting, b.held),
                                style = At.type.bodySmall,
                                color = At.colors.textMuted
                            )
                        }
                    }
                    if (b.full && f.allowOverbooking.not() && onWaitlist != null) {
                        AtButton(
                            stringResource(S.string.wl_add_button, b.waiting + 1),
                            { onWaitlist(course ?: return@AtButton, b.id, note.trim().ifEmpty { null }) },
                            Modifier.fillMaxWidth(),
                            kind = ButtonKind.Tonal,
                            icon = AtIcons.Clock,
                            enabled = !busy,
                            compact = true
                        )
                    }
                }
            }
        }

        // the student ID (§3.5)
        when {
            f.keptRef != null -> IdCard(stringResource(S.string.admit_id_kept), f.keptRef!!)
            f.idMode == "manual" -> {
                CapText(stringResource(S.string.admit_id_required))
                RefField(ref) { ref = it }
            }
            f.idMode == "auto" -> {
                if (typing) {
                    CapText(stringResource(S.string.admit_id))
                    RefField(ref) { ref = it }
                    LinkText(stringResource(S.string.admit_id_auto), onClick = {
                        typing = false
                        ref = ""
                    })
                } else {
                    next?.let { p ->
                        if (p.full) {
                            Banner(p.message.orEmpty(), At.colors.danger, icon = AtIcons.TriangleAlert)
                        } else {
                            p.ref?.let { IdCard(stringResource(S.string.admit_id_next), it) }
                        }
                    }
                    LinkText(stringResource(S.string.admit_id_type), onClick = { typing = true })
                }
            }
        }

        // Settings → Forms (D257): the day and the note can be hidden, the note required
        if (!rules.hidden("admitted_at")) {
            CapText(stringResource(S.string.admit_date))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                FilterPill(stringResource(S.string.preset_today), selected = day == today, onClick = { day = today })
                FilterPill(stringResource(S.string.admit_yesterday), selected = day == today.minusDays(1), onClick = {
                    day = today.minusDays(1)
                })
                FilterPill(
                    if (day.isBefore(today.minusDays(1))) day.toString() else stringResource(S.string.move_pick_date),
                    selected = day.isBefore(today.minusDays(1)),
                    onClick = { picking = true },
                    icon = AtIcons.Calendar
                )
            }
        }
        if (!rules.hidden("note")) {
            OutlinedTextField(
                value = note,
                onValueChange = { note = it.take(1000) },
                label = { Text(stringResource(if (rules.required("note")) S.string.rec_note_required else S.string.move_note_optional)) },
                placeholder = { Text(stringResource(S.string.admit_note_hint)) },
                minLines = 2,
                modifier = Modifier.fillMaxWidth()
            )
        }
        VoiceNoteButton(leadId, "admission")
        if (shownFields.isNotEmpty()) {
            RecordFieldInputs(
                rules,
                shownFields,
                raw,
                if (tried) fieldProblems else fieldProblems.filterValues { it != "required" }
            ) { k, v -> raw = raw + (k to v) }
        }
        Text(stringResource(S.string.admit_hint), style = At.type.bodySmall, color = At.colors.textMuted)
        (problem ?: error)?.let { Text(it, color = At.colors.danger.fg) }
    }
    if (picking) {
        val state = rememberDatePickerState(initialSelectedDateMillis = day.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli())
        DatePickerDialog(
            onDismissRequest = { picking = false },
            confirmButton = {
                TextButton(onClick = {
                    state.selectedDateMillis?.let { ms ->
                        val d = Instant.ofEpochMilli(ms).atZone(ZoneOffset.UTC).toLocalDate()
                        if (!d.isAfter(today)) day = d
                    }
                    picking = false
                }) { Text(stringResource(S.string.common_save)) }
            },
            dismissButton = { TextButton(onClick = { picking = false }) { Text(stringResource(S.string.common_cancel)) } }
        ) { DatePicker(state = state) }
    }
}

@Composable
private fun RefField(value: String, onChange: (String) -> Unit) {
    OutlinedTextField(
        value = value,
        onValueChange = { onChange(it.take(40)) },
        placeholder = { Text(stringResource(S.string.admit_id_hint)) },
        singleLine = true,
        modifier = Modifier.fillMaxWidth()
    )
}

@Composable
private fun IdCard(label: String, ref: String) {
    AtCard(color = At.colors.info.bg, border = null) {
        CapText(label)
        Text(ref, style = At.type.title, color = At.colors.info.fg)
    }
}

/** After Mark admitted: the student ID and place, and seats left (§3.3 1.5). */
@Composable
internal fun AdmittedDialog(result: AdmitResult, onDismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        icon = { Icon(AtIcons.GraduationCap, null, tint = At.colors.ok.fg) },
        title = { Text(stringResource(S.string.admit_done_title)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                result.place?.let { Text(it, style = At.type.body) }
                result.studentRef?.let { Text(stringResource(S.string.admit_done_id, it), style = At.type.name) }
                result.seatsLeft?.let {
                    Text(
                        if (it == 0) stringResource(S.string.admit_done_full) else stringResource(S.string.admit_seats_left, it),
                        style = At.type.bodySmall,
                        color = if (it == 0) At.colors.warn.fg else At.colors.textMuted
                    )
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_ok)) } }
    )
}

/** The admitted (or cancelled) part of the pipeline card. */
@Composable
internal fun AdmissionBlock(a: AdmissionInfo, zone: ZoneId) {
    val cancelled = a.admittedAt == null && a.cancelledAt != null
    AtCard(color = if (cancelled) At.colors.neutral.bg else At.colors.ok.bg, border = null) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(
                if (cancelled) AtIcons.Undo2 else AtIcons.GraduationCap,
                null,
                Modifier.size(20.dp),
                tint = if (cancelled) At.colors.textMuted else At.colors.ok.fg
            )
            Text(a.place.ifEmpty { "—" }, style = At.type.name, modifier = Modifier.weight(1f))
            a.studentRef?.let { Pill(it, At.colors.info) }
        }
        if (cancelled) {
            Text(
                listOfNotNull(LeadTime.day(a.cancelledAt, zone), a.cancelReason, a.cancelledBy).joinToString(" · "),
                style = At.type.bodySmall,
                color = At.colors.textBody
            )
            a.cancelNote?.let { Text("“$it”", style = At.type.bodySmall, color = At.colors.textMuted) }
            a.studentRef?.let { Text(stringResource(S.string.cancel_id_kept_line), style = At.type.bodySmall, color = At.colors.textMuted) }
        } else {
            Text(
                listOfNotNull(LeadTime.day(a.admittedAt, zone), a.by?.let { stringResource(S.string.pipe_by, it) }).joinToString(" · "),
                style = At.type.bodySmall,
                color = At.colors.textBody
            )
            a.note?.let { Text("“$it”", style = At.type.bodySmall, color = At.colors.textMuted) }
        }
    }
}

/** Cancel admission (§3.3 1.7, mockup #27): a reason is needed; the seat is freed, the ID stays. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun CancelAdmissionSheet(
    leadId: String,
    leadName: String,
    place: String,
    busy: Boolean,
    error: String?,
    onSave: (String, String?) -> Unit,
    onDismiss: () -> Unit
) {
    val reasons = listOf(
        stringResource(S.string.cancel_r_other_college),
        stringResource(S.string.cancel_r_family),
        stringResource(S.string.cancel_r_fee),
        stringResource(S.string.cancel_r_mistake)
    )
    val otherLabel = stringResource(S.string.cancel_r_other)
    var reason by remember { mutableStateOf<String?>(null) }
    var note by remember { mutableStateOf("") }
    var problem by remember { mutableStateOf<String?>(null) }
    val errReason = stringResource(S.string.cancel_err_reason)
    AtSheet(
        title = stringResource(S.string.cancel_title),
        subtitle = listOf(leadName, place).filter { it.isNotEmpty() }.joinToString(" · "),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.cancel_keep)) }
            Button(enabled = !busy, danger = true, onClick = {
                val r = when (reason) {
                    null -> null
                    otherLabel -> note.trim().ifEmpty { null }
                    else -> reason
                }
                problem = if (r == null) errReason else null
                if (r != null) onSave(r, note.trim().ifEmpty { null }.takeIf { reason != otherLabel })
            }) { Text(stringResource(S.string.cancel_title)) }
        }
    ) {
        CapText(stringResource(S.string.cancel_why))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            (reasons + otherLabel).forEach { r -> FilterPill(r, selected = reason == r, onClick = { reason = r }) }
        }
        OutlinedTextField(
            value = note,
            onValueChange = { note = it.take(1000) },
            label = {
                Text(stringResource(if (reason == otherLabel) S.string.move_note_required else S.string.move_note_optional))
            },
            minLines = 2,
            modifier = Modifier.fillMaxWidth()
        )
        VoiceNoteButton(leadId, "cancel")
        Banner(stringResource(S.string.cancel_hint), At.colors.warn, icon = AtIcons.Info)
        (problem ?: error)?.let { Text(it, color = At.colors.danger.fg) }
    }
}

/** The pipeline card's admission buttons. */
@Composable
internal fun AdmitButton(enabled: Boolean, onClick: () -> Unit) {
    AtButton(
        stringResource(S.string.admit_title),
        onClick,
        Modifier.fillMaxWidth(),
        kind = ButtonKind.Ok,
        icon = AtIcons.GraduationCap,
        enabled = enabled
    )
}

/** What the place chips of Mark admitted hold: branch, department and class (D290, D293). */
internal data class AdmitPick(val branch: String?, val department: String?, val course: String?)

/**
 * The place chips of Mark admitted: branch (two or more branches, D290), department (when on, D293), then the
 * classes of those; picking a class picks its branch and department.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun AdmitClassPicks(f: AdmissionForm, pick: AdmitPick, onPick: (AdmitPick) -> Unit) {
    val (branch, department, course) = pick
    // a narrower choice drops a class (or department) that no longer fits
    fun narrowed(b: String?, d: String?): AdmitPick {
        val dep = d?.takeIf { id -> f.departmentsIn(b).any { it.id == id } }
        return AdmitPick(b, dep, course?.takeIf { id -> f.coursesIn(b, dep).any { it.id == id } })
    }
    if (f.asksBranch) {
        CapText(stringResource(S.string.lead_branch))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            FilterPill(stringResource(S.string.admit_all_branches), selected = branch == null, onClick = {
                onPick(narrowed(null, department))
            })
            f.branches.orEmpty().forEach { b ->
                FilterPill(b.name, selected = branch == b.id, onClick = { onPick(narrowed(b.id, department)) })
            }
        }
    }
    val departments = f.departmentsIn(branch)
    if (f.asksDepartment && departments.isNotEmpty()) {
        CapText(stringResource(S.string.lead_department))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            FilterPill(stringResource(S.string.admit_all_departments), selected = department == null, onClick = {
                onPick(narrowed(branch, null))
            })
            departments.forEach { d ->
                FilterPill(d.name, selected = department == d.id, onClick = { onPick(narrowed(branch, d.id)) })
            }
        }
    }
    val shownCourses = f.coursesIn(branch, department)
    CapText(stringResource(S.string.admit_course))
    if (shownCourses.isEmpty()) Text(stringResource(S.string.admit_no_courses), color = At.colors.textMuted)
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        shownCourses.forEach { c ->
            // with no department picked, the department tells two "Class Six"es apart
            val dep = if (department == null) f.departmentName(c.departmentId) else null
            FilterPill(
                (if (c.interested) "★ " else "") + listOfNotNull(localName(c.name, c.nameBn), dep).joinToString(" · "),
                selected = course == c.id,
                onClick = {
                    onPick(
                        AdmitPick(
                            if (c.branchId != null && f.asksBranch) c.branchId else branch,
                            if (f.asksDepartment) c.departmentId ?: department else department,
                            c.id
                        )
                    )
                }
            )
        }
    }
}
