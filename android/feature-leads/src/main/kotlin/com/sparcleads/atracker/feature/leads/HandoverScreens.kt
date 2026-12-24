package com.sparcleads.atracker.feature.leads

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.Handover
import com.sparcleads.atracker.core.model.HandoverPerson
import com.sparcleads.atracker.core.model.HandoverResult
import com.sparcleads.atracker.core.model.NoticeRoute
import com.sparcleads.atracker.core.model.TaskDraft
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.Card
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.StaffAvatar
import com.sparcleads.atracker.core.ui.TextButton
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.launch

private const val MAX_TASKS = 10

/** Give to (§2.16.2–16.3): the person, quick and own tasks with due times, urgent, a note. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun GiveToScreen(repo: LeadRepository, leadIds: List<String>, leadName: String, zone: ZoneId, onDone: () -> Unit, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var people by remember { mutableStateOf<List<HandoverPerson>?>(null) }
    var templates by remember { mutableStateOf<List<String>>(emptyList()) }
    var to by remember { mutableStateOf<String?>(null) }
    val tasks = remember { mutableStateListOf<TaskDraft>() }
    var custom by remember { mutableStateOf("") }
    var urgent by remember { mutableStateOf(false) }
    var note by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var result by remember { mutableStateOf<HandoverResult?>(null) }
    var picking by remember { mutableStateOf<Int?>(null) }
    BackHandler(onBack = onBack)

    LaunchedEffect(Unit) {
        repo.handoverPeople().onSuccess { people = it }.onFailure { e -> error = e.message }
        repo.handoverTemplates().onSuccess { templates = it }
    }

    fun addTask(title: String) {
        val t = title.trim()
        if (t.isEmpty() || tasks.any { it.title == t } || tasks.size >= MAX_TASKS) return
        tasks.add(TaskDraft(t))
    }

    picking?.let { index ->
        DateTimePickerDialog(zone, 11, onPicked = { at ->
            if (index < tasks.size) tasks[index] = tasks[index].copy(dueAt = at.toString())
            picking = null
        }, onDismiss = { picking = null })
    }

    result?.let { r ->
        AlertDialog(
            onDismissRequest = onDone,
            text = {
                Column {
                    Text(stringResource(S.string.ho_given, r.done))
                    if (r.skipped.isNotEmpty()) {
                        val reasons = r.skipped.map { skipReason(it.reason) }.distinct().map { stringResource(it) }
                        Text(stringResource(S.string.ho_skipped, r.skipped.size, reasons.joinToString(", ")))
                    }
                }
            },
            confirmButton = { TextButton(onClick = onDone) { Text("OK") } }
        )
    }

    Surface(Modifier.fillMaxSize(), color = At.colors.background) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            AtTopBar(stringResource(S.string.ho_give_title, leadName), onBack = onBack)
            Column(
                Modifier.weight(1f).verticalScroll(rememberScrollState()).widthIn(max = 640.dp)
                    .padding(start = AtSpace.screen, end = AtSpace.screen, bottom = 16.dp),
                verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
            ) {
                CapText(stringResource(S.string.ho_pick_person), Modifier.padding(start = 4.dp))
                val list = people
                if (list == null) {
                    if (error == null) CircularProgressIndicator()
                } else {
                    RowGroup(
                        rows = list.map<HandoverPerson, @Composable () -> Unit> { p ->
                            {
                                val on = to == p.userId
                                Row(
                                    Modifier.fillMaxWidth().background(if (on) At.colors.info.bg else At.colors.surface)
                                        .clickable { to = p.userId }.padding(horizontal = 14.dp, vertical = 12.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(12.dp)
                                ) {
                                    StaffAvatar(p.userId, p.name)
                                    Column(Modifier.weight(1f)) {
                                        Text(
                                            p.name + if (p.isMe) " " + stringResource(S.string.ho_you) else "",
                                            style = At.type.name,
                                            color = At.colors.text
                                        )
                                        Text(
                                            stringResource(S.string.ho_open_leads, p.openLeads),
                                            style = At.type.bodySmall,
                                            color = At.colors.textMuted
                                        )
                                    }
                                    RadioButton(selected = on, onClick = { to = p.userId })
                                }
                            }
                        }
                    )
                }

                CapText(stringResource(S.string.ho_what_to_do), Modifier.padding(start = 4.dp, top = 4.dp))
                if (templates.isNotEmpty()) {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        templates.forEach { t ->
                            val on = tasks.any { it.title == t }
                            FilterChip(
                                selected = on,
                                onClick = { if (on) tasks.removeAll { it.title == t } else addTask(t) },
                                leadingIcon = { Icon(if (on) AtIcons.Check else AtIcons.Plus, null, Modifier.size(16.dp)) },
                                label = { Text(t) }
                            )
                        }
                    }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    OutlinedTextField(
                        value = custom,
                        onValueChange = { custom = it.take(200) },
                        label = { Text(stringResource(S.string.ho_custom_task)) },
                        singleLine = true,
                        modifier = Modifier.weight(1f)
                    )
                    TextButton(enabled = custom.isNotBlank() && tasks.size < MAX_TASKS, onClick = {
                        addTask(custom)
                        custom = ""
                    }) { Text(stringResource(S.string.ho_add)) }
                }
                if (tasks.size >= MAX_TASKS) Text(stringResource(S.string.ho_max_tasks), style = MaterialTheme.typography.bodySmall)
                tasks.forEachIndexed { i, t ->
                    Card(Modifier.fillMaxWidth()) {
                        Column(Modifier.padding(start = 14.dp, end = 4.dp, top = 4.dp, bottom = 12.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(t.title, style = At.type.name, color = At.colors.text, modifier = Modifier.weight(1f))
                                IconAction(
                                    AtIcons.ChevronUp,
                                    stringResource(S.string.ho_move_up),
                                    { tasks.add(i - 1, tasks.removeAt(i)) },
                                    i > 0
                                )
                                IconAction(
                                    AtIcons.ChevronDown,
                                    stringResource(S.string.ho_move_down),
                                    { tasks.add(i + 1, tasks.removeAt(i)) },
                                    i < tasks.size - 1
                                )
                                IconAction(AtIcons.X, stringResource(S.string.ho_remove_task), { tasks.removeAt(i) })
                            }
                            t.dueAt?.let {
                                Text(
                                    stringResource(S.string.ho_due, LeadTime.dayTime(it, zone) ?: it),
                                    style = MaterialTheme.typography.bodySmall
                                )
                            }
                            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                val now = Instant.now()
                                val today = LeadTime.handoverToday(now, zone).toString()
                                val tomorrow = LeadTime.handoverTomorrow(now, zone).toString()
                                FilterChip(selected = t.dueAt == null, onClick = { tasks[i] = t.copy(dueAt = null) }, label = {
                                    Text(stringResource(S.string.ho_due_none))
                                })
                                FilterChip(selected = t.dueAt == today, onClick = { tasks[i] = t.copy(dueAt = today) }, label = {
                                    Text(stringResource(S.string.ho_due_today))
                                })
                                FilterChip(selected = t.dueAt == tomorrow, onClick = { tasks[i] = t.copy(dueAt = tomorrow) }, label = {
                                    Text(stringResource(S.string.ho_due_tomorrow))
                                })
                                FilterChip(selected = false, onClick = {
                                    picking = i
                                }, label = { Text(stringResource(S.string.ho_due_pick)) })
                            }
                        }
                    }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(stringResource(S.string.ho_urgent))
                        Text(stringResource(S.string.ho_urgent_hint), style = MaterialTheme.typography.bodySmall)
                    }
                    Switch(checked = urgent, onCheckedChange = { urgent = it })
                }
                OutlinedTextField(
                    value = note,
                    onValueChange = { note = it.take(500) },
                    label = { Text(stringResource(S.string.ho_note)) },
                    modifier = Modifier.fillMaxWidth()
                )
                // a recording belongs to one lead, so not when many are given at once
                if (leadIds.size == 1) VoiceNoteButton(leadIds.first(), "handover")
                error?.let { Banner(it, At.colors.danger, icon = AtIcons.TriangleAlert) }
            }
            BottomActionBar {
                AtButton(stringResource(S.string.ho_give_button), {
                    val target = to ?: return@AtButton
                    busy = true
                    error = null
                    scope.launch {
                        repo.handOver(leadIds, target, note.ifBlank { null }, NoticeRoute.tidyTasks(tasks.toList()), urgent)
                            .onSuccess { r -> if (r.skipped.isEmpty()) onDone() else result = r }
                            .onFailure { e -> error = e.message }
                        busy = false
                    }
                }, Modifier.weight(1f), enabled = to != null && !busy)
            }
        }
    }
}

private fun skipReason(reason: String) = when (reason) {
    "already_theirs" -> S.string.ho_skip_already
    "courses" -> S.string.ho_skip_courses
    "branch" -> S.string.ho_skip_branch
    else -> S.string.ho_skip_not_found
}

/** What the giver recorded for this lead when giving it. */
@Composable
private fun HandoverVoice(leadId: String, zone: ZoneId) {
    val desk = LocalVoice.current ?: return
    rememberVoiceRows(desk, leadId, null).filter { it.context == "handover" }.take(3).forEach {
        VoiceEntry(desk, leadId, it, zone, title = false)
    }
    VoiceNotices(desk, leadId)
}

