package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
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
import com.sparcleads.atracker.core.model.WaReport
import com.sparcleads.atracker.core.model.WaRow
import com.sparcleads.atracker.core.model.WaSummary
import com.sparcleads.atracker.core.ui.BackButton
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.TextButton
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.launch

private fun talk(sec: Int): String = if (sec < 60) "${sec}s" else "${sec / 60}m ${sec % 60}s"

/** WhatsApp calls (§2.41 6.3) with the WhatsApp report card (§6.7) on top. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun WhatsAppScreen(repo: LeadRepository, zone: ZoneId, onOpen: (String) -> Unit, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var days by rememberSaveable { mutableIntStateOf(7) }
    var kind by rememberSaveable { mutableStateOf("all") }
    var rows by remember { mutableStateOf<List<WaRow>?>(null) }
    var summary by remember { mutableStateOf(WaSummary()) }
    var report by remember { mutableStateOf<WaReport?>(null) }
    var more by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var deleting by remember { mutableStateOf<WaRow?>(null) }
    var undo by remember { mutableStateOf<Long?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    BackHandler(onBack = onBack)
    val today = LocalDate.now(zone)
    val from = today.minusDays((days - 1).toLong()).toString()
    val to = today.toString()
    LaunchedEffect(days, kind, reload) {
        rows = null
        error = null
        repo.whatsappLog(from, to, kind, null).onSuccess {
            rows = it.rows
            summary = it.summary
            more = it.rows.size >= 40
        }.onFailure { error = it.message }
        repo.whatsappReport(from, to).onSuccess { report = it }
    }
    fun loadMore() {
        val last = rows?.lastOrNull() ?: return
        scope.launch {
            repo.whatsappLog(from, to, kind, last.at).onSuccess {
                rows = rows.orEmpty() + it.rows
                more = it.rows.size >= 40
            }.onFailure { error = it.message }
        }
    }

    deleting?.let { r ->
        AlertDialog(
            onDismissRequest = { deleting = null },
            text = { Text(stringResource(S.string.wa_delete_confirm)) },
            confirmButton = {
                TextButton(onClick = {
                    deleting = null
                    scope.launch {
                        repo.deleteCall(r.id, noteOnly = false).onSuccess {
                            undo = it
                            reload++
                        }.onFailure { error = it.message }
                    }
                }) { Text(stringResource(S.string.wa_delete)) }
            },
            dismissButton = { TextButton(onClick = { deleting = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }

    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                BackButton(onBack)
                Text(stringResource(S.string.wa_calls_title), style = MaterialTheme.typography.titleLarge)
            }
            FlowRow(Modifier.padding(horizontal = 12.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(1 to S.string.wa_today, 7 to S.string.wa_7_days, 30 to S.string.wa_30_days).forEach { (d, label) ->
                    FilterChip(selected = days == d, onClick = { days = d }, label = { Text(stringResource(label)) })
                }
                listOf("all" to S.string.wa_kind_all, "calls" to S.string.wa_kind_calls, "messages" to S.string.wa_kind_messages)
                    .forEach { (k, label) ->
                        FilterChip(selected = kind == k, onClick = { kind = k }, label = { Text(stringResource(label)) })
                    }
            }
            undo?.let { activityId ->
                Row(Modifier.padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(S.string.wa_deleted), modifier = Modifier.weight(1f))
                    TextButton(onClick = {
                        undo = null
                        scope.launch { repo.restore(activityId).onSuccess { reload++ }.onFailure { error = it.message } }
                    }) { Text(stringResource(S.string.calls_undo)) }
                }
            }
            error?.let { Text(it, color = MaterialTheme.colorScheme.error, modifier = Modifier.padding(16.dp)) }
            val list = rows
            if (list == null) {
                if (error == null) CircularProgressIndicator(Modifier.padding(24.dp))
                return@Column
            }
            LazyColumn(Modifier.fillMaxSize()) {
                report?.let { r -> item { ReportCard(r) } }
                item {
                    Text(
                        stringResource(S.string.wa_summary, summary.calls, summary.connected, summary.messages) +
                            if (more) " · " + stringResource(S.string.wa_scroll_more) else "",
                        style = MaterialTheme.typography.bodySmall,
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp)
                    )
                }
                if (list.isEmpty()) item { Text(stringResource(S.string.wa_empty), Modifier.padding(16.dp)) }
                items(list, key = { it.id }) { r -> WaRowView(r, zone, onOpen = { onOpen(r.leadId) }, onDelete = { deleting = r }) }
                if (more) {
                    item {
                        TextButton(onClick = ::loadMore, modifier = Modifier.padding(8.dp)) { Text(stringResource(S.string.wa_more)) }
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ReportCard(r: WaReport) {
    val t = r.totals
    Surface(color = MaterialTheme.colorScheme.surfaceVariant, shape = MaterialTheme.shapes.medium, modifier = Modifier.padding(12.dp)) {
        Column(Modifier.padding(12.dp).fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(stringResource(S.string.wa_report_title), style = MaterialTheme.typography.titleSmall)
            if (t.calls + t.messagesSent + t.messagesReceived == 0) {
                Text(stringResource(S.string.wa_report_empty), style = MaterialTheme.typography.bodySmall)
                return@Column
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                Tile(
                    stringResource(S.string.wa_t_calls),
                    "${t.calls}",
                    stringResource(S.string.wa_t_calls_sub, t.outgoing, t.incoming, t.video)
                )
                Tile(stringResource(S.string.wa_t_answered), if (t.calls == 0) "—" else "${t.connected * 100 / t.calls}%", null)
                Tile(
                    stringResource(S.string.wa_t_talk),
                    talk(t.talkSec),
                    if (t.connected == 0) null else "⌀ " + talk(t.talkSec / t.connected)
                )
                Tile(stringResource(S.string.wa_t_missed), "${t.missed}", null)
                Tile(
                    stringResource(S.string.wa_t_messages),
                    "${t.messagesSent + t.messagesReceived}",
                    stringResource(S.string.wa_t_messages_sub, t.messagesSent, t.messagesReceived)
                )
                Tile(stringResource(S.string.wa_t_leads), "${t.leads}", null)
            }
            if (r.seesOthers) {
                r.people.forEach { p ->
                    Text(
                        stringResource(
                            S.string.wa_person_line,
                            p.fullName ?: "—",
                            p.calls,
                            p.connected,
                            talk(p.talkSec),
                            p.messages,
                            p.leads
                        ),
                        style = MaterialTheme.typography.bodySmall
                    )
                }
            }
        }
    }
}

@Composable
private fun Tile(label: String, value: String, sub: String?) {
    Column {
        Text(value, style = MaterialTheme.typography.titleMedium)
        Text(label, style = MaterialTheme.typography.labelSmall)
        sub?.let { Text(it, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun WaRowView(r: WaRow, zone: ZoneId, onOpen: () -> Unit, onDelete: () -> Unit) {
    val icon = when (r.media) {
        "message" -> "💬"
        "video" -> "🎥"
        else -> "📞"
    }
    val arrow = if (r.direction == "incoming") {
        "↙"
    } else if (r.direction == "outgoing") {
        "↗"
    } else {
        "✕"
    }
    val what = when {
        r.media == "message" && r.direction == "incoming" -> stringResource(S.string.wa_msg_received)
        r.media == "message" -> stringResource(S.string.wa_msg_sent)
        r.direction == "missed" || r.direction == "rejected" -> stringResource(S.string.wa_missed_call)
        else -> stringResource(
            if (r.direction == "incoming") {
                if (r.media == "video") S.string.wa_in_video else S.string.wa_in_call
            } else {
                if (r.media == "video") S.string.wa_out_video else S.string.wa_out_call
            }
        ) + " · " + stringResource(outcomeLabel(r.outcome)) + (r.durationSec?.takeIf { it > 0 }?.let { " · " + talk(it) } ?: "")
    }
    Column(
        Modifier.fillMaxWidth()
            .combinedClickable(onClick = onOpen, onLongClick = { if (r.canDelete) onDelete() })
            .padding(horizontal = 16.dp, vertical = 8.dp)
    ) {
        Row {
            Text("$icon  ")
            Text(r.lead, style = MaterialTheme.typography.titleSmall, modifier = Modifier.weight(1f))
            Text(LeadTime.dayTime(r.at, zone).orEmpty(), style = MaterialTheme.typography.labelSmall)
        }
        Text("$arrow $what", style = MaterialTheme.typography.bodySmall)
        r.notes?.let { Text("“$it”", style = MaterialTheme.typography.bodySmall) }
        Text(
            listOfNotNull(r.contact, r.user).joinToString(" · "),
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )
    }
    HorizontalDivider()
}
