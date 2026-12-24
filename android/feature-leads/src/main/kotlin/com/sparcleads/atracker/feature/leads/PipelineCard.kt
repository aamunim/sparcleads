package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.AdmitResult
import com.sparcleads.atracker.core.model.Competitor
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.Stage
import com.sparcleads.atracker.core.model.StageCheck
import com.sparcleads.atracker.core.model.notNowTree
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.Card
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.LinkText
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.TextButton
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset

/** The lead page's pipeline card (§2.25 A1.2): step bar, course chips, Not Now, reopen. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun PipelineCard(vm: LeadPageViewModel, state: LeadPageState, lookups: Lookups, zone: ZoneId, startNotNow: Boolean = false) {
    val d = state.detail ?: return
    val lead = d.lead ?: return
    val canEdit = d.canEdit && lead.deletedAt == null
    val current = lookups.stage(lead.stageId) ?: return
    var moveTo by remember { mutableStateOf<Stage?>(null) }
    var lostOpen by remember { mutableStateOf(false) }
    // from the long-press sheet's Not Now (D279): open the Not Now sheet once, not again after it is closed
    var notNowAsked by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(startNotNow) {
        if (startNotNow && !notNowAsked && current.kind == "open" && canEdit) lostOpen = true
        notNowAsked = true
    }
    var reopenOpen by remember { mutableStateOf(false) }
    var admitOpen by remember { mutableStateOf(false) }
    var cancelOpen by remember { mutableStateOf(false) }
    var admitted by remember { mutableStateOf<AdmitResult?>(null) }
    var yearOpen by remember { mutableStateOf(false) }
    var placeOpen by remember { mutableStateOf(false) }
    val p = state.pipeline

    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                CapText(stringResource(S.string.pipe_title), Modifier.weight(1f))
                Text(
                    current.displayName(),
                    style = At.type.label.copy(fontSize = 14.sp),
                    color = stageColor(current.color)?.darken() ?: At.colors.primary
                )
            }
            when (current.kind) {
                "open" -> {
                    // "🎓 Stages of" chips when the lead has two or more courses
                    if (lead.courseIds.size >= 2) {
                        CapText(stringResource(S.string.pipe_stages_of))
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            lead.courseIds.forEach { c ->
                                val course = lookups.courses.firstOrNull { it.id == c } ?: return@forEach
                                FilterChip(
                                    selected = lead.pipelineCourseId == c,
                                    enabled = canEdit && !state.busy,
                                    onClick = { if (lead.pipelineCourseId != c) vm.setCourse(c) },
                                    label = { Text(course.displayName()) }
                                )
                            }
                        }
                    }
                    val steps = lookups.openStagesFor(lead.pipelineCourseId)
                    val currentIndex = steps.indexOfFirst { it.id == current.id }
                    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        steps.forEachIndexed { i, s ->
                            StepPill(
                                text = s.displayName() + (if (s.askDate) " · " + stringResource(S.string.pipe_date_mark) else ""),
                                done = i < currentIndex,
                                current = s.id == current.id,
                                color = stageColor(s.color)?.darken() ?: At.colors.primary,
                                enabled = canEdit && !state.busy
                            ) {
                                when {
                                    s.id == current.id -> if (s.askDate) moveTo = s
                                    s.askDate || s.noteRequired || s.requirements.isNotEmpty() -> moveTo = s
                                    else -> vm.move(s, null, null) {}
                                }
                            }
                        }
                    }
                    Text(stringResource(S.string.pipe_hint), style = At.type.bodySmall, color = At.colors.textMuted)
                    state.waitlist?.let { w ->
                        WaitlistLine(w, zone, canEdit && w.canEdit && !state.busy) {
                            vm.waitlistClose(w.id, if (w.offered) "declined" else "removed") {}
                        }
                    }
                    YearLine(p.year?.name, canEdit && !state.busy) { yearOpen = true }
                    if (canEdit && p.canAdmit) AdmitButton(enabled = !state.busy) { admitOpen = true }
                    if (canEdit) {
                        AtButton(
                            stringResource(S.string.pipe_not_now),
                            { lostOpen = true },
                            Modifier.fillMaxWidth(),
                            kind = ButtonKind.DangerOutline,
                            enabled = !state.busy
                        )
                    }
                }
                "lost" -> {
                    Text(stringResource(S.string.pipe_lost_title), style = MaterialTheme.typography.titleSmall)
                    state.pipeline.lost?.let { lost ->
                        Text(listOfNotNull(LeadTime.day(lost.at, zone), lost.reason).joinToString(" · "))
                        lost.by?.let { Text(stringResource(S.string.pipe_by, it), style = MaterialTheme.typography.bodySmall) }
                        lost.note?.let { Text("“$it”", style = MaterialTheme.typography.bodySmall) }
                    }
                    state.pipeline.followUp?.takeIf { it.purpose == "revive" }?.let { f ->
                        Text(stringResource(S.string.pipe_try_again_on, LeadTime.day(f.dueAt, zone) ?: f.dueAt))
                    }
                    // §3.11: a Not Now lead can be admitted directly
                    YearLine(p.year?.name, canEdit && !state.busy) { yearOpen = true }
                    if (canEdit && p.canAdmit) AdmitButton(enabled = !state.busy) { admitOpen = true }
                    if (canEdit) {
                        Button(enabled = !state.busy, onClick = {
                            reopenOpen = true
                        }) { Text(stringResource(S.string.pipe_reopen)) }
                    }
                }
                "cancelled" -> {
                    Text(stringResource(S.string.pipe_cancelled_title), style = MaterialTheme.typography.titleSmall)
                    p.admission?.let { AdmissionBlock(it, zone) }
                    if (canEdit) {
                        Button(enabled = !state.busy, onClick = {
                            reopenOpen = true
                        }) { Text(stringResource(S.string.pipe_reopen)) }
                    }
                }
                else -> {
                    Text(stringResource(S.string.pipe_admitted_title), style = MaterialTheme.typography.titleSmall)
                    p.admission?.let { AdmissionBlock(it, zone) }
                    if (canEdit && p.admission?.admittedAt != null && state.workflow?.canAct != false) {
                        AtButton(
                            stringResource(S.string.place_change),
                            { placeOpen = true },
                            Modifier.fillMaxWidth(),
                            kind = ButtonKind.Outline,
                            enabled = !state.busy
                        )
                    }
                    if (canEdit && p.canCancel && p.admission?.admittedAt != null) {
                        AtButton(
                            stringResource(S.string.cancel_title),
                            { cancelOpen = true },
                            Modifier.fillMaxWidth(),
                            kind = ButtonKind.DangerOutline,
                            enabled = !state.busy
                        )
                    }
                }
            }
        }
    }

    moveTo?.let { s ->
        var check by remember(s.id) { mutableStateOf<StageCheck?>(null) }
        LaunchedEffect(s.id) {
            if (s.id != current.id && s.requirements.isNotEmpty()) vm.stageCheck(s).onSuccess { check = it }
        }
        MoveStageDialog(lead.id, s, isCurrent = s.id == current.id, zone, busy = state.busy, check = check, onMove = {
                note,
                due,
                override
            ->
            vm.move(s, note, due, override) {
                moveTo =
                    null
            }
        }, onDismiss = { moveTo = null })
    }
    if (lostOpen) {
        LostDialog(lead.id, lookups, lead.courseIds, zone, state.busy, loadCompetitors = { vm.competitors() }, onSave = { c ->
            vm.markLost(c) { lostOpen = false }
        }, onDismiss = {
            lostOpen =
                false
        })
    }
    if (admitOpen) {
        AdmitSheet(
            leadId = lead.id,
            leadName = lead.name,
            zone = zone,
            busy = state.busy,
            error = state.error,
            papersMissing = state.papers?.missing ?: 0,
            rules = state.rules("admission"),
            studentFields = state.recordDefs("student"),
            loadForm = { vm.admissionForm() },
            loadBatches = { c, y -> vm.admissionBatches(c, y) },
            onWaitlist = { c, b, note -> vm.waitlistAdd(c, b, note) { admitOpen = false } },
            preview = { c, b, s -> vm.previewStudentRef(c, b, s) },
            onSave = { choice ->
                vm.admit(choice) {
                    admitOpen = false
                    admitted = it
                }
            },
            onDismiss = { admitOpen = false }
        )
    }
    admitted?.let { AdmittedDialog(it) { admitted = null } }
    if (cancelOpen) {
        CancelAdmissionSheet(
            leadId = lead.id,
            leadName = lead.name,
            place = p.admission?.place.orEmpty(),
            busy = state.busy,
            error = state.error,
            onSave = { r, n -> vm.cancelAdmission(r, n) { cancelOpen = false } },
            onDismiss = { cancelOpen = false }
        )
    }
    if (yearOpen) {
        LeadYearSheet(
            leadName = lead.name,
            currentYearId = p.year?.id,
            busy = state.busy,
            error = state.error,
            loadYears = { vm.openYears() },
            onSave = { y -> vm.setYear(y) { yearOpen = false } },
            onDismiss = { yearOpen = false }
        )
    }
    if (placeOpen) {
        PlacementSheet(
            leadName = lead.name,
            place = p.admission?.place.orEmpty(),
            yearId = p.year?.id,
            courses = lookups.courses,
            busy = state.busy,
            error = state.error,
            loadBatches = { c, y -> vm.admissionBatches(c, y) },
            onSave = { c, b, sec -> vm.setPlacement(c, b, sec) { placeOpen = false } },
            onDismiss = { placeOpen = false }
        )
    }
    if (reopenOpen) {
        ReopenDialog(lead.id, lookups.openStagesFor(lead.pipelineCourseId), state.busy, onSave = { st, n ->
            vm.reopen(st, n) { reopenOpen = false }
        }, onDismiss = {
            reopenOpen =
                false
        })
    }
}

/** MoveStageSheet (§2.25 A1.3): date chips and picker when the stage asks, a note when it needs one. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun MoveStageDialog(
    leadId: String,
    stage: Stage,
    isCurrent: Boolean,
    zone: ZoneId,
    busy: Boolean,
    check: StageCheck?,
    onMove: (String?, String?, Boolean) -> Unit,
    onDismiss: () -> Unit
) {
    var note by remember { mutableStateOf("") }
    var due by remember { mutableStateOf<Instant?>(null) }
    var picking by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    val now = remember { Instant.now() }
    val dateLabel = stage.dateLabel ?: stringResource(S.string.move_date_default)
    var override by remember { mutableStateOf(false) }
    val missing = check?.missing.orEmpty()
    val needNote = (stage.noteRequired && !isCurrent) || override
    val errDate = stringResource(S.string.move_err_date, dateLabel.lowercase())
    val errFuture = stringResource(S.string.move_err_future)
    val errNote = stringResource(S.string.move_err_note)
    AtSheet(
        title = stringResource(if (isCurrent) S.string.move_change_title else S.string.move_title, stage.displayName()),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy && (missing.isEmpty() || override), onClick = {
                problem = when {
                    stage.askDate && due == null -> errDate
                    due != null && due!!.isBefore(Instant.now()) -> errFuture
                    needNote && note.isBlank() -> errNote
                    else -> null
                }
                if (problem == null) onMove(note, due?.toString(), override)
            }) { Text(stringResource(if (isCurrent) S.string.common_save else S.string.move_button)) }
        }
    ) {
        if (missing.isNotEmpty()) {
            Banner(stringResource(S.string.stage_missing, missing.joinToString(", ")), At.colors.warn, icon = AtIcons.TriangleAlert)
            if (check?.canOverride == true) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(S.string.stage_move_anyway), Modifier.weight(1f))
                    Switch(override, onCheckedChange = { override = it })
                }
            }
        }
        if (stage.askDate) {
            CapText("$dateLabel *")
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                LeadTime.stageDateChips(now, zone).forEach { (p, at) ->
                    FilterChip(selected = due == at, onClick = {
                        due = at
                    }, label = { Text(stringResource(presetLabel(p)) + " 11:00") })
                }
            }
            TextButton(onClick = { picking = true }) { Text(stringResource(S.string.move_pick_date)) }
            due?.let {
                Text(
                    stringResource(S.string.move_reminder, LeadTime.dayTime(it.toString(), zone).orEmpty()),
                    style = MaterialTheme.typography.bodySmall
                )
            }
        } else if (stage.followUpDays != null) {
            Text(
                if (stage.followUpDays ==
                    0
                ) {
                    stringResource(S.string.move_hint_followup_today)
                } else {
                    stringResource(S.string.move_hint_followup_days, stage.followUpDays!!)
                },
                style = MaterialTheme.typography.bodySmall
            )
        }
        OutlinedTextField(
            value = note,
            onValueChange = { note = it.take(1000) },
            label = { Text(stringResource(if (needNote) S.string.move_note_required else S.string.move_note_optional)) },
            placeholder = { Text(stringResource(if (stage.askDate) S.string.move_note_hint_date else S.string.move_note_hint)) },
            minLines = 2,
            modifier = Modifier.fillMaxWidth()
        )
        VoiceNoteButton(leadId, "stage")
        problem?.let { Text(it, color = At.colors.danger.fg) }
    }
    if (picking) {
        DateTimePickerDialog(zone, hour = 11, onPicked = {
            due = it
            picking = false
        }, onDismiss = { picking = false })
    }
}

/** What the Not Now sheet hands back. */
data class LostChoice(
    val reasonId: String,
    val subReasonId: String?,
    val competitorId: String?,
    val competitorText: String?,
    val note: String,
    val reviveAt: String?
)