/** The big hand-over screen (§2.16.4). */
@Composable
fun HandoverScreen(
    repo: LeadRepository,
    id: String,
    zone: ZoneId,
    onOpenLead: (leadId: String, dial: Boolean) -> Unit,
    onBack: () -> Unit
) {
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    var h by remember { mutableStateOf<Handover?>(null) }
    var notFound by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var confirmCancel by remember { mutableStateOf(false) }
    BackHandler(onBack = onBack)

    fun load() {
        scope.launch {
            repo.handover(id)
                .onSuccess { d ->
                    h = d
                    if (d.isReceiver && d.seenAt == null) repo.handoverSeen(id)
                }
                .onFailure { notFound = true }
        }
    }
    LaunchedEffect(id) { load() }

    // optimistic: tick at once, then reload with the server's answer
    fun tick(d: Handover, taskId: String, on: Boolean) {
        val stamp = if (on) Instant.now().toString() else null
        h = d.copy(tasks = d.tasks.map { if (it.id == taskId) it.copy(doneAt = stamp) else it })
        scope.launch {
            repo.handoverToggle(taskId, on).onFailure { e -> error = e.message }
            load()
        }
    }

    if (confirmCancel) {
        AlertDialog(
            onDismissRequest = { confirmCancel = false },
            title = { Text(stringResource(S.string.ho_cancel_title)) },
            text = { Text(stringResource(S.string.ho_cancel_body, h?.toName.orEmpty())) },
            confirmButton = {
                TextButton(onClick = {
                    confirmCancel = false
                    scope.launch { repo.handoverCancel(id).onSuccess { load() }.onFailure { e -> error = e.message } }
                }) { Text(stringResource(S.string.ho_cancel)) }
            },
            dismissButton = { TextButton(onClick = { confirmCancel = false }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }

    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            AtTopBar(h?.leadName.orEmpty(), onBack = onBack)
            val d = h
            when {
                notFound -> Text(stringResource(S.string.ho_not_found), Modifier.padding(24.dp))
                d == null -> CircularProgressIndicator(Modifier.padding(24.dp))
                else -> Column(
                    Modifier.verticalScroll(rememberScrollState()).widthIn(max = 640.dp).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    if (d.urgent && d.status == "open") {
                        Text(
                            stringResource(S.string.ho_urgent_banner),
                            color = At.colors.danger.fg,
                            style = MaterialTheme.typography.titleMedium
                        )
                    }
                    when {
                        d.status == "done" -> Text(stringResource(S.string.ho_status_done, LeadTime.dayTime(d.doneAt, zone).orEmpty()))
                        d.status == "cancelled" && (d.cancelReason == "reassigned" || d.cancelReason == "handed_on") ->
                            Text(stringResource(S.string.ho_status_reassigned))
                        d.status == "cancelled" -> Text(
                            stringResource(S.string.ho_status_cancelled, LeadTime.dayTime(d.cancelledAt, zone).orEmpty())
                        )
                    }
                    Text(
                        when {
                            d.isReceiver -> stringResource(S.string.ho_gave_you, d.fromName.orEmpty())
                            d.isGiver -> stringResource(S.string.ho_you_gave, d.toName.orEmpty())
                            else -> stringResource(S.string.ho_x_to_y, d.fromName.orEmpty(), d.toName.orEmpty())
                        } + " · " + LeadTime.dayTime(d.createdAt, zone).orEmpty(),
                        style = MaterialTheme.typography.titleSmall
                    )
                    Text(
                        listOfNotNull(
                            when {
                                d.acknowledgedAt != null -> stringResource(
                                    S.string.ho_got_it_at,
                                    LeadTime.dayTime(d.acknowledgedAt, zone).orEmpty()
                                )
                                d.seenAt != null -> stringResource(S.string.ho_seen_at, LeadTime.dayTime(d.seenAt, zone).orEmpty())
                                else -> stringResource(S.string.ho_not_seen)
                            },
                            if (d.tasks.isNotEmpty()) {
                                stringResource(
                                    S.string.ho_progress,
                                    d.tasks.count {
                                        it.doneAt != null
                                    },
                                    d.tasks.size
                                )
                            } else {
                                null
                            }
                        ).joinToString(" · "),
                        style = MaterialTheme.typography.bodySmall
                    )
                    if (d.tasks.isNotEmpty()) {
                        Text(stringResource(S.string.ho_what_to_do), style = MaterialTheme.typography.titleSmall)
                        LinearProgressIndicator(
                            progress = { d.tasks.count { it.doneAt != null }.toFloat() / d.tasks.size },
                            modifier = Modifier.fillMaxWidth()
                        )
                        val now = Instant.now()
                        d.tasks.forEach { t ->
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Checkbox(
                                    checked = t.doneAt != null,
                                    enabled = d.canTick,
                                    onCheckedChange = { on -> tick(d, t.id, on) }
                                )
                                Column {
                                    Text(t.title)
                                    val due = LeadTime.parse(t.dueAt)
                                    if (due != null) {
                                        val late = t.doneAt == null && due.isBefore(now)
                                        Text(
                                            stringResource(
                                                if (late) S.string.ho_late else S.string.ho_due,
                                                LeadTime.dayTime(t.dueAt, zone).orEmpty()
                                            ),
                                            style = MaterialTheme.typography.bodySmall,
                                            color = dueColor(late)
                                        )
                                    }
                                }
                            }
                        }
                    }
                    d.note?.let { Text(it) }
                    if (d.status != "cancelled") HandoverVoice(d.leadId, zone)
                    error?.let { Text(it, color = At.colors.danger.fg) }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        if (d.leadPhone != null) Button(onClick = { onOpenLead(d.leadId, true) }) { Text(stringResource(S.string.ho_call)) }
                        d.leadWhatsapp?.let { number ->
                            OutlinedButton(onClick = {
                                try {
                                    context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://wa.me/" + waDigits(number))))
                                } catch (e: ActivityNotFoundException) {
                                    error = e.message
                                }
                            }) { Text(stringResource(S.string.ho_whatsapp)) }
                        }
                        OutlinedButton(onClick = { onOpenLead(d.leadId, false) }) { Text(stringResource(S.string.ho_open_lead)) }
                    }
                    if (d.isReceiver && d.acknowledgedAt == null && d.status != "cancelled") {
                        Button(onClick = {
                            scope.launch { repo.handoverAck(id).onSuccess { load() }.onFailure { e -> error = e.message } }
                        }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.ho_got_it)) }
                    }
                    if (d.canCancel) {
                        TextButton(onClick = { confirmCancel = true }) {
                            Text(stringResource(S.string.ho_cancel), color = At.colors.danger.fg)
                        }
                    }
                }
            }
        }
    }
}

