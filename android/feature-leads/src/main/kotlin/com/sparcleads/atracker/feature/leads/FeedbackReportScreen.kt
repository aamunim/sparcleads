package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.FeedbackReport
import com.sparcleads.atracker.core.model.FeedbackReportAnswer
import com.sparcleads.atracker.core.model.MessageDates
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.StatTile
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

// Reports → Applicant feedback (§2.59 9, decisions D243): how applicants rated their visits in a period,
// against the period before, by host and by kind, why requests were not sent, and the answers.

private fun fbBn() = Locale.getDefault().language == "bn"

private fun fbNum(n: Int): String = if (fbBn()) MessageDates.bnDigits(n.toString()) else n.toString()

private fun fbAvg(v: Double): String {
    val s = String.format(Locale.ROOT, "%.1f", v)
    return if (fbBn()) MessageDates.bnDigits(s) else s
}

internal val feedbackPeriods = listOf(
    "week" to S.string.act_week,
    "month" to S.string.act_month,
    "lastmonth" to S.string.rep_last_month,
    "30" to S.string.rep_30_days,
    "year" to S.string.rep_this_year
)

private fun fbKindLabel(k: String?) = when (k) {
    "counselling" -> S.string.fbr_kind_counselling
    "tour" -> S.string.fbr_kind_tour
    "test" -> S.string.fbr_kind_test
    else -> S.string.fbr_kind_visit
}

private fun fbSkipLabel(r: String) = when (r) {
    "off" -> S.string.fbr_skip_off
    "lead_gone" -> S.string.fbr_skip_lead_gone
    "contact" -> S.string.fbr_skip_contact
    "no_number" -> S.string.fbr_skip_no_number
    "no_link" -> S.string.fbr_skip_no_link
    "sms_off" -> S.string.fbr_skip_sms_off
    "email_off" -> S.string.fbr_skip_email_off
    "no_email" -> S.string.fbr_skip_no_email
    "bounced" -> S.string.fbr_skip_bounced
    "opted_out" -> S.string.fbr_skip_opted_out
    else -> S.string.fbr_skip_other
}

private fun fbFilterLabel(f: String) = when (f) {
    FeedbackReport.LOW -> S.string.fbr_f_low
    FeedbackReport.COMMENTS -> S.string.fbr_f_comments
    FeedbackReport.CALL_ME -> S.string.fbr_f_call_me
    else -> S.string.fbr_f_all
}

