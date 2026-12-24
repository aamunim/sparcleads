package com.sparcleads.atracker.feature.leads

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
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.data.WaOpens
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.WaDay
import com.sparcleads.atracker.core.model.WaOpen
import com.sparcleads.atracker.core.model.WaOpenSummary
import com.sparcleads.atracker.core.model.WaUnsure
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.TextButton
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull

// WhatsApp opens (§2.41 6.6, decisions D242): the sheet on return, the lead page card and its fixes.

/**
 * Mounted once while an institution is open: notes when the app leaves after a WhatsApp open, asks on
 * return "What happened on WhatsApp?" (unless call sync's "ask after WhatsApp" is off), and sends the
 * queue whenever the app comes to the front.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun WhatsAppReturn(institutionId: String, leads: LeadRepository) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var askAfter by remember(institutionId) { mutableStateOf(true) }
    LaunchedEffect(institutionId) {
        leads.settings().onSuccess { all ->
            askAfter = (all["call_sync"]?.first?.get("whatsapp_ask_after") as? JsonPrimitive)?.booleanOrNull ?: true
        }
        WaOpens.flush(context, leads)
    }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    DisposableEffect(lifecycle, institutionId) {
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_STOP -> WaOpens.left(context)
                Lifecycle.Event.ON_START -> {
                    WaOpens.returned(context, askAfter)
                    scope.launch { WaOpens.flush(context, leads) }
                }
                else -> Unit
            }
        }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }
    val asking by WaOpens.asking.collectAsState()
    val a = asking ?: return
    fun answer(result: String) {
        WaOpens.answer(context, result)
        scope.launch { WaOpens.flush(context, leads) }
    }
    ModalBottomSheet(
        onDismissRequest = { answer("unknown") },
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    ) {
        WaReturnBody(a.open, onAnswer = ::answer)
    }
}

/** The sheet's body: the lead, then "Sent a message", "Called on WhatsApp", "Nothing", "Not sure". */
@Composable
internal fun WaReturnBody(open: WaOpen, onAnswer: (String) -> Unit) {
    val c = At.colors
    Column(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp).padding(bottom = 24.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(AtIcons.MessageCircle, null, Modifier.size(22.dp), tint = c.whatsapp.fg)
            Column(Modifier.weight(1f)) {
                Text(stringResource(S.string.wao_q_title), style = At.type.name)
                Text(open.leadName, style = At.type.bodySmall, color = c.textMuted)
            }
        }
        open.templateName?.let { Text(stringResource(S.string.wao_q_template, it), style = At.type.bodySmall, color = c.textMuted) }
        Button(onClick = { onAnswer("sent") }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.wao_sent)) }
        OutlinedButton(onClick = { onAnswer("called") }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.wao_called)) }
        OutlinedButton(onClick = { onAnswer("nothing") }, modifier = Modifier.fillMaxWidth()) {
            Text(stringResource(if (open.templateId != null) S.string.wao_nothing_template else S.string.wao_nothing))
        }
        TextButton(onClick = { onAnswer("unknown") }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.wao_unsure)) }
        Text(stringResource(S.string.wao_q_hint), style = At.type.bodySmall, color = c.textFaint)
    }
}

/** The lead page's 📲 WhatsApp card (team totals, per day per person, opens to fix); hidden with no opens. */
@Composable
internal fun WaSummaryCard(repo: LeadRepository, leadId: String, zone: ZoneId) {
    val changes by WaOpens.changes.collectAsState()
    var reload by remember(leadId) { mutableIntStateOf(0) }
    var data by remember(leadId) { mutableStateOf<WaOpenSummary?>(null) }
    var fixing by remember { mutableStateOf(false) }
    LaunchedEffect(leadId, changes, reload) { repo.leadWaSummary(leadId).onSuccess { data = it } }
    val d = data ?: return
    if (d.opens == 0) return
    WaSummaryBody(d, zone, onFix = { fixing = true })
    if (fixing) {
        WaFixSheet(repo, d.unsure, zone, onDismiss = { fixing = false }, onChanged = { reload++ })
    }
}

private val dayFmt = DateTimeFormatter.ofPattern("d MMM", Locale.ENGLISH)
private val timeFmt = DateTimeFormatter.ofPattern("h:mm a", Locale.ENGLISH)

