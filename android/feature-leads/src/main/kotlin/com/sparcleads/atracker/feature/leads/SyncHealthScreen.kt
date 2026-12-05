package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.SyncHealth
import com.sparcleads.atracker.core.model.SyncHealthRow
import com.sparcleads.atracker.core.model.SyncStatus
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.StatTile
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.launch

/** Sync health (§5.3 5.8): every phone's call sync, reminders, and "Sync required" for Owners. */
@OptIn(ExperimentalLayoutApi::class, ExperimentalFoundationApi::class)
@Composable
fun SyncHealthScreen(repo: LeadRepository, zone: ZoneId, onBack: () -> Unit) {
    val c = At.colors
    val scope = rememberCoroutineScope()
    var data by remember { mutableStateOf<SyncHealth?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var note by remember { mutableStateOf<String?>(null) }
    var filter by remember { mutableStateOf<String?>(null) }
    var remind by remember { mutableStateOf<List<SyncHealthRow>?>(null) }
    var forget by remember { mutableStateOf<SyncHealthRow?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    val sentText = stringResource(S.string.sh_sent_x)
    BackHandler(onBack = onBack)
    LaunchedEffect(reload) { repo.syncHealth().onSuccess { data = it }.onFailure { error = it.message } }
    val now = Instant.now()
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.sh_title), onBack = onBack)
        val d = data
        if (d == null) {
            error?.let { Banner(it, c.danger, Modifier.padding(16.dp), icon = AtIcons.TriangleAlert) }
                ?: Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Column
        }
        val rows = d.rows.map { r ->
            val (status, why) = SyncStatus.of(r, now, LeadTime.parse(r.lastSyncAt))
            Triple(r, status, why)
        }
            .sortedWith(compareBy({ SyncStatus.order(it.second) }, { it.first.name }))
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            note?.let { Banner(it, c.ok, icon = AtIcons.Check) }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                listOf(SyncStatus.PROBLEM, SyncStatus.LATE, SyncStatus.NOT_SET_UP, SyncStatus.OK).forEach { s ->
                    StatTile(
                        rows.count { it.second == s }.toString(),
                        statusLabel(s),
                        Modifier.weight(1f).combinedClickable(onClick = { filter = if (filter == s) null else s })
                    )
                }
            }
            if (filter != null) TextButton(onClick = { filter = null }) { Text(stringResource(S.string.sh_everyone)) }
            val needs = rows.filter { it.second in setOf(SyncStatus.PROBLEM, SyncStatus.LATE, SyncStatus.NOT_SET_UP) }.map { it.first }
            if (d.canRemind && needs.isNotEmpty()) {
                Button(onClick = { remind = needs.distinctBy { it.userId } }, modifier = Modifier.fillMaxWidth()) {
                    Text(stringResource(S.string.sh_remind_all, needs.distinctBy { it.userId }.size))
                }
            }
            rows.filter { (filter == null && it.second != SyncStatus.NOT_ALLOWED) || it.second == filter }.forEach { (r, status, why) ->
                val tone = when (status) {
                    SyncStatus.PROBLEM -> c.danger
                    SyncStatus.LATE -> c.warn
                    SyncStatus.OK -> c.ok
                    else -> c.neutral
                }
                AtCard(
                    Modifier.fillMaxWidth().combinedClickable(
                        onClick = {},
                        onLongClick = { if (r.deviceId != null) forget = r }
                    )
                ) {
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text(r.name, style = At.type.name, color = c.text, modifier = Modifier.weight(1f))
                            if (r.required) Pill("🔒 " + stringResource(S.string.sh_required), c.info, bold = false)
                            Pill(statusLabel(status), tone)
                        }
                        r.deviceLabel?.let { label ->
                            Text(
                                "📱 " + listOfNotNull(label, r.appVersion?.let { "v$it" }, r.simLabel).joinToString(" · "),
                                style = At.type.bodySmall,
                                color = c.textMuted
                            )
                        }
                        if (r.deviceId != null) {
                            Text(
                                stringResource(
                                    S.string.sh_stats,
                                    LeadTime.dayTime(r.lastSyncAt, zone) ?: stringResource(S.string.sh_never),
                                    r.waiting ?: 0,
                                    r.callsToday
                                ),
                                style = At.type.body,
                                color = if ((r.waiting ?: 0) >= 20) c.warn.fg else c.textBody
                            )
                        }
                        why.forEach { w -> Text("• " + problemLine(w), style = At.type.bodySmall, color = tone.fg) }
                        r.lastPhoneCall?.let {
                            Text(
                                stringResource(S.string.sh_last_call, LeadTime.dayTime(it, zone) ?: ""),
                                style = At.type.bodySmall,
                                color = c.textMuted
                            )
                        }
                        r.nudge?.createdAt?.let { at ->
                            Text(
                                "🔔 " + stringResource(S.string.sh_reminded, LeadTime.dayTime(at, zone) ?: "") + " · " +
                                    (
                                        r.nudge?.seenAt?.let { stringResource(S.string.sh_seen, LeadTime.dayTime(it, zone) ?: "") }
                                            ?: stringResource(S.string.sh_not_seen)
                                        ),
                                style = At.type.bodySmall,
                                color = c.textMuted
                            )
                        }
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            if (d.canRemind && status != SyncStatus.OK) {
                                FilterPill(stringResource(S.string.sh_remind), selected = false, icon = AtIcons.Bell, onClick = {
                                    remind =
                                        listOf(r)
                                })
                            }
                        }
                        if (d.canRequire) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(stringResource(S.string.sh_required_switch), style = At.type.bodySmall, modifier = Modifier.weight(1f))
                                Switch(checked = r.required, onCheckedChange = { on ->
                                    scope.launch {
                                        repo.setCallSyncRequired(r.userId, on).onSuccess { reload++ }.onFailure { error = it.message }
                                    }
                                })
                            }
                        }
                    }
                }
            }
            val blocked = rows.filter { it.second == SyncStatus.NOT_ALLOWED }
            if (blocked.isNotEmpty() && filter == null) {
                AtCard(Modifier.fillMaxWidth()) {
                    Text(stringResource(S.string.sh_not_allowed_n, blocked.size), style = At.type.name)
                    Text(blocked.joinToString(", ") { it.first.name }, style = At.type.bodySmall, color = c.textMuted)
                    Text(stringResource(S.string.sh_not_allowed_hint), style = At.type.bodySmall, color = c.textMuted)
                }
            }
            Text(stringResource(S.string.sh_footer), style = At.type.bodySmall, color = c.textMuted)
        }
    }

    remind?.let { who ->
        var msg by remember(who) { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { remind = null },
            title = { Text(stringResource(S.string.sh_remind)) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        stringResource(S.string.sh_to, who.take(3).joinToString(", ") { it.name }) +
                            if (who.size > 3) " " + stringResource(S.string.sh_and_more, who.size - 3) else "",
                        style = At.type.body
                    )
                    OutlinedTextField(msg, { msg = it.take(200) }, label = { Text(stringResource(S.string.sh_message)) })
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    remind = null
                    scope.launch {
                        repo.sendSyncNudge(who.map { it.userId }, msg.ifBlank { null }).onSuccess {
                            note = sentText.format(it.sent, it.cooldown, it.notAllowed)
                            reload++
                        }.onFailure { error = it.message }
                    }
                }) { Text(stringResource(S.string.smsc_send)) }
            },
            dismissButton = { TextButton(onClick = { remind = null }) { Text(stringResource(S.string.common_close)) } }
        )
    }
    forget?.let { r ->
        AlertDialog(
            onDismissRequest = { forget = null },
            text = { Text(stringResource(S.string.sh_forget_q, r.deviceLabel ?: r.deviceId ?: "")) },
            confirmButton = {
                TextButton(onClick = {
                    forget = null
                    scope.launch {
                        repo.forgetSyncDevice(r.userId, r.deviceId ?: return@launch).onSuccess { reload++ }.onFailure { error = it.message }
                    }
                }) { Text(stringResource(S.string.sms_delete)) }
            },
            dismissButton = { TextButton(onClick = { forget = null }) { Text(stringResource(S.string.common_close)) } }
        )
    }
}

@Composable
private fun statusLabel(s: String) = stringResource(
    when (s) {
        SyncStatus.PROBLEM -> S.string.sh_problem
        SyncStatus.LATE -> S.string.sh_late
        SyncStatus.NOT_SET_UP -> S.string.sh_not_set_up
        SyncStatus.OK -> S.string.sh_ok
        else -> S.string.sh_not_allowed
    }
)

@Composable
private fun problemLine(w: String): String = when {
    w == "off" -> stringResource(S.string.sh_p_off)
    w == "permission" -> stringResource(S.string.sh_p_permission)
    w == "never" -> stringResource(S.string.sh_p_never)
    w.startsWith("error:") -> stringResource(S.string.sh_p_error, w.removePrefix("error:"))
    w.startsWith("late:") -> stringResource(S.string.sh_p_late, w.removePrefix("late:").toIntOrNull() ?: 0)
    w.startsWith("waiting:") -> stringResource(S.string.sh_p_waiting, w.removePrefix("waiting:").toIntOrNull() ?: 0)
    else -> w
}