@Composable
fun FeedbackReportScreen(repo: LeadRepository, zone: ZoneId, onOpenLead: (String) -> Unit, onSettings: (() -> Unit)?, onBack: () -> Unit) {
    var period by rememberSaveable { mutableStateOf("30") }
    var filter by rememberSaveable { mutableStateOf(FeedbackReport.ALL) }
    var data by remember { mutableStateOf<FeedbackReport?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var retry by remember { mutableIntStateOf(0) }
    BackHandler(onBack = onBack)
    val (from, to) = reportPeriod(period, LocalDate.now(zone))
    LaunchedEffect(from, to, retry) {
        data = null
        error = null
        repo.feedbackReport(from.toString(), to.toString()).onSuccess { data = it }.onFailure { error = it.message }
    }
    AtScreen(
        stringResource(S.string.fbr_title),
        onBack = onBack,
        actions = {
            if (onSettings != null) {
                IconButton(onClick = onSettings) { Icon(AtIcons.Settings, stringResource(S.string.af_title)) }
            }
        }
    ) {
        FeedbackReportBody(
            period, { period = it }, data, error, { retry++ }, filter, { filter = it }, zone, onOpenLead
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun ColumnScope.FeedbackReportBody(
    period: String,
    onPeriod: (String) -> Unit,
    data: FeedbackReport?,
    error: String?,
    onRetry: () -> Unit,
    filter: String,
    onFilter: (String) -> Unit,
    zone: ZoneId,
    onOpenLead: (String) -> Unit
) {
    val c = At.colors
    Column(
        Modifier.weight(
            1f
        ).fillMaxWidth().verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 24.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            feedbackPeriods.forEach { (k, t) -> FilterPill(stringResource(t), selected = period == k, onClick = { onPeriod(k) }) }
        }
        if (error != null) {
            LoadFailed(error, onRetry)
            return@Column
        }
        val d = data
        if (d == null) {
            Loading()
            return@Column
        }
        if (d.sent == 0 && d.answered == 0) {
            EmptyState(stringResource(S.string.fbr_empty), body = stringResource(S.string.fbr_empty_sub))
            if (d.skipped.isNotEmpty()) FbSkipped(d)
            return@Column
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            StatTile(d.average?.let { "★ " + fbAvg(it) } ?: "—", stringResource(S.string.af_sum_avg), Modifier.weight(1f))
            StatTile(fbNum(d.answered), stringResource(S.string.fbr_answered), Modifier.weight(1f))
            StatTile("${fbNum(d.responseRate ?: 0)}%", stringResource(S.string.af_sum_rate), Modifier.weight(1f))
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            StatTile(
                fbNum(d.low),
                stringResource(S.string.fbr_low),
                Modifier.weight(1f),
                valueColor = if (d.low >
                    0
                ) {
                    c.danger.fg
                } else {
                    c.text
                }
            )
            StatTile(fbNum(d.contactOk), stringResource(S.string.fbr_call_me), Modifier.weight(1f))
            StatTile(fbNum(d.sent), stringResource(S.string.af_sum_sent), Modifier.weight(1f))
        }
        d.change?.let { ch ->
            val text = when {
                ch > 0 -> stringResource(S.string.fbr_change_up, fbAvg(ch), fbAvg(d.before!!))
                ch < 0 -> stringResource(S.string.fbr_change_down, fbAvg(-ch), fbAvg(d.before!!))
                else -> stringResource(S.string.fbr_change_same, fbAvg(d.before!!))
            }
            Text(
                text,
                style = At.type.bodySmall,
                color = if (ch < 0) {
                    c.danger.fg
                } else if (ch > 0) {
                    c.ok.fg
                } else {
                    c.textMuted
                }
            )
        }
        if (d.expired > 0) {
            Text(stringResource(S.string.fbr_expired, fbNum(d.expired)), style = At.type.bodySmall, color = c.textMuted)
        }
        FbSection {
            CapText(stringResource(S.string.fbr_ratings))
            val most = (1..5).maxOf { d.count(it) }.coerceAtLeast(1)
            (5 downTo 1).forEach { stars -> FbBar("${fbNum(stars)} ★", d.count(stars), most, if (stars <= 2) c.danger.fg else c.ok.fg) }
        }
        if (d.days.size > 1) {
            FbSection {
                CapText(stringResource(S.string.fbr_by_day))
                val most = d.days.maxOf { it.answered }.coerceAtLeast(1)
                val fmt = DateTimeFormatter.ofPattern("d MMM", Locale.ENGLISH)
                d.days.takeLast(14).reversed().forEach { x ->
                    val day = runCatching { LocalDate.parse(x.day).format(fmt) }.getOrDefault(x.day)
                    FbBar(day, x.answered, most, c.primary, x.average?.let { "★ " + fbAvg(it) })
                }
            }
        }
        if (d.hosts.isNotEmpty()) {
            FbSection {
                CapText(stringResource(S.string.fbr_by_host))
                d.hosts.forEach { h ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(h.name ?: stringResource(S.string.fbr_no_host), style = At.type.name)
                            Text(
                                stringResource(S.string.fbr_host_line, fbNum(h.sent), fbNum(h.answered)) +
                                    if (h.low > 0) " · " + stringResource(S.string.fbr_host_low, fbNum(h.low)) else "",
                                style = At.type.bodySmall,
                                color = if (h.low > 0) c.danger.fg else c.textMuted
                            )
                        }
                        Text(h.average?.let { "★ " + fbAvg(it) } ?: "—", style = At.type.name, color = c.text)
                    }
                }
            }
        }
        if (d.kinds.size > 1) {
            FbSection {
                CapText(stringResource(S.string.fbr_by_kind))
                d.kinds.forEach { k ->
                    Row {
                        Text(stringResource(fbKindLabel(k.kind)), style = At.type.body, modifier = Modifier.weight(1f))
                        Text(
                            fbNum(k.answered) + " · " + (
                                k.average?.let {
                                    "★ " + fbAvg(it)
                                } ?: "—"
                                ),
                            style = At.type.body,
                            color = c.textMuted
                        )
                    }
                }
            }
        }
        if (d.skipped.isNotEmpty()) FbSkipped(d)
        CapText(stringResource(S.string.fbr_answers))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            FeedbackReport.FILTERS.forEach { f ->
                FilterPill(stringResource(fbFilterLabel(f)), selected = filter == f, onClick = { onFilter(f) })
            }
        }
        val list = d.answersFor(filter)
        if (list.isEmpty()) {
            Text(stringResource(S.string.fbr_no_answers), style = At.type.bodySmall, color = c.textMuted)
        } else {
            FbSection {
                list.forEachIndexed { i, a ->
                    if (i > 0) HorizontalDivider(color = c.divider)
                    FbAnswerLine(a, zone, onOpenLead)
                }
            }
        }
    }
}