/** wa.me wants the number with the country code and no "+": 01711… → 8801711…. */
internal fun waDigits(number: String): String {
    val digits = number.filter { it.isDigit() }
    return if (digits.startsWith("01") && digits.length == 11) "88$digits" else digits
}

/** All hand overs (§2.16.4): to me / by me, open / done / all. */
@Composable
fun HandoversScreen(repo: LeadRepository, zone: ZoneId, onOpen: (String) -> Unit, onBack: () -> Unit) {
    var role by remember { mutableStateOf("to_me") }
    var status by remember { mutableStateOf("open") }
    var rows by remember { mutableStateOf<List<Handover>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = onBack)
    LaunchedEffect(role, status) {
        rows = null
        error = null
        repo.handovers(role, status).onSuccess { rows = it }.onFailure { e -> error = e.message }
    }
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            AtTopBar(stringResource(S.string.ho_list_title), onBack = onBack)
            Row(Modifier.padding(horizontal = 12.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                FilterChip(selected = role == "to_me", onClick = {
                    role = "to_me"
                }, label = { Text(stringResource(S.string.ho_role_to_me)) })
                FilterChip(selected = role == "by_me", onClick = {
                    role = "by_me"
                }, label = { Text(stringResource(S.string.ho_role_by_me)) })
            }
            Row(Modifier.padding(horizontal = 12.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                FilterChip(selected = status == "open", onClick = {
                    status = "open"
                }, label = { Text(stringResource(S.string.ho_filter_open)) })
                FilterChip(selected = status == "done", onClick = {
                    status = "done"
                }, label = { Text(stringResource(S.string.ho_filter_done)) })
                FilterChip(selected = status == "all", onClick = {
                    status = "all"
                }, label = { Text(stringResource(S.string.ho_filter_all)) })
            }
            val list = rows
            when {
                error != null -> Text(error!!, color = At.colors.danger.fg, modifier = Modifier.padding(16.dp))
                list == null -> CircularProgressIndicator(Modifier.padding(24.dp))
                list.isEmpty() -> Text(stringResource(S.string.ho_empty), Modifier.padding(24.dp))
                else -> {
                    if (role == "to_me" && status == "open") {
                        Text(
                            stringResource(S.string.ho_summary, list.size, list.count { it.tasksLate > 0 }, list.count { it.urgent }),
                            style = MaterialTheme.typography.bodySmall,
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp)
                        )
                    }
                    LazyColumn(Modifier.padding(horizontal = 12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        items(list, key = { it.id }) { h -> HandoverRow(h, role, zone) { onOpen(h.id) } }
                    }
                }
            }
        }
    }
}

