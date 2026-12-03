package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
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
import com.sparcleads.atracker.core.ui.BackButton
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.Card
import com.sparcleads.atracker.core.ui.DotLine
import com.sparcleads.atracker.core.ui.LinkText
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.TextButton
import java.time.Instant
import java.time.ZoneId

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
        FinishVisitDialog(result, state.busy, onSave = { note -> vm.finishVisit(result, note) { finish = null } }, onDismiss = {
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

/** Plan sheet: a date & time and an optional note. */
@Composable
private fun PlanVisitDialog(zone: ZoneId, current: String?, busy: Boolean, onSave: (Instant, String?) -> Unit, onDismiss: () -> Unit) {
    var at by remember { mutableStateOf(LeadTime.parse(current)) }
    var note by remember { mutableStateOf("") }
    var picking by remember { mutableStateOf(false) }
    if (picking) {
        DateTimePickerDialog(zone, 11, onPicked = {
            at = it
            picking = false
        }, onDismiss = { picking = false })
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(S.string.visit_plan)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedButton(onClick = { picking = true }) {
                    Text(stringResource(if (at == null) S.string.visit_pick_date else S.string.visit_change_date))
                }
                at?.let { Text(stringResource(S.string.visit_plan_hint, LeadTime.dayTime(it.toString(), zone).orEmpty())) }
                OutlinedTextField(
                    value = note,
                    onValueChange = { note = it.take(500) },
                    label = { Text(stringResource(S.string.ho_note)) },
                    placeholder = { Text(stringResource(S.string.visit_note_plan_hint)) }
                )
            }
        },
        confirmButton = {
            TextButton(enabled = at != null && !busy, onClick = { at?.let { onSave(it, note.ifBlank { null }) } }) {
                Text(stringResource(S.string.common_save))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) } }
    )
}

/** Visited / didn't come sheet: a note, Save. */
@Composable
private fun FinishVisitDialog(result: String, busy: Boolean, onSave: (String?) -> Unit, onDismiss: () -> Unit) {
    var note by remember { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(if (result == "visited") S.string.visit_visited else S.string.visit_missed)) },
        text = {
            OutlinedTextField(
                value = note,
                onValueChange = { note = it.take(500) },
                label = { Text(stringResource(S.string.ho_note)) },
                placeholder = {
                    Text(stringResource(if (result == "visited") S.string.visit_note_visited_hint else S.string.visit_note_missed_hint))
                }
            )
        },
        confirmButton = {
            TextButton(enabled = !busy, onClick = { onSave(note.ifBlank { null }) }) { Text(stringResource(S.string.common_save)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) } }
    )
}

/** Home "Campus visits" (§2.43.5): planned up to the end of today, late ones counted; tap opens the lead. */
@Composable
fun TodayVisitsScreen(repo: LeadRepository, zone: ZoneId, onOpen: (String) -> Unit, onBack: () -> Unit) {
    var rows by remember { mutableStateOf<List<TodayVisit>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = onBack)
    LaunchedEffect(Unit) { repo.todayVisits().onSuccess { rows = it }.onFailure { e -> error = e.message } }
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                BackButton(onBack)
                Text(stringResource(S.string.visits_today), style = MaterialTheme.typography.titleLarge)
            }
            val list = rows
            when {
                error != null -> Text(error!!, color = MaterialTheme.colorScheme.error, modifier = Modifier.padding(16.dp))
                list == null -> CircularProgressIndicator(Modifier.padding(24.dp))
                list.isEmpty() -> Text(stringResource(S.string.visits_today_empty), Modifier.padding(24.dp))
                else -> LazyColumn(Modifier.padding(horizontal = 12.dp)) {
                    val late = list.count { it.late }
                    if (late > 0) {
                        item {
                            Text(
                                stringResource(S.string.visits_today_late, late),
                                color = MaterialTheme.colorScheme.error,
                                modifier = Modifier.padding(4.dp)
                            )
                        }
                    }
                    items(list, key = { it.leadId }) { v ->
                        Column(Modifier.fillMaxWidth().clickable { onOpen(v.leadId) }.padding(vertical = 10.dp, horizontal = 4.dp)) {
                            Text(v.name)
                            Text(
                                listOfNotNull(LeadTime.dayTime(v.at, zone), v.phone, v.note).joinToString(" · "),
                                style = MaterialTheme.typography.bodySmall,
                                color = if (v.late) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant
                            )
                        }
                    }
                }
            }
        }
    }
}