/**
 * LostSheet (§2.25 A1.5, §2.59 C): reason chips, sub-reason chips, "Where did they go?" when the
 * reason asks, the note (required per reason), and try again later (pre-filled from the reason).
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun LostDialog(
    leadId: String,
    lookups: Lookups,
    courseIds: List<String>,
    zone: ZoneId,
    busy: Boolean,
    loadCompetitors: suspend () -> List<Competitor>,
    onSave: (LostChoice) -> Unit,
    onDismiss: () -> Unit
) {
    val tree = remember(lookups) { notNowTree(lookups.lostReasons, courseIds) }
    var reason by remember { mutableStateOf<String?>(null) }
    var sub by remember { mutableStateOf<String?>(null) }
    var competitors by remember { mutableStateOf<List<Competitor>>(emptyList()) }
    var competitor by remember { mutableStateOf<String?>(null) }
    var search by remember { mutableStateOf("") }
    var typed by remember { mutableStateOf<String?>(null) }
    var note by remember { mutableStateOf("") }
    var revive by remember { mutableStateOf<Instant?>(null) }
    var problem by remember { mutableStateOf<String?>(null) }
    val now = remember { Instant.now() }
    LaunchedEffect(Unit) { competitors = loadCompetitors() }
    val chosen = tree.firstOrNull { it.first.id == reason }
    val chosenSub = chosen?.second?.firstOrNull { it.id == sub }
    val needNote = chosen?.first?.noteRequired == true || chosenSub?.noteRequired == true
    val asks = chosen?.first?.asksCompetitor == true
    val errReason = stringResource(S.string.lost_err_reason)
    val errNote = stringResource(S.string.lost_err_note, chosen?.first?.displayName().orEmpty())
    val errWhere = stringResource(S.string.nn_err_where)
    AtSheet(
        title = stringResource(S.string.pipe_not_now),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy, danger = true, onClick = {
                val r = reason
                problem = when {
                    r == null -> errReason
                    asks && competitor == null && typed == null -> errWhere
                    needNote && note.isBlank() -> errNote
                    else -> null
                }
                if (problem == null && r != null) {
                    onSave(
                        LostChoice(
                            reasonId = r,
                            subReasonId = sub,
                            competitorId = competitor.takeIf { asks },
                            competitorText = typed.takeIf { asks },
                            note = note,
                            reviveAt = revive?.toString()
                        )
                    )
                }
            }) { Text(stringResource(S.string.lost_button)) }
        }
    ) {
        CapText(stringResource(S.string.lost_why))
        if (tree.isEmpty()) Text(stringResource(S.string.lost_no_reasons))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            tree.forEach { (r, _) ->
                FilterChip(selected = reason == r.id, onClick = {
                    if (reason != r.id) {
                        reason = r.id
                        sub = null
                        r.suggestReviveMonths?.let { m -> revive = LeadTime.tryAgain(now, zone, m.toLong()) }
                    }
                }, label = { Text(r.displayName()) })
            }
        }
        chosen?.second?.takeIf { it.isNotEmpty() }?.let { subs ->
            CapText(stringResource(S.string.nn_more_detail))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                subs.forEach { r ->
                    FilterChip(selected = sub == r.id, onClick = {
                        sub = if (sub ==
                            r.id
                        ) {
                            null
                        } else {
                            r.id
                        }
                    }, label = { Text(r.displayName()) })
                }
            }
        }
        if (asks) {
            CapText(stringResource(S.string.nn_where))
            OutlinedTextField(
                value = search,
                onValueChange = {
                    search = it.take(80)
                    typed = null
                },
                placeholder = { Text(stringResource(S.string.nn_where_search)) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
            val q = search.trim()
            val shown = competitors.filter { q.isEmpty() || it.name.contains(q, ignoreCase = true) }.take(12)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                shown.forEach { c ->
                    FilterChip(selected = competitor == c.id, onClick = {
                        competitor = if (competitor == c.id) null else c.id
                        typed = null
                    }, label = { Text(c.name) })
                }
                if (q.isNotEmpty() && competitors.none { it.name.equals(q, ignoreCase = true) }) {
                    FilterChip(selected = typed == q, onClick = {
                        typed = if (typed == q) null else q
                        competitor = null
                    }, label = { Text(stringResource(S.string.nn_where_typed, q)) })
                }
            }
        }
        OutlinedTextField(
            value = note,
            onValueChange = { note = it.take(1000) },
            label = { Text(stringResource(if (needNote) S.string.move_note_required else S.string.move_note_optional)) },
            placeholder = { Text(stringResource(S.string.lost_note_hint)) },
            minLines = 2,
            modifier = Modifier.fillMaxWidth()
        )
        VoiceNoteButton(leadId, "lost")
        CapText(stringResource(S.string.lost_try_again))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            FilterChip(selected = revive == null, onClick = { revive = null }, label = { Text(stringResource(S.string.lost_no)) })
            listOf(1L to S.string.lost_1m, 3L to S.string.lost_3m, 6L to S.string.lost_6m).forEach { (m, label) ->
                val at = LeadTime.tryAgain(now, zone, m)
                FilterChip(selected = revive == at, onClick = { revive = at }, label = { Text(stringResource(label)) })
            }
        }
        Text(
            revive?.let { stringResource(S.string.lost_comes_back, LeadTime.day(it.toString(), zone).orEmpty()) }
                ?: stringResource(S.string.lost_leaves),
            style = MaterialTheme.typography.bodySmall
        )
        problem?.let { Text(it, color = At.colors.danger.fg) }
    }
}

/** ReopenSheet (§2.25 A1.6): back to an open stage, Interested first. */
@Composable
private fun ReopenDialog(leadId: String, stages: List<Stage>, busy: Boolean, onSave: (String?, String?) -> Unit, onDismiss: () -> Unit) {
    var target by remember { mutableStateOf(stages.firstOrNull { it.key == "interested" }?.id ?: stages.firstOrNull()?.id) }
    var note by remember { mutableStateOf("") }
    AtSheet(
        title = stringResource(S.string.reopen_title),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy, onClick = { onSave(target, note) }) { Text(stringResource(S.string.pipe_reopen)) }
        }
    ) {
        Text(stringResource(S.string.reopen_back_to))
        stages.forEach { s ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                RadioButton(selected = target == s.id, onClick = { target = s.id })
                Text(s.displayName())
            }
        }
        OutlinedTextField(
            value = note,
            onValueChange = {
                note = it.take(1000)
            },
            placeholder = { Text(stringResource(S.string.reopen_note_hint)) },
            modifier = Modifier.fillMaxWidth()
        )
        VoiceNoteButton(leadId, "reopen")
        Text(stringResource(S.string.reopen_hint), style = MaterialTheme.typography.bodySmall)
    }
}

