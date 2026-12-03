package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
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
import com.sparcleads.atracker.core.model.WaReport
import com.sparcleads.atracker.core.model.WaRow
import com.sparcleads.atracker.core.model.WaSummary
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Avatar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.SectionCard
import com.sparcleads.atracker.core.ui.StatTile
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.launch

private fun talk(sec: Int): String = if (sec < 60) "${sec}s" else "${sec / 60}m ${sec % 60}s"

/** WhatsApp calls (§2.41 6.3) with the WhatsApp report card (§6.7) on top. */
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
                Button(danger = true, onClick = {
                    deleting = null
                    scope.launch {
                        repo.deleteCall(r.id, noteOnly = false).onSuccess {
                            undo = it
                            reload++
                        }.onFailure { error = it.message }
                    }
                }) { Text(stringResource(S.string.wa_delete)) }
            },
            dismissButton = { OutlinedButton(onClick = { deleting = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }

    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.wa_calls_title), onBack = onBack, subtitle = stringResource(S.string.wa_subtitle))
        LazyColumn(
            Modifier.fillMaxSize(),
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            item {
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    listOf(1 to S.string.wa_today, 7 to S.string.wa_7_days, 30 to S.string.wa_30_days).forEach { (d, label) ->
                        FilterPill(stringResource(label), selected = days == d, onClick = { days = d })
                    }
                    Spacer(Modifier.width(4.dp))
                    listOf("all" to S.string.wa_kind_all, "calls" to S.string.wa_kind_calls, "messages" to S.string.wa_kind_messages)
                        .forEach { (k, label) ->
                            FilterPill(stringResource(label), selected = kind == k, onClick = { kind = k })
                        }
                }
            }
            item {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    StatTile("${summary.calls}", stringResource(S.string.wa_t_calls), Modifier.weight(1f))
                    StatTile(
                        if (summary.calls == 0) "—" else "${summary.connected * 100 / summary.calls}%",
                        stringResource(S.string.wa_t_answered),
                        Modifier.weight(1f)
                    )
                    StatTile("${summary.messages}", stringResource(S.string.wa_t_messages), Modifier.weight(1f))
                }
            }
            undo?.let { activityId ->
                item {
                    Banner(
                        stringResource(S.string.wa_deleted),
                        c.neutral,
                        icon = AtIcons.Trash2,
                        action = stringResource(S.string.calls_undo),
                        onAction = {
                            undo = null
                            scope.launch { repo.restore(activityId).onSuccess { reload++ }.onFailure { error = it.message } }
                        }
                    )
                }
            }
            error?.let { item { Banner(it, c.danger, icon = AtIcons.TriangleAlert) } }
            val list = rows
            when {
                list == null -> if (error == null) {
                    item {
                        Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                    }
                }
                list.isEmpty() -> item { EmptyState(stringResource(S.string.wa_empty), icon = AtIcons.MessageCircle) }
                else -> {
                    item {
                        RowGroup(
                            rows = list.map<WaRow, @Composable () -> Unit> { r ->
                                { WaRowView(r, zone, onOpen = { onOpen(r.leadId) }, onDelete = { deleting = r }) }
                            }
                        )
                    }
                    if (more) {
                        item {
                            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                                OutlinedButton(onClick = ::loadMore) { Text(stringResource(S.string.wa_more)) }
                            }
                        }
                    }
                }
            }
            report?.let { r -> item { ReportCard(r) } }
        }
    }
}

@Composable
private fun ReportCard(r: WaReport) {
    val t = r.totals
    if (t.calls + t.messagesSent + t.messagesReceived == 0) return
    SectionCard(stringResource(S.string.wa_report_title), icon = AtIcons.MessageCircle) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            StatTile(talk(t.talkSec), stringResource(S.string.wa_t_talk), Modifier.weight(1f))
            StatTile("${t.missed}", stringResource(S.string.wa_t_missed), Modifier.weight(1f), valueColor = At.colors.danger.fg)
            StatTile("${t.leads}", stringResource(S.string.wa_t_leads), Modifier.weight(1f))
        }
        Text(
            stringResource(S.string.wa_t_calls_sub, t.outgoing, t.incoming, t.video) + " · " +
                stringResource(S.string.wa_t_messages_sub, t.messagesSent, t.messagesReceived),
            style = At.type.bodySmall,
            color = At.colors.textMuted
        )
        if (r.seesOthers && r.people.isNotEmpty()) {
            CapText(stringResource(S.string.wa_by_person))
            r.people.forEach { p ->
                Text(
                    stringResource(S.string.wa_person_line, p.fullName ?: "—", p.calls, p.connected, talk(p.talkSec), p.messages, p.leads),
                    style = At.type.bodySmall,
                    color = At.colors.textBody
                )
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun WaRowView(r: WaRow, zone: ZoneId, onOpen: () -> Unit, onDelete: () -> Unit) {
    val c = At.colors
    val missed = r.direction == "missed" || r.direction == "rejected"
    val what = when {
        r.media == "message" && r.direction == "incoming" -> stringResource(S.string.wa_msg_received)
        r.media == "message" -> stringResource(S.string.wa_msg_sent)
        missed -> stringResource(S.string.wa_missed_call)
        else -> stringResource(
            if (r.direction == "incoming") {
                if (r.media == "video") S.string.wa_in_video else S.string.wa_in_call
            } else {
                if (r.media == "video") S.string.wa_out_video else S.string.wa_out_call
            }
        ) + " · " + stringResource(outcomeLabel(r.outcome)) + (r.durationSec?.takeIf { it > 0 }?.let { " · " + talk(it) } ?: "")
    }
    val (pill, tone) = when {
        r.media == "message" && r.direction == "incoming" -> S.string.wa_pill_reply to c.ok
        r.media == "message" -> S.string.wa_pill_sent to c.neutral
        missed -> S.string.wa_pill_missed to c.danger
        r.media == "video" -> S.string.wa_pill_video to c.info
        else -> S.string.wa_pill_call to c.info
    }
    val sub = listOfNotNull(what, LeadTime.dayTime(r.at, zone)).joinToString(" · ") +
        (r.notes?.let { "\n“$it”" } ?: "") +
        (listOfNotNull(r.contact, r.user).takeIf { it.isNotEmpty() }?.let { "\n" + it.joinToString(" · ") } ?: "")
    ListLine(
        title = r.lead,
        sub = sub,
        modifier = Modifier.combinedClickable(onClick = onOpen, onLongClick = { if (r.canDelete) onDelete() }),
        leading = { Avatar(r.lead, size = 40.dp, letters = 2) }
    ) {
        Pill(stringResource(pill), tone)
    }
}