@Composable
private fun HandoverRow(h: Handover, role: String, zone: ZoneId, onClick: () -> Unit) {
    val colors = if (h.urgent && h.status == "open") {
        CardDefaults.cardColors(containerColor = At.colors.danger.bg)
    } else {
        CardDefaults.cardColors()
    }
    Card(Modifier.fillMaxWidth().clickable(onClick = onClick), colors = colors) {
        Column(Modifier.padding(12.dp)) {
            Text((if (h.urgent) "🚨 " else "") + h.leadName)
            Text(
                listOfNotNull(
                    if (role ==
                        "to_me"
                    ) {
                        stringResource(S.string.ho_row_from, h.fromName.orEmpty())
                    } else {
                        stringResource(S.string.ho_row_to, h.toName.orEmpty())
                    },
                    if (h.tasksTotal > 0) "${h.tasksDone}/${h.tasksTotal}" else null,
                    h.nextTitle?.let { stringResource(S.string.ho_card_next, it) },
                    age(h.createdAt)
                ).joinToString(" · "),
                style = MaterialTheme.typography.bodySmall
            )
            h.nextDue?.let { due ->
                val late = LeadTime.parse(due)?.isBefore(Instant.now()) == true
                Text(
                    stringResource(if (late) S.string.ho_late else S.string.ho_due, LeadTime.dayTime(due, zone).orEmpty()),
                    style = MaterialTheme.typography.bodySmall,
                    color = dueColor(late)
                )
            }
        }
    }
}