/** The lead page's "⏰ Next call" card (§2.42.4), for open and Not Now leads. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun NextCallCard(vm: LeadPageViewModel, state: LeadPageState, lookups: Lookups, zone: ZoneId) {
    val d = state.detail ?: return
    val lead = d.lead ?: return
    val kind = lookups.stage(lead.stageId)?.kind
    if (kind != "open" && kind != "lost") return
    val f = state.pipeline.followUp
    val late = f != null && LeadTime.parse(f.dueAt)?.isBefore(Instant.now()) == true
    // late, or an open lead with no next call: the quick times show straight away (D283)
    var setting by remember(late, f == null) { mutableStateOf(late || (f == null && kind == "open")) }
    var removing by remember { mutableStateOf(false) }
    var picking by remember { mutableStateOf(false) }
    val now = remember(setting) { Instant.now() }
    val canAct = lead.deletedAt == null && !state.busy
    val tone = when {
        f == null -> At.colors.neutral
        late -> At.colors.danger
        else -> At.colors.info
    }
    Column(
        Modifier.fillMaxWidth().clip(AtShape.tile).background(tone.bg).padding(horizontal = 14.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Icon(AtIcons.Clock, null, Modifier.size(20.dp), tint = tone.strong)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                val time = if (f == null) stringResource(S.string.next_not_set) else LeadTime.dayTime(f.dueAt, zone) ?: f.dueAt
                Text(
                    stringResource(S.string.next_title) + " · " + time + if (late) " " + stringResource(S.string.next_overdue) else "",
                    style = At.type.name,
                    color = tone.fg
                )
                f?.note?.let { Text("“$it”", style = At.type.bodySmall, color = At.colors.textBody) }
            }
            Text(
                stringResource(if (f == null) S.string.next_set else S.string.next_change),
                style = At.type.label.copy(fontSize = 14.sp),
                color = if (canAct) tone.fg else At.colors.textFaint,
                modifier = Modifier
                    .clip(AtShape.chip)
                    .background(At.colors.surface)
                    .clickable(enabled = canAct, role = Role.Button) { setting = !setting }
                    .padding(horizontal = 16.dp, vertical = 9.dp)
            )
        }
        if (setting) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                LeadTime.nextCallChips(now, zone).forEach { (p, at) ->
                    FilterChip(
                        selected = false,
                        enabled = canAct,
                        onClick = { vm.scheduleNextCall(at.toString(), null) { setting = false } },
                        label = { Text(stringResource(presetLabel(p)) + " · " + LeadTime.dayTime(at.toString(), zone)) }
                    )
                }
                FilterChip(selected = false, onClick = { picking = true }, label = { Text(stringResource(S.string.move_pick_date)) })
                if (f != null) {
                    FilterChip(
                        selected = false,
                        enabled = canAct,
                        onClick = { removing = true },
                        label = { Text(stringResource(S.string.next_remove), color = At.colors.danger.fg) }
                    )
                }
            }
        }
    }
    if (picking) {
        DateTimePickerDialog(zone, hour = 10, onPicked = { at ->
            picking = false
            vm.scheduleNextCall(at.toString(), null) { setting = false }
        }, onDismiss = { picking = false })
    }
    if (removing) {
        AlertDialog(
            onDismissRequest = { removing = false },
            text = { Text(stringResource(S.string.next_remove_confirm)) },
            confirmButton = {
                TextButton(onClick = {
                    removing = false
                    vm.removeNextCall()
                }) { Text(stringResource(S.string.next_remove)) }
            },
            dismissButton = { TextButton(onClick = { removing = false }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
}

/** A day, then a time, in the institution's time zone. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun DateTimePickerDialog(zone: ZoneId, hour: Int, onPicked: (Instant) -> Unit, onDismiss: () -> Unit) {
    val dateState = rememberDatePickerState()
    var day by remember { mutableStateOf<LocalDate?>(null) }
    if (day == null) {
        DatePickerDialog(
            onDismissRequest = onDismiss,
            confirmButton = {
                TextButton(onClick = {
                    dateState.selectedDateMillis?.let { day = Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate() }
                }) { Text(stringResource(S.string.common_save)) }
            },
            dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) } }
        ) { DatePicker(state = dateState) }
    } else {
        val timeState = rememberTimePickerState(initialHour = hour, initialMinute = 0)
        AlertDialog(
            onDismissRequest = onDismiss,
            text = { TimePicker(state = timeState) },
            confirmButton = {
                TextButton(onClick = { onPicked(day!!.atTime(timeState.hour, timeState.minute).atZone(zone).toInstant()) }) {
                    Text(stringResource(S.string.common_save))
                }
            },
            dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
}

internal fun presetLabel(p: LeadTime.Preset) = when (p) {
    LeadTime.Preset.IN_1_HOUR -> S.string.preset_in_1_hour
    LeadTime.Preset.IN_2_HOURS -> S.string.preset_in_2_hours
    LeadTime.Preset.THIS_EVENING -> S.string.preset_this_evening
    LeadTime.Preset.TOMORROW -> S.string.preset_tomorrow
    LeadTime.Preset.IN_2_DAYS -> S.string.preset_in_2_days
    LeadTime.Preset.IN_3_DAYS -> S.string.preset_in_3_days
    LeadTime.Preset.NEXT_WEEK -> S.string.preset_next_week
}

/** A stage colour "#RRGGBB", or null. */
internal fun stageColor(hex: String?): Color? = hex?.removePrefix("#")?.toLongOrNull(16)?.let { Color(0xFF000000 or it) }