@Composable
internal fun waDayLabel(day: String, zone: ZoneId): String {
    val d = runCatching { LocalDate.parse(day) }.getOrNull() ?: return day
    val today = LocalDate.now(zone)
    return when (d) {
        today -> stringResource(S.string.wao_today)
        today.minusDays(1) -> stringResource(S.string.wao_yesterday)
        else -> d.format(dayFmt)
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun WaSummaryBody(d: WaOpenSummary, zone: ZoneId, onFix: () -> Unit) {
    val c = At.colors
    var open by remember { mutableStateOf(false) }
    AtCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(AtIcons.MessageCircle, null, Modifier.size(20.dp), tint = c.whatsapp.fg)
            Text(stringResource(S.string.wao_card_title), style = At.type.name, modifier = Modifier.weight(1f))
            if (d.days.size > 1) {
                IconAction(
                    if (open) AtIcons.ChevronUp else AtIcons.ChevronDown,
                    stringResource(if (open) S.string.papers_fold else S.string.papers_unfold),
                    { open = !open }
                )
            }
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Pill(stringResource(S.string.wao_opens_n, d.opens), c.whatsapp)
            if (d.sent > 0) Pill(stringResource(S.string.wao_sent_n, d.sent), c.ok)
            if (d.called > 0) Pill(stringResource(S.string.wao_called_n, d.called), c.info)
            if (d.replies > 0) Pill(stringResource(S.string.wao_replies_n, d.replies), c.teal)
        }
        if (d.estimated > 0) Text(stringResource(S.string.wao_estimated_n, d.estimated), style = At.type.bodySmall, color = c.textMuted)
        val days = if (open) d.days else d.days.take(1)
        days.forEach { x -> WaDayLine(x, zone) }
        if (d.unsure.isNotEmpty()) {
            TextButton(onClick = onFix) { Text(stringResource(S.string.wao_fix_n, d.unsure.size)) }
        }
    }
}

@Composable
private fun WaDayLine(x: WaDay, zone: ZoneId) {
    val c = At.colors
    val parts = buildList {
        add(stringResource(S.string.wao_line_opens, x.opens))
        if (x.sent > 0) add(stringResource(S.string.wao_line_sent, x.sent))
        if (x.called > 0) add(stringResource(S.string.wao_line_called, x.called))
        if (x.unknown > 0) add(stringResource(S.string.wao_line_unknown, x.unknown))
    }
    val times = listOfNotNull(LeadTime.parse(x.firstAt), LeadTime.parse(x.lastAt)).map { it.atZone(zone).format(timeFmt) }.distinct()
    Column {
        Text(
            waDayLabel(x.day, zone) + (x.userName?.let { " · $it" } ?: ""),
            style = At.type.bodySmall,
            color = c.textBody
        )
        Text(
            (parts + times.joinToString("–")).filter { it.isNotEmpty() }.joinToString(" · ") +
                x.templates.joinToString("") { " · 📝 " + it.name },
            style = At.type.bodySmall,
            color = c.textMuted
        )
    }
}

/** The opens still "not sure": each can be marked sent, called or nothing. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun WaFixSheet(repo: LeadRepository, list: List<WaUnsure>, zone: ZoneId, onDismiss: () -> Unit, onChanged: () -> Unit) {
    val scope = rememberCoroutineScope()
    var done by remember { mutableStateOf(setOf<String>()) }
    var error by remember { mutableStateOf<String?>(null) }
    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        WaFixBody(list.filter { it.id !in done }, zone, error) { id, result ->
            error = null
            scope.launch {
                repo.setWaOpenResult(id, result).onSuccess {
                    done = done + id
                    onChanged()
                }.onFailure { error = it.message }
            }
        }
    }
}

@Composable
internal fun WaFixBody(list: List<WaUnsure>, zone: ZoneId, error: String?, onSet: (String, String) -> Unit) {
    val c = At.colors
    Column(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp).padding(bottom = 24.dp).verticalScroll(rememberScrollState()),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Text(stringResource(S.string.wao_fix_title), style = At.type.name)
        error?.let { Text(it, color = c.danger.fg, style = At.type.bodySmall) }
        if (list.isEmpty()) Text(stringResource(S.string.wao_fix_none), style = At.type.bodySmall, color = c.textMuted)
        list.forEach { u ->
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                val at = LeadTime.parse(u.at)?.atZone(zone)
                Text(
                    listOfNotNull(u.lead, at?.format(dayFmt), at?.format(timeFmt), u.template?.let { "📝 $it" }).joinToString(" · ") +
                        if (u.estimated) " · ≈" else "",
                    style = At.type.bodySmall,
                    color = c.textBody
                )
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    OutlinedButton(onClick = { onSet(u.id, "sent") }) { Text(stringResource(S.string.wao_fix_sent)) }
                    OutlinedButton(onClick = { onSet(u.id, "called") }) { Text(stringResource(S.string.wao_fix_called)) }
                    OutlinedButton(onClick = { onSet(u.id, "nothing") }) { Text(stringResource(S.string.wao_fix_nothing)) }
                }
            }
        }
    }
}
