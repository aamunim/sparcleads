package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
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
import com.sparcleads.atracker.core.model.ConsentEvent
import com.sparcleads.atracker.core.model.ConsentInfo
import com.sparcleads.atracker.core.model.ConsentState
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.TextButton
import java.time.ZoneId
import kotlinx.coroutines.launch

// The lead page's Consent card (§1.25.7 item 1, D275): whether the number (and email) may get SMS,
// WhatsApp, calls or email, the history, and recording what the person said. Hidden for people
// without `consent.view` (the server refuses them).

private val PHONE = Regex("^\\+?[0-9]{10,15}$")

@Composable
internal fun ConsentCard(repo: LeadRepository, phone: String?, email: String?, canEdit: Boolean, zone: ZoneId) {
    val number = phone?.filter { it.isDigit() || it == '+' }?.takeIf { PHONE.matches(it) }
    val mail = email?.trim()?.takeIf { it.contains('@') }
    if (number == null && mail == null) return
    var reload by remember { mutableIntStateOf(0) }
    var phoneInfo by remember(number) { mutableStateOf<ConsentInfo?>(null) }
    var emailInfo by remember(mail) { mutableStateOf<ConsentInfo?>(null) }
    var recording by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(number, mail, reload) {
        number?.let { repo.consentGet("phone", it).onSuccess { i -> phoneInfo = i } }
        mail?.let { repo.consentGet("email", it).onSuccess { i -> emailInfo = i } }
    }
    if (phoneInfo == null && emailInfo == null) return
    ConsentBody(phoneInfo, emailInfo, zone, canEdit, onRecord = { kind -> recording = kind })
    recording?.let { kind ->
        val value = if (kind == "email") mail else number
        if (value != null) {
            ConsentSheet(
                repo,
                kind,
                value,
                if (kind == "email") emailInfo else phoneInfo,
                onDone = {
                    recording = null
                    reload++
                },
                onDismiss = { recording = null }
            )
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ConsentBody(phone: ConsentInfo?, email: ConsentInfo?, zone: ZoneId, canEdit: Boolean, onRecord: (String) -> Unit) {
    val c = At.colors
    var open by remember { mutableStateOf(false) }
    val history = (phone?.history.orEmpty() + email?.history.orEmpty()).sortedByDescending { it.at.orEmpty() }
    AtCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(AtIcons.ShieldCheck, null, Modifier.size(20.dp), tint = c.primary)
            Text(stringResource(S.string.cns_title), style = At.type.name, modifier = Modifier.weight(1f))
            if (history.isNotEmpty()) {
                IconAction(
                    if (open) AtIcons.ChevronUp else AtIcons.ChevronDown,
                    stringResource(if (open) S.string.papers_fold else S.string.papers_unfold),
                    { open = !open }
                )
            }
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            phone?.let { i -> ConsentInfo.PHONE_CHANNELS.forEach { ch -> ChannelPill(ch, i.of(ch)) } }
            email?.let { i -> ChannelPill("email", i.of("email")) }
        }
        if (open) {
            history.take(20).forEach { e -> HistoryLine(e, zone) }
        } else if (history.isNotEmpty()) {
            Text(stringResource(S.string.cns_history_n, history.size), style = At.type.bodySmall, color = c.textMuted)
        }
        if (canEdit) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (phone != null) TextButton(onClick = { onRecord("phone") }) { Text(stringResource(S.string.cns_record_phone)) }
                if (email != null) TextButton(onClick = { onRecord("email") }) { Text(stringResource(S.string.cns_record_email)) }
            }
        }
    }
}

@Composable
private fun ChannelPill(channel: String, s: ConsentState) {
    val c = At.colors
    val tone = when (s.status) {
        "opted_in" -> c.ok
        "opted_out", "opted_out_all" -> c.danger
        else -> c.neutral
    }
    Pill(stringResource(S.string.cns_pill, stringResource(consentChannel(channel)), stringResource(statusLabel(s.status))), tone)
}