/** One step of the pipeline bar (mockup #4): done steps tinted with a tick, the current one filled. */
@Composable
private fun StepPill(text: String, done: Boolean, current: Boolean, color: Color, enabled: Boolean, onClick: () -> Unit) {
    val c = At.colors
    val bg = when {
        current -> color
        done -> c.info.bg
        else -> c.surface
    }
    val fg = when {
        current -> Color.White
        done -> c.info.fg
        else -> c.textMuted
    }
    Row(
        Modifier
            .clip(AtShape.chip)
            .background(bg)
            .let { if (!current && !done) it.border(1.dp, c.outline, AtShape.chip) else it }
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        if (done) Icon(AtIcons.Check, null, Modifier.size(14.dp), tint = fg)
        Text(text, style = At.type.label.copy(fontSize = 14.sp), color = fg, maxLines = 1)
    }
}

/** "Year: 2026" with a Change link on open and Not Now leads (D273). */
@Composable
private fun YearLine(name: String?, canChange: Boolean, onChange: () -> Unit) {
    if (name == null && !canChange) return
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(
            stringResource(S.string.yr_line, name ?: "—"),
            style = At.type.bodySmall,
            color = At.colors.textMuted,
            modifier = Modifier.weight(1f)
        )
        if (canChange) LinkText(stringResource(S.string.yr_change), onClick = onChange)
    }
}
