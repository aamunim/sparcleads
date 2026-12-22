package com.sparcleads.atracker.feature.leads

import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.data.ListDesignPrefs
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ListViews
import com.sparcleads.atracker.core.model.SavedFilter
import com.sparcleads.atracker.core.model.StudentCardDesign
import com.sparcleads.atracker.core.model.StudentPicks
import com.sparcleads.atracker.core.model.StudentRow
import com.sparcleads.atracker.core.model.ViewRole
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Avatar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.CircleIconButton
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import java.time.Instant
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlinx.serialization.json.JsonObject

// The Students list's cards and saved views (D309).

/** The facts under the name, in the design's order; one the student has no value for is left out. */
@Composable
private fun studentFacts(s: StudentRow, design: StudentCardDesign, zone: ZoneId): String = design.facts.mapNotNull { key ->
    when (key) {
        "course" -> s.course?.let { localName(it, s.courseBn) }
        "batch" -> s.batch
        "section" -> s.section?.let { stringResource(S.string.students_sec, it) }
        "admitted" -> LeadTime.day(s.admittedAt, zone)?.let { stringResource(S.string.students_admitted_on, it) }
        "phone" -> s.phone
        "assigned_to" -> s.assignedName
        "guardian" -> s.guardian?.let { stringResource(S.string.cd_guardian_v, it) }
        else -> LeadTime.dayTime(s.nextFollowUpAt, zone)?.let { stringResource(S.string.scd_next_call_v, it) }
    }
}.joinToString(" · ")

@Composable
private fun StudentMarks(s: StudentRow, marks: List<String>) = marks.forEach { m ->
    when (m) {
        "steps" -> if (s.confirmedAt != null) {
            Pill("✓", At.colors.ok)
        } else if (s.wfNextReady) {
            Pill(stringResource(S.string.wf_ready), At.colors.info)
        }
        "fee_due" -> s.feeDue?.takeIf { it > 0 }?.let { Pill(taka(it), At.colors.danger) }
        "papers" -> if (s.papersMissing > 0) Pill("📄 " + s.papersMissing, At.colors.warn)
        else -> s.studentRef?.let { Pill(it, At.colors.info) }
    }
}

/** One student as the design says. With buttons or three marks, the marks go under the facts so the name keeps its room. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun StudentLine(s: StudentRow, design: StudentCardDesign, zone: ZoneId, onCall: () -> Unit, onClick: () -> Unit) {
    val c = At.colors
    val context = LocalContext.current
    // the classic list design (D227) leaves out the avatar so more rows fit
    val classic = ListDesignPrefs.design(context).collectAsState().value == ListDesignPrefs.CLASSIC
    val facts = studentFacts(s, design, zone)
    val shown = design.marks.count { m ->
        when (m) {
            "steps" -> s.confirmedAt != null || s.wfNextReady
            "fee_due" -> (s.feeDue ?: 0.0) > 0
            "papers" -> s.papersMissing > 0
            else -> s.studentRef != null
        }
    }
    if (design.actions.isEmpty() && shown <= 2) {
        ListLine(title = s.name, sub = facts, leading = if (classic) null else ({ Avatar(s.name, size = 40.dp) }), onClick = onClick) {
            StudentMarks(s, design.marks)
        }
        return
    }
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        if (!classic) Avatar(s.name, size = 40.dp)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(s.name, style = At.type.name, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (facts.isNotEmpty()) {
                Text(facts, style = At.type.bodySmall, color = c.textMuted, maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                StudentMarks(s, design.marks)
            }
        }
        design.actions.forEach { a ->
            val wa = s.whatsappNumber ?: s.phone
            if (a == "call" && s.phone != null) {
                CircleIconButton(
                    AtIcons.Phone,
                    stringResource(S.string.lcard_call_a11y, s.name),
                    onCall,
                    container = c.ok.fg,
                    tint = c.onPrimary,
                    size = 40.dp
                )
            }
            if (a == "whatsapp" && (wa != null || s.whatsappUsername != null)) {
                CircleIconButton(AtIcons.MessageCircle, stringResource(S.string.lcard_wa_a11y, s.name), {
                    openLeadWhatsApp(context, wa, s.whatsappUsername, null, WaTrack(s.id, s.name, "lead_list")).message?.let {
                        Toast.makeText(context, it, Toast.LENGTH_SHORT).show()
                    }
                }, container = c.whatsapp.bg, tint = c.whatsapp.fg, size = 40.dp)
            }
        }
    }
}

/** What the save dialog asks the server to keep. */
internal data class StudentViewEdit(
    val id: String?,
    val name: String,
    val shared: Boolean,
    val roles: List<String>,
    val sort: String?,
    val filters: JsonObject
)