@Composable
private fun HistoryLine(e: ConsentEvent, zone: ZoneId) {
    val c = At.colors
    Column {
        val head = listOfNotNull(
            LeadTime.day(e.at, zone),
            stringResource(consentChannel(e.channel)),
            stringResource(actionLabel(e.action))
        ).joinToString(" · ")
        Text(head + if (e.applied) "" else " · " + stringResource(S.string.cns_not_applied), style = At.type.body)
        val sub = listOfNotNull(stringResource(methodLabel(e.method)), e.by, e.note?.let { "“$it”" }).joinToString(" · ")
        Text(sub, style = At.type.bodySmall, color = c.textMuted)
    }
}

private fun consentChannel(ch: String) = when (ch) {
    "sms" -> S.string.cns_ch_sms
    "whatsapp" -> S.string.cns_ch_wa
    "call" -> S.string.cns_ch_call
    else -> S.string.cns_ch_email
}

private fun statusLabel(s: String) = when (s) {
    "opted_in" -> S.string.cns_s_in
    "opted_out" -> S.string.cns_s_out
    "opted_out_all" -> S.string.cns_s_out_all
    else -> S.string.cns_s_unknown
}

private fun actionLabel(a: String) = when (a) {
    "opt_in", "reopt_in" -> S.string.cns_a_in
    "opt_out" -> S.string.cns_a_out
    "opt_out_all" -> S.string.cns_a_out_all
    else -> S.string.cns_a_expired
}

private fun methodLabel(m: String) = when (m) {
    "public_form" -> S.string.cns_m_form
    "staff_verbal" -> S.string.cns_m_verbal
    "staff_written" -> S.string.cns_m_written
    "import_declared" -> S.string.cns_m_import
    "sms_keyword", "wa_keyword", "wa_button" -> S.string.cns_m_keyword
    "optout_page" -> S.string.cns_m_page
    "api" -> S.string.cns_m_api
    else -> S.string.cns_m_system
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ConsentSheet(
    repo: LeadRepository,
    kind: String,
    value: String,
    current: ConsentInfo?,
    onDone: () -> Unit,
    onDismiss: () -> Unit
) {
    val scope = rememberCoroutineScope()
    val all = ConsentInfo.channelsFor(kind)
    var action by remember { mutableStateOf("opt_out") }
    var channels by remember { mutableStateOf(all.toSet()) }
    var method by remember { mutableStateOf("staff_verbal") }
    var note by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val problem = ConsentInfo.problem(kind, action, channels, method, note, current)
    AtSheet(
        title = stringResource(S.string.cns_sheet_title),
        subtitle = value,
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy && problem == null, onClick = {
                busy = true
                error = null
                val send = if (action == "opt_out_all") all else all.filter { it in channels }
                scope.launch {
                    repo.consentRecord(kind, value, send, action, method, note.trim().ifEmpty { null })
                        .onSuccess { onDone() }
                        .onFailure { error = it.message }
                    busy = false
                }
            }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        CapText(stringResource(S.string.cns_what))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            ConsentInfo.ACTIONS.forEach { a ->
                FilterPill(stringResource(actionLabel(a)), selected = action == a, onClick = { action = a })
            }
        }
        if (action != "opt_out_all" && all.size > 1) {
            CapText(stringResource(S.string.cns_channels))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                all.forEach { ch ->
                    FilterPill(stringResource(consentChannel(ch)), selected = ch in channels, onClick = {
                        channels = if (ch in channels) channels - ch else channels + ch
                    })
                }
            }
        }
        CapText(stringResource(S.string.cns_how))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            ConsentInfo.METHODS.forEach { m ->
                FilterPill(stringResource(methodLabel(m)), selected = method == m, onClick = { method = m })
            }
        }
        OutlinedTextField(
            value = note,
            onValueChange = { note = it.take(300) },
            label = { Text(stringResource(if (problem == "note") S.string.cns_note_required else S.string.cns_note)) }
        )
        Text(
            stringResource(if (action == "opt_in") S.string.cns_hint_in else S.string.cns_hint_out),
            style = At.type.bodySmall,
            color = At.colors.textMuted
        )
        error?.let { Banner(it, At.colors.danger) }
    }
}
