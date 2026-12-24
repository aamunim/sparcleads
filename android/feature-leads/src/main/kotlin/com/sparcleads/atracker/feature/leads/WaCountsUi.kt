package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.data.WaOpens
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.WaCounts
import com.sparcleads.atracker.core.model.WaMine
import com.sparcleads.atracker.core.model.WaOpensReport
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.SectionCard
import com.sparcleads.atracker.core.ui.StatTile
import com.sparcleads.atracker.core.ui.TextButton
import java.time.ZoneId
import kotlinx.coroutines.launch

// WhatsApp opens in numbers (§2.41 6.6–6.7, D386): Home, a person's page and Reports → Calls.

/** Home: my WhatsApp today, and the opens nobody said the result of; hidden when there is neither. */
@Composable
fun WaHomeCard(repo: LeadRepository, zone: ZoneId, onReport: () -> Unit) {
    val changes by WaOpens.changes.collectAsState()
    var reload by remember { mutableIntStateOf(0) }
    var data by remember { mutableStateOf<WaMine?>(null) }
    var fixing by remember { mutableStateOf(false) }
    LaunchedEffect(changes, reload) { repo.myWaToday().onSuccess { data = it } }
    val d = data ?: return
    if (d.total.opens > 0 || d.unsure.isNotEmpty()) WaHomeBody(d, onFix = { fixing = true }, onReport = onReport)
    if (fixing) WaFixSheet(repo, d.unsure, zone, onDismiss = { fixing = false }, onChanged = { reload++ })
}

@Composable
internal fun WaHomeBody(d: WaMine, onFix: () -> Unit, onReport: () -> Unit) {
    val c = At.colors
    SectionCard(stringResource(S.string.wao_home_title), action = stringResource(S.string.home_open_reports), onAction = onReport) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            StatTile(d.total.opens.toString(), stringResource(S.string.wao_t_opens), Modifier.weight(1f))
            StatTile(d.total.sent.toString(), stringResource(S.string.wao_t_sent), Modifier.weight(1f), valueColor = c.ok.fg)
            StatTile(d.total.called.toString(), stringResource(S.string.wao_t_called), Modifier.weight(1f))
            StatTile(d.total.replied.toString(), stringResource(S.string.wao_t_replied), Modifier.weight(1f))
        }
        if (d.total.opens > 0) {
            Text(stringResource(S.string.wao_rate, d.total.donePct), style = At.type.bodySmall, color = c.textMuted)
        }
        if (d.unsure.isNotEmpty()) TextButton(onClick = onFix) { Text(stringResource(S.string.wao_fix_n, d.unsure.size)) }
    }
}

/** Reports → Calls: the period's opens of everybody I may see, or of the person picked. */
@Composable
internal fun WaReportSection(repo: LeadRepository, from: String, to: String, user: String?, zone: ZoneId) {
    val (data, error) = rememberWaReport(repo, from, to, user)
    error?.let { Banner(it, At.colors.danger, icon = AtIcons.TriangleAlert) }
    val d = data ?: return
    var exporting by remember { mutableStateOf(false) }
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    if (exporting) {
        val table = waTable(d, from, to)
        ExportDialog(onDismiss = { exporting = false }) { format ->
            exporting = false
            scope.launch { ReportExport.share(context, table, "whatsapp-$from-$to", format) }
        }
    }
    SectionCard(
        stringResource(S.string.wao_rep_title),
        action = if (d.total.opens > 0) stringResource(S.string.rpx_title) else null,
        onAction = { exporting = true }
    ) { WaReportBody(d, zone, people = user == null) }
}

/** The numbers as one table for Excel, PDF or CSV (D387). */
@Composable
private fun waTable(d: WaOpensReport, from: String, to: String): ReportTable {
    val places = d.sources.associate { it.key to stringResource(waSource(it.key)) }
    val parts = listOf(S.string.wao_x_total, S.string.wao_x_person, S.string.wao_x_day, S.string.wao_x_place, S.string.wao_x_template)
        .map { stringResource(it) }
    val header = listOf(
        S.string.wao_x_part,
        S.string.wao_x_name,
        S.string.wao_t_opens,
        S.string.wao_t_sent,
        S.string.wao_t_called,
        S.string.wao_t_estimated,
        S.string.wao_t_unsure,
        S.string.wao_t_replied
    ).map { stringResource(it) }
    return ReportTable(stringResource(S.string.wao_rep_title), "$from – $to", header, d.table(parts) { places[it] ?: it })
}

