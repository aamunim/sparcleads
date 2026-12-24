package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.TodayVisit
import com.sparcleads.atracker.core.model.Visit
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Avatar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.Card
import com.sparcleads.atracker.core.ui.DotLine
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.LinkText
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.TextButton
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/** The campus visit card under the pipeline (§2.43.4). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun VisitCard(vm: LeadPageViewModel, state: LeadPageState, lookups: Lookups, zone: ZoneId) {
    val lead = state.detail?.lead ?: return
    val open = lookups.stage(lead.stageId)?.kind == "open" && lead.deletedAt == null
    val v = state.visits
    if (v.visits.isEmpty() && (!v.enabled || !open)) return
    var planOpen by remember { mutableStateOf(false) }
    var finish by remember { mutableStateOf<String?>(null) }
    var confirmCancel by remember { mutableStateOf(false) }
    var showAll by remember { mutableStateOf(false) }
    val planned = v.planned

    if (planOpen) {
        PlanVisitDialog(zone, planned?.plannedAt, state.busy, onSave = { at, note ->
            vm.planVisit(at.toString(), LeadTime.dayTime(at.toString(), zone).orEmpty(), note) { planOpen = false }
        }, onDismiss = { planOpen = false })
    }
    finish?.let { result ->
        FinishVisitDialog(state.detail?.lead?.id, result, state.busy, onSave = { note ->
            vm.finishVisit(result, note) { finish = null }
        }, onDismiss = {
            finish =
                null
        })
    }
    if (confirmCancel) {
        AlertDialog(
            onDismissRequest = { confirmCancel = false },
            title = { Text(stringResource(S.string.visit_cancel_title)) },
            text = { Text(stringResource(S.string.visit_cancel_body)) },
            confirmButton = {
                TextButton(onClick = {
                    confirmCancel = false
                    vm.cancelVisit()
                }) { Text(stringResource(S.string.visit_cancel)) }
            },
            dismissButton = { TextButton(onClick = { confirmCancel = false }) { Text(stringResource(S.string.visit_keep)) } }
        )
    }

    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Box(Modifier.size(32.dp).clip(AtShape.control).background(At.colors.teal.bg), contentAlignment = Alignment.Center) {
                    Icon(AtIcons.MapPin, null, Modifier.size(18.dp), tint = At.colors.teal.fg)
                }
                Text(stringResource(S.string.visit_title), style = At.type.heading, color = At.colors.text, modifier = Modifier.weight(1f))
            }
            if (planned != null) {
                val at = LeadTime.parse(planned.plannedAt)
                val overdue = at != null && at.isBefore(Instant.now())
                Banner(
                    text = planned.note?.let { "“$it”" } ?: "",
                    tone = if (overdue) At.colors.danger else At.colors.teal,
                    icon = AtIcons.Clock,
                    title = stringResource(S.string.visit_status_planned) + " · " +
                        if (at == null) {
                            stringResource(S.string.visit_no_date)
                        } else {
                            LeadTime.dayTime(planned.plannedAt, zone).orEmpty() +
                                if (overdue) " · " + stringResource(S.string.visit_overdue) else ""
                        }
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    AtButton(
                        stringResource(S.string.visit_visited),
                        { finish = "visited" },
                        Modifier.weight(1f),
                        kind = ButtonKind.Ok,
                        enabled = !state.busy
                    )
                    AtButton(
                        stringResource(S.string.visit_missed),
                        { finish = "missed" },
                        Modifier.weight(1f),
                        kind = ButtonKind.Outline,
                        enabled = !state.busy
                    )
                }
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    if (open) {
                        TextButton(onClick = { planOpen = true }) {
                            Text(stringResource(if (at == null) S.string.visit_set_date else S.string.visit_change_date))
                        }
                    }
                    TextButton(onClick = {
                        confirmCancel = true
                    }) { Text(stringResource(S.string.visit_cancel), color = At.colors.danger.fg) }
                }
            } else {
                Text(stringResource(S.string.visit_status_none), style = At.type.bodySmall, color = At.colors.textMuted)
                if (open && v.enabled) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        AtButton(
                            stringResource(S.string.visit_plan),
                            { planOpen = true },
                            Modifier.weight(1f),
                            kind = ButtonKind.Tonal,
                            icon = AtIcons.Plus,
                            enabled = !state.busy
                        )
                        AtButton(
                            stringResource(S.string.visit_came_today),
                            { finish = "visited" },
                            Modifier.weight(1f),
                            kind = ButtonKind.Outline,
                            enabled = !state.busy
                        )
                    }
                }
            }
            val earlier = v.earlier
            (if (showAll) earlier else earlier.take(2)).forEach { e -> EarlierVisit(e, zone) }
            if (!showAll && earlier.size > 2) {
                LinkText(stringResource(S.string.visit_show_more, earlier.size - 2), onClick = { showAll = true })
            }
        }
    }
}

@Composable
private fun EarlierVisit(e: Visit, zone: ZoneId) {
    val status = when (e.status) {
        "visited" -> S.string.visit_status_visited
        "missed" -> S.string.visit_status_missed
        else -> S.string.visit_status_cancelled
    }
    val time = LeadTime.dayTime(e.visitedAt ?: e.plannedAt, zone) ?: stringResource(S.string.visit_no_date)
    val dot = when (e.status) {
        "visited" -> At.colors.ok.strong
        "missed" -> At.colors.danger.strong
        else -> At.colors.textFaint
    }
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        DotLine(listOfNotNull(stringResource(status), time, e.by).joinToString(" · "), dot)
        e.note?.let { Text(it, style = At.type.bodySmall, color = At.colors.textMuted, modifier = Modifier.padding(start = 14.dp)) }
    }
}

/** Plan sheet: a day, a time and an optional note; "Pick a date" opens the full picker. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun PlanVisitDialog(zone: ZoneId, current: String?, busy: Boolean, onSave: (Instant, String?) -> Unit, onDismiss: () -> Unit) {
    val start = LeadTime.parse(current)?.atZone(zone)
    val today = LocalDate.now(zone)
    var day by remember { mutableStateOf(start?.toLocalDate()) }
    var time by remember { mutableStateOf(start?.toLocalTime()?.withSecond(0)?.withNano(0)) }
    var note by remember { mutableStateOf("") }
    var picking by remember { mutableStateOf(false) }
    if (picking) {
        DateTimePickerDialog(zone, 11, onPicked = {
            val z = it.atZone(zone)
            day = z.toLocalDate()
            time = z.toLocalTime().withSecond(0).withNano(0)
            picking = false
        }, onDismiss = { picking = false })
    }
    val at = day?.let { d -> time?.let { t -> d.atTime(t).atZone(zone).toInstant() } }
    val locale = LocalConfiguration.current.locales[0]
    val dayFmt = remember(locale) { DateTimeFormatter.ofPattern("EEE d MMM", locale) }
    val timeFmt = remember(locale) { DateTimeFormatter.ofPattern("h:mm a", locale) }
    val days = listOf(today, today.plusDays(1), today.plusDays(2))
    val times = listOf(LocalTime.of(10, 0), LocalTime.of(11, 0), LocalTime.of(14, 0), LocalTime.of(16, 0))
    AtSheet(
        title = stringResource(S.string.visit_plan),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = at != null && !busy, onClick = { at?.let { onSave(it, note.ifBlank { null }) } }) {
                Text(stringResource(S.string.common_save))
            }
        }
    ) {
        CapText(stringResource(S.string.visit_when))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            days.forEachIndexed { i, d ->
                FilterPill(
                    if (i == 0) stringResource(S.string.exp_today) else d.format(dayFmt),
                    selected = day == d,
                    onClick = { day = d }
                )
            }
            val other = day?.takeIf { it !in days }
            FilterPill(other?.format(dayFmt) ?: stringResource(S.string.move_pick_date), selected = other != null, onClick = {
                picking =
                    true
            })
        }
        CapText(stringResource(S.string.visit_time))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            times.forEach { t -> FilterPill(t.format(timeFmt), selected = time == t, onClick = { time = t }) }
            time?.takeIf { it !in times }?.let { t -> FilterPill(t.format(timeFmt), selected = true, onClick = { picking = true }) }
        }
        OutlinedTextField(
            value = note,
            onValueChange = { note = it.take(500) },
            label = { Text(stringResource(S.string.ho_note)) },
            placeholder = { Text(stringResource(S.string.visit_note_plan_hint)) },
            modifier = Modifier.fillMaxWidth()
        )
    }
}

/** Visited / didn't come sheet: a note, Save. */
@Composable
private fun FinishVisitDialog(leadId: String?, result: String, busy: Boolean, onSave: (String?) -> Unit, onDismiss: () -> Unit) {
    var note by remember { mutableStateOf("") }
    AtSheet(
        title = stringResource(if (result == "visited") S.string.visit_visited else S.string.visit_missed),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy, onClick = { onSave(note.ifBlank { null }) }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        OutlinedTextField(
            value = note,
            onValueChange = { note = it.take(500) },
            label = { Text(stringResource(S.string.ho_note)) },
            placeholder = {
                Text(stringResource(if (result == "visited") S.string.visit_note_visited_hint else S.string.visit_note_missed_hint))
            },
            modifier = Modifier.fillMaxWidth()
        )
        VoiceNoteButton(leadId, "visit")
    }
}