@Composable
private fun FbSection(content: @Composable ColumnScope.() -> Unit) {
    val c = At.colors
    Column(
        Modifier.fillMaxWidth().clip(AtShape.card).background(c.surface).border(1.dp, c.outline, AtShape.card).padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
        content = content
    )
}

@Composable
private fun FbBar(label: String, value: Int, max: Int, color: androidx.compose.ui.graphics.Color, extra: String? = null) {
    val c = At.colors
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(label, style = At.type.bodySmall, color = c.textBody, modifier = Modifier.width(52.dp))
        Box(Modifier.weight(1f).height(8.dp).clip(AtShape.chip).background(c.divider)) {
            Box(Modifier.fillMaxHeight().fillMaxWidth(value.toFloat() / max).clip(AtShape.chip).background(color))
        }
        Text(fbNum(value), style = At.type.bodySmall, color = c.textMuted, modifier = Modifier.width(28.dp))
        if (extra != null) Text(extra, style = At.type.bodySmall, color = c.textMuted, modifier = Modifier.width(48.dp))
    }
}

@Composable
private fun FbSkipped(d: FeedbackReport) {
    FbSection {
        CapText(stringResource(S.string.fbr_skipped))
        d.skipped.forEach { s ->
            Row {
                Text(stringResource(fbSkipLabel(s.reason)), style = At.type.body, modifier = Modifier.weight(1f))
                Text(fbNum(s.n), style = At.type.body, color = At.colors.textMuted)
            }
        }
    }
}

@Composable
private fun FbAnswerLine(a: FeedbackReportAnswer, zone: ZoneId, onOpenLead: (String) -> Unit) {
    val c = At.colors
    Column(
        Modifier.fillMaxWidth().clickable(enabled = a.leadId.isNotEmpty()) { onOpenLead(a.leadId) }.padding(vertical = 4.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp)
    ) {
        Text(
            "★".repeat(a.rating.coerceIn(0, 5)) + "☆".repeat((5 - a.rating).coerceIn(0, 5)) + "  " + (a.lead ?: "—"),
            style = At.type.name,
            color = if (a.rating <= 2) c.danger.fg else c.text
        )
        if (!a.comment.isNullOrBlank()) Text(a.comment!!, style = At.type.bodySmall, color = c.textBody)
        val meta = listOfNotNull(
            LeadTime.day(a.at, zone),
            stringResource(fbKindLabel(a.kind)),
            a.host?.let { stringResource(S.string.fbr_host_by, it) }
        ).joinToString(" · ")
        Text(meta, style = At.type.caption, color = c.textMuted)
        if (a.contactOk) Text(stringResource(S.string.af_contact_ok), style = At.type.caption, color = c.info.fg)
    }
}