@Composable
private fun dueColor(late: Boolean) = if (late) At.colors.danger.fg else At.colors.textMuted

/** "5m", "3h" or "2d" since [at]. */
internal fun age(at: String?): String? {
    val t = LeadTime.parse(at) ?: return null
    val minutes = (Instant.now().epochSecond - t.epochSecond).coerceAtLeast(0) / 60
    return when {
        minutes < 60 -> "${minutes}m"
        minutes < 60 * 24 -> "${minutes / 60}h"
        else -> "${minutes / (60 * 24)}d"
    }
}

/**
 * The pinned card on the lead page (LeadHandoverCard, §2.16.4). The first time the receiver opens
 * the lead after a hand over they have not seen, the big screen opens by itself.
 */
@Composable
internal fun LeadHandoverCard(repo: LeadRepository, leadId: String, zone: ZoneId, onOpen: (String) -> Unit) {
    var rows by remember { mutableStateOf<List<Handover>>(emptyList()) }
    var autoOpened by remember { mutableStateOf(false) }
    LaunchedEffect(leadId) {
        repo.handovers("any", "open", leadId).onSuccess { list ->
            rows = list.filter { it.isReceiver || it.isGiver }
            val unseen = rows.firstOrNull { it.isReceiver && it.seenAt == null }
            if (unseen != null && !autoOpened) {
                autoOpened = true
                onOpen(unseen.id)
            }
        }
    }
    rows.forEach { h ->
        val colors = if (h.urgent) {
            CardDefaults.cardColors(
                containerColor = At.colors.danger.bg
            )
        } else {
            CardDefaults.cardColors()
        }
        Card(Modifier.fillMaxWidth().clickable { onOpen(h.id) }, colors = colors) {
            Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        if (h.isReceiver) {
                            stringResource(if (h.urgent) S.string.ho_card_from_urgent else S.string.ho_card_from, h.fromName.orEmpty())
                        } else {
                            stringResource(S.string.ho_card_you_gave, h.toName.orEmpty())
                        },
                        style = MaterialTheme.typography.titleSmall,
                        modifier = Modifier.weight(1f)
                    )
                    Text(stringResource(S.string.ho_card_open))
                }
                if (h.tasksTotal > 0) {
                    LinearProgressIndicator(progress = { h.tasksDone.toFloat() / h.tasksTotal }, modifier = Modifier.fillMaxWidth())
                }
                Text(
                    when {
                        h.nextTitle != null -> stringResource(S.string.ho_card_next, h.nextTitle!!) +
                            (LeadTime.dayTime(h.nextDue, zone)?.let { " · $it" } ?: "")
                        h.note != null -> h.note!!
                        h.acknowledgedAt != null -> stringResource(
                            S.string.ho_got_it_at,
                            LeadTime.dayTime(h.acknowledgedAt, zone).orEmpty()
                        )
                        else -> stringResource(S.string.ho_card_tap)
                    },
                    style = MaterialTheme.typography.bodySmall
                )
            }
        }
    }
}