/** Team activity → a person: the same numbers inside their WhatsApp section. */
@Composable
internal fun WaPersonOpens(repo: LeadRepository, userId: String, from: String, to: String, zone: ZoneId) {
    val (data, error) = rememberWaReport(repo, from, to, userId)
    CapText(stringResource(S.string.wao_rep_title))
    error?.let { Text(it, style = At.type.bodySmall, color = At.colors.danger.fg) }
    data?.let { WaReportBody(it, zone, people = false) }
}

@Composable
private fun rememberWaReport(repo: LeadRepository, from: String, to: String, user: String?): Pair<WaOpensReport?, String?> {
    var state by remember(from, to, user) { mutableStateOf<Pair<WaOpensReport?, String?>>(null to null) }
    LaunchedEffect(from, to, user) {
        repo.waReport(from, to, user).onSuccess { state = it to null }.onFailure { state = null to it.message }
    }
    return state
}

@Composable
internal fun WaReportBody(d: WaOpensReport, zone: ZoneId, people: Boolean) {
    val c = At.colors
    val t = d.total
    if (t.opens == 0) {
        Text(stringResource(S.string.wao_rep_none), style = At.type.bodySmall, color = c.textMuted)
        return
    }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        listOf(
            listOf(t.opens to S.string.wao_t_opens, t.sent to S.string.wao_t_sent, t.called to S.string.wao_t_called),
            listOf(t.replied to S.string.wao_t_replied, t.estimated to S.string.wao_t_estimated, t.unknown to S.string.wao_t_unsure)
        ).forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                row.forEach { (n, label) -> StatTile(n.toString(), stringResource(label), Modifier.weight(1f)) }
            }
        }
        Text(stringResource(S.string.wao_rate, t.donePct), style = At.type.bodySmall, color = c.textMuted)
        if (people && d.people.size > 1) WaRows(stringResource(S.string.wao_by_person), d.people) { it.name.orEmpty() }
        if (d.days.size > 1) WaRows(stringResource(S.string.wao_by_day), d.days.take(14)) { waDayLabel(it.key, zone) }
        WaRows(stringResource(S.string.wao_by_source), d.sources) { stringResource(waSource(it.key)) }
        if (d.templates.isNotEmpty()) {
            WaRows(stringResource(S.string.wao_by_template), d.templates.take(10), replies = true) { it.name.orEmpty() }
        }
        Text(stringResource(S.string.wao_rep_note), style = At.type.caption, color = c.textMuted)
    }
}

/** A bar for each row: all its opens, the part that was sent or called in green. */
@Composable
private fun WaRows(title: String, rows: List<WaCounts>, replies: Boolean = false, label: @Composable (WaCounts) -> String) {
    val c = At.colors
    val max = rows.maxOfOrNull { it.opens } ?: return
    CapText(title)
    rows.forEach { x ->
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(label(x), style = At.type.body, modifier = Modifier.weight(1f))
                val reply = x.replyPct?.takeIf { replies }
                Text(
                    stringResource(S.string.wao_row, x.opens, x.sent + x.called) +
                        (reply?.let { " · " + stringResource(S.string.wao_row_replied, it) } ?: ""),
                    style = At.type.label,
                    color = c.textMuted
                )
            }
            Row(
                Modifier.fillMaxWidth(x.opens.toFloat() / max).height(8.dp).clip(AtShape.chip).background(c.primary.copy(alpha = 0.3f))
            ) {
                Box(Modifier.fillMaxHeight().fillMaxWidth(x.donePct / 100f).background(c.ok.fg))
            }
        }
    }
}

private fun waSource(key: String) = when (key) {
    "lead_page" -> S.string.wao_src_lead_page
    "lead_list" -> S.string.wao_src_lead_list
    "board" -> S.string.wao_src_board
    "template" -> S.string.wao_src_template
    else -> S.string.wao_src_other
}