/** The views, then "Edit view" while one of mine shows, or "Save view" when the picks are not a view yet. */
@Composable
internal fun StudentViewChips(
    views: ListViews,
    picks: StudentPicks,
    onPick: (SavedFilter) -> Unit,
    onSave: (StudentViewEdit) -> Unit,
    onDelete: (SavedFilter) -> Unit
) {
    var open by remember { mutableStateOf(false) }
    val showing = views.views.firstOrNull { picks.shows(it) }
    val canSave = showing == null && !picks.isPlain
    if (open) {
        StudentViewDialog(showing, picks, views.canShare, views.roles, { open = false }, {
            open = false
            onSave(it)
        }, {
            open = false
            onDelete(it)
        })
    }
    if (views.views.isEmpty() && !canSave) return
    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        views.views.forEach { v ->
            FilterPill(v.name, v.id == showing?.id, { onPick(v) }, icon = if (v.isShared) AtIcons.Users else AtIcons.Bookmark)
        }
        if (showing?.canEdit == true) FilterPill(stringResource(S.string.view_edit), false, { open = true }, icon = AtIcons.Pencil)
        if (canSave) FilterPill(stringResource(S.string.scd_save_view), false, { open = true }, icon = AtIcons.Plus)
    }
}

@Composable
private fun StudentViewDialog(
    editing: SavedFilter?,
    picks: StudentPicks,
    canShare: Boolean,
    roles: List<ViewRole>,
    onDismiss: () -> Unit,
    onSave: (StudentViewEdit) -> Unit,
    onDelete: (SavedFilter) -> Unit
) {
    var name by remember { mutableStateOf(editing?.name.orEmpty()) }
    var shared by remember { mutableStateOf(editing?.isShared ?: false) }
    var forRoles by remember { mutableStateOf(editing?.roleKeys.orEmpty()) }
    AlertDialog(
        onDismissRequest = onDismiss,
        shape = AtShape.dialog,
        containerColor = At.colors.surface,
        title = { Text(stringResource(if (editing == null) S.string.scd_save_view else S.string.view_edit), style = At.type.heading) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(stringResource(S.string.scd_view_keeps), style = At.type.bodySmall, color = At.colors.textMuted)
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it.take(40) },
                    label = { Text(stringResource(S.string.lfs_name)) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                if (canShare) ViewAudience(shared, forRoles, roles, onShared = { shared = it }, onRoles = { forRoles = it })
                if (editing != null) {
                    AtButton(
                        stringResource(S.string.scd_view_delete),
                        { onDelete(editing) },
                        kind = ButtonKind.Danger,
                        icon = AtIcons.Trash2,
                        compact = true
                    )
                }
            }
        },
        confirmButton = {
            AtButton(stringResource(S.string.common_save), {
                onSave(
                    StudentViewEdit(
                        editing?.id,
                        name,
                        shared,
                        if (shared) forRoles else emptyList(),
                        if (editing != null) editing.sort else picks.sort.takeIf { it != "newest" },
                        picks.toJson()
                    )
                )
            }, enabled = name.isNotBlank(), compact = true)
        },
        dismissButton = { AtButton(stringResource(S.string.common_cancel), onDismiss, kind = ButtonKind.Ghost, compact = true) }
    )
}