/** Home "Campus visits" (§2.43.5): planned up to the end of today, late ones counted; tap opens the lead. */
@Composable
fun TodayVisitsScreen(repo: LeadRepository, zone: ZoneId, onOpen: (String) -> Unit, onBack: () -> Unit) {
    var rows by remember { mutableStateOf<List<TodayVisit>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = onBack)
    LaunchedEffect(Unit) { repo.todayVisits().onSuccess { rows = it }.onFailure { e -> error = e.message } }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.visits_today), onBack = onBack)
        val list = rows
        LazyColumn(
            Modifier.fillMaxSize(),
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            when {
                error != null -> item { Banner(error!!, c.danger, icon = AtIcons.TriangleAlert) }
                list == null -> item {
                    Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                }
                list.isEmpty() -> item { EmptyState(stringResource(S.string.visits_today_empty), icon = AtIcons.MapPin) }
                else -> {
                    val late = list.count { it.late }
                    if (late > 0) item { Banner(stringResource(S.string.visits_today_late, late), c.danger, icon = AtIcons.Clock) }
                    item {
                        RowGroup(
                            rows = list.map<TodayVisit, @Composable () -> Unit> { v ->
                                {
                                    ListLine(
                                        title = v.name,
                                        sub = listOfNotNull(v.phone, v.note).joinToString(" · ").ifEmpty { null },
                                        leading = { Avatar(v.name, size = 40.dp, letters = 2) },
                                        onClick = { onOpen(v.leadId) }
                                    ) {
                                        LeadTime.dayTime(v.at, zone)?.let { Pill(it, if (v.late) c.danger else c.teal) }
                                    }
                                }
                            }
                        )
                    }
                }
            }
        }
    }
}
