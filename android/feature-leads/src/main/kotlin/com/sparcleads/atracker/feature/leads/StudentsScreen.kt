package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ListViews
import com.sparcleads.atracker.core.model.LookupItem
import com.sparcleads.atracker.core.model.StudentCardDesign
import com.sparcleads.atracker.core.model.StudentPicks
import com.sparcleads.atracker.core.model.StudentRow
import com.sparcleads.atracker.core.model.StudentsSummary
import com.sparcleads.atracker.core.model.WfBulk
import com.sparcleads.atracker.core.model.WfPresetStep
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSearchField
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.StatTile
import com.sparcleads.atracker.core.ui.TextButton
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * The Students tab on the phone (§3.4 2.3, mockup #7): admitted students the person may see, with
 * the year, search (name, phone, student ID, guardian), quick chips, the totals strip and seats.
 * Paper, fee and confirmation-step chips; on "Steps ready", the officer marks the ready step on all.
 */
@Composable
fun StudentsScreen(
    repo: LeadRepository,
    courses: List<LookupItem>,
    zone: ZoneId,
    onOpen: (String) -> Unit,
    onCall: (String, String?) -> Unit,
    onBack: () -> Unit,
    showBack: Boolean
) {
    val scope = rememberCoroutineScope()
    var query by rememberSaveable { mutableStateOf("") }
    var chip by rememberSaveable { mutableStateOf("all") }
    var sort by rememberSaveable { mutableStateOf("newest") }
    var course by rememberSaveable { mutableStateOf<String?>(null) }
    val picks = StudentPicks(chip, course, sort)
    var views by remember { mutableStateOf(ListViews()) }
    var viewsTick by remember { mutableIntStateOf(0) }
    var design by remember { mutableStateOf(StudentCardDesign()) }
    var year by rememberSaveable { mutableStateOf<String?>(null) }
    var yearChosen by rememberSaveable { mutableStateOf(false) }
    var summary by remember { mutableStateOf<StudentsSummary?>(null) }
    var rows by remember { mutableStateOf<List<StudentRow>?>(null) }
    var total by remember { mutableIntStateOf(0) }
    var error by remember { mutableStateOf<String?>(null) }
    var loadingMore by remember { mutableStateOf(false) }
    var steps by remember { mutableStateOf<List<WfPresetStep>>(emptyList()) }
    var bulk by remember { mutableStateOf<Pair<WfPresetStep, WfBulk>?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    if (showBack) BackHandler(onBack = onBack)

    LaunchedEffect(viewsTick) { repo.studentViews().onSuccess { views = it } }
    LaunchedEffect(Unit) {
        repo.settings().onSuccess { all -> all["student_card_design"]?.let { (v, _) -> design = StudentCardDesign.from(v) } }
    }
    LaunchedEffect(year, reload) {
        repo.studentsSummary(year).onSuccess { s ->
            summary = s
            // the current year is the first choice; with a current year per level, all of them
            if (!yearChosen) {
                yearChosen = true
                s.years.singleOrNull { it.isCurrent }?.let { year = it.id }
            }
        }.onFailure { error = it.message }
    }
    LaunchedEffect(query, picks, year, yearChosen, reload) {
        if (!yearChosen) return@LaunchedEffect
        delay(if (query.isBlank()) 0 else 300)
        repo.students(query.trim().ifEmpty { null }, picks, year, 0).onSuccess {
            rows = it.rows
            total = it.total
            steps = it.steps
            error = null
        }.onFailure { error = it.message }
    }

    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).statusBarsPadding()) {
        AtTopBar(
            stringResource(S.string.students_title),
            onBack = if (showBack) onBack else null,
            backLabel = stringResource(S.string.auth_back),
            subtitle = stringResource(S.string.students_count, total)
        ) {
            summary?.years?.takeIf { it.size > 1 }?.let { ys ->
                ChoiceButton("", ys.map { it.id to it.name }, year, stringResource(S.string.students_all_years)) { y ->
                    year = y
                }
            }
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            AtSearchField(query, { query = it.take(60) }, stringResource(S.string.students_search))
            StudentViewChips(
                views,
                picks,
                onPick = { v ->
                    // tapping the view that is showing goes back to the plain list
                    val next = if (picks.shows(v)) StudentPicks() else picks.with(v)
                    chip = next.chip
                    course = next.courseId
                    sort = next.sort
                },
                onSave = { edit ->
                    scope.launch {
                        repo.savedFilterSave(edit.id, edit.name.trim(), edit.filters, edit.shared, edit.roles, edit.sort, null, "students")
                            .onSuccess { viewsTick++ }
                            .onFailure { error = it.message }
                    }
                },
                onDelete = { v ->
                    scope.launch { repo.savedFilterDelete(v.id).onSuccess { viewsTick++ }.onFailure { error = it.message } }
                }
            )
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(
                    "all" to stringResource(S.string.students_chip_all),
                    "mine" to stringResource(S.string.students_chip_mine),
                    "new_month" to stringResource(S.string.students_chip_new),
                    "papers_missing" to stringResource(S.string.students_chip_papers),
                    "no_section" to stringResource(S.string.students_chip_no_section),
                    "fee_due" to stringResource(S.string.students_chip_fee_due),
                    "steps_ready" to stringResource(S.string.students_chip_steps_ready),
                    "not_confirmed" to stringResource(S.string.students_chip_not_confirmed),
                    "confirmed" to stringResource(S.string.students_chip_confirmed)
                ).forEach { (k, label) -> FilterPill(label, selected = chip == k, onClick = { chip = k }) }
            }
            summary?.let { s ->
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    StatTile(s.students.toString(), stringResource(S.string.students_tile_all), Modifier.weight(1f), onClick = {
                        chip =
                            "all"
                    })
                    StatTile(
                        s.newMonth.toString(),
                        stringResource(S.string.students_tile_new),
                        Modifier.weight(1f),
                        valueColor = c.ok.fg,
                        onClick = { chip = "new_month" }
                    )
                    StatTile(
                        s.noSection.toString(),
                        stringResource(S.string.students_tile_no_section),
                        Modifier.weight(1f),
                        valueColor = if (s.noSection > 0) c.warn.fg else c.text,
                        onClick = { chip = "no_section" }
                    )
                }
                if (s.seats.isNotEmpty()) {
                    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        s.seats.forEach { seat ->
                            val full = seat.taken >= seat.capacity
                            Pill(
                                "${seat.course} · ${seat.batch} ${seat.taken}/${seat.capacity}",
                                if (full) {
                                    c.danger
                                } else if (seat.capacity - seat.taken <= 5) {
                                    c.warn
                                } else {
                                    c.neutral
                                }
                            )
                        }
                    }
                }
            }
            if (courses.size > 1) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        stringResource(S.string.cd_f_course),
                        style = At.type.bodySmall,
                        color = c.textMuted,
                        modifier = Modifier.weight(1f)
                    )
                    ChoiceButton("", courses.map { it.id to it.displayName() }, course, stringResource(S.string.board_all_courses)) {
                        course = it
                    }
                }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(S.string.students_sort), style = At.type.bodySmall, color = c.textMuted, modifier = Modifier.weight(1f))
                ChoiceButton(
                    "",
                    listOf(
                        "newest" to stringResource(S.string.students_sort_newest),
                        "oldest" to stringResource(S.string.students_sort_oldest),
                        "name" to stringResource(S.string.students_sort_name),
                        "student_ref" to stringResource(S.string.students_sort_id),
                        "next_call" to stringResource(S.string.students_sort_next_call),
                        "papers" to stringResource(S.string.students_sort_papers),
                        "fee_due" to stringResource(S.string.students_sort_fee_due)
                    ),
                    sort,
                    null
                ) { sort = it ?: "newest" }
            }
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            val list = rows
            when {
                list == null && error == null -> Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator()
                }
                list.isNullOrEmpty() -> EmptyState(
                    stringResource(
                        if (query.isBlank() && chip == "all" &&
                            course == null
                        ) {
                            S.string.students_none
                        } else {
                            S.string.students_none_match
                        }
                    ),
                    body = if (query.isBlank() && chip == "all" && course == null) stringResource(S.string.students_none_body) else null,
                    icon = AtIcons.GraduationCap
                )
                else -> {
                    if (chip == "steps_ready") {
                        list.filter { it.wfNextReady }.mapNotNull { it.wfNext }.distinct().forEach { key ->
                            val step = steps.firstOrNull { it.key == key } ?: WfPresetStep(key, key)
                            val ids = list.filter { it.wfNext == key && it.wfNextReady }.map { it.id }
                            val label = listOfNotNull(step.icon, localName(step.label, step.labelBn)).joinToString(" ")
                            AtButton(
                                stringResource(S.string.students_bulk_mark, label, ids.size),
                                {
                                    loadingMore = true
                                    scope.launch {
                                        repo.workflowBulk(ids, key, dry = true).onSuccess { r -> bulk = step to r }
                                            .onFailure { error = it.message }
                                        loadingMore = false
                                    }
                                },
                                Modifier.fillMaxWidth(),
                                kind = ButtonKind.Tonal,
                                icon = AtIcons.ListChecks,
                                enabled = !loadingMore
                            )
                        }
                    }
                    RowGroup(
                        rows = list.map<StudentRow, @Composable () -> Unit> { s ->
                            { StudentLine(s, design, zone, onCall = { onCall(s.id, s.phone) }) { onOpen(s.id) } }
                        }
                    )
                    if (list.size < total) {
                        AtButton(
                            stringResource(S.string.students_more, total - list.size),
                            {
                                loadingMore = true
                                scope.launch {
                                    repo.students(query.trim().ifEmpty { null }, picks, year, list.size).onSuccess { more ->
                                        rows = list + more.rows.filter { r -> list.none { it.id == r.id } }
                                        total = more.total.coerceAtLeast(total)
                                    }.onFailure { error = it.message }
                                    loadingMore = false
                                }
                            },
                            Modifier.fillMaxWidth(),
                            kind = ButtonKind.Outline,
                            enabled = !loadingMore
                        )
                    }
                }
            }
        }
    }

    bulk?.let { (step, r) ->
        AlertDialog(
            onDismissRequest = { bulk = null },
            title = { Text(localName(step.label, step.labelBn)) },
            text = {
                Text(
                    stringResource(S.string.students_bulk_ready, r.ready) +
                        if (r.blocked.isNotEmpty() || r.already > 0) {
                            "\n" + stringResource(S.string.students_bulk_rest, r.blocked.values.sum() + r.already + r.skipped)
                        } else {
                            ""
                        }
                )
            },
            confirmButton = {
                TextButton(enabled = r.ready > 0 && !loadingMore, onClick = {
                    loadingMore = true
                    scope.launch {
                        val ids = rows.orEmpty().filter { it.wfNext == step.key && it.wfNextReady }.map { it.id }
                        repo.workflowBulk(ids, step.key, dry = false).onSuccess {
                            bulk = null
                            reload++
                        }.onFailure { error = it.message }
                        loadingMore = false
                    }
                }) { Text(stringResource(S.string.students_bulk_apply, r.ready)) }
            },
            dismissButton = { TextButton(onClick = { bulk = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
}