/** Settings → Students tab → Card design (D309). */
@Composable
fun StudentCardDesignScreen(repo: LeadRepository, zone: ZoneId, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val s = rememberSetting(repo, "student_card_design", StudentCardDesign::from) { it.toJson() }
    StudentCardDesignBody(
        design = s.draft,
        zone = zone,
        changed = s.draft != null && s.draft != s.loaded,
        loadError = s.loadError,
        error = s.error,
        saved = s.saved,
        busy = s.busy,
        onChange = { s.edit(it) },
        onSave = s.save,
        onRetry = { s.tries++ },
        onBack = onBack
    )
}

@Composable
fun StudentCardDesignBody(
    design: StudentCardDesign?,
    zone: ZoneId,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    onChange: (StudentCardDesign) -> Unit,
    onSave: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    AtScreen(
        stringResource(S.string.scd_title),
        onBack = onBack,
        subtitle = stringResource(S.string.scd_sub),
        bottomBar = if (design != null) {
            { SettingsSaveBar(saved, null, changed && !busy, onSave) }
        } else {
            null
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) LoadFailed(loadError, onRetry)
            if (design == null && loadError == null) Loading()
            if (design == null) return@Column
            if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)

            CapText(stringResource(S.string.lc_preview))
            val now = remember { Instant.now() }
            val sample = StudentRow(
                id = "sample",
                name = stringResource(S.string.cd_sample_name),
                phone = "01300001234",
                studentRef = "2027-014",
                admittedAt = now.minus(3, ChronoUnit.DAYS).toString(),
                course = "BBA",
                batch = stringResource(S.string.scd_sample_batch),
                section = "A",
                assignedName = stringResource(S.string.cd_sample_person),
                guardian = stringResource(S.string.cd_sample_guardian),
                nextFollowUpAt = now.plus(1, ChronoUnit.DAYS).toString(),
                papersMissing = 2,
                feeDue = 5000.0,
                wfNextReady = true
            )
            RowGroup(rows = listOf { StudentLine(sample, design, zone, onCall = {}, onClick = {}) })

            CapText(stringResource(S.string.cd_facts, design.facts.size, StudentCardDesign.MAX_FACTS))
            Picks(
                StudentCardDesign.FACTS.map { it to stringResource(studentPartLabel(it)) },
                design.facts,
                StudentCardDesign.MAX_FACTS
            ) { onChange(design.toggleFact(it)) }

            CapText(stringResource(S.string.scd_marks, design.marks.size, StudentCardDesign.MARKS.size))
            Picks(
                StudentCardDesign.MARKS.map { it to stringResource(studentPartLabel(it)) },
                design.marks,
                StudentCardDesign.MARKS.size
            ) { onChange(design.toggleMark(it)) }
            Text(stringResource(S.string.scd_marks_help), style = At.type.bodySmall, color = c.textMuted)

            CapText(stringResource(S.string.cd_actions, design.actions.size, StudentCardDesign.ACTIONS.size))
            Picks(
                listOf("call" to stringResource(S.string.la_call), "whatsapp" to stringResource(S.string.la_whatsapp)),
                design.actions,
                StudentCardDesign.ACTIONS.size
            ) { onChange(design.toggleAction(it)) }
            Text(stringResource(S.string.cd_order_help), style = At.type.bodySmall, color = c.textMuted)
        }
    }
}

private fun studentPartLabel(key: String) = when (key) {
    "course" -> S.string.cd_f_course
    "batch" -> S.string.scd_f_batch
    "section" -> S.string.scd_f_section
    "admitted" -> S.string.scd_f_admitted
    "phone" -> S.string.cd_f_phone
    "assigned_to" -> S.string.cd_f_assigned
    "guardian" -> S.string.cd_f_guardian
    "next_call" -> S.string.students_sort_next_call
    "steps" -> S.string.scd_m_steps
    "fee_due" -> S.string.students_chip_fee_due
    "papers" -> S.string.students_chip_papers
    else -> S.string.students_sort_id
}
