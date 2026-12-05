package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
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
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.TemplateReport
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.StatTile
import java.time.LocalDate
import java.time.ZoneId

/** Message templates report (§5.1 7.6): sent, leads, replied, moved on and admitted within 7 days. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun TemplateReportScreen(repo: LeadRepository, zone: ZoneId, onBack: () -> Unit) {
    var period by rememberSaveable { mutableStateOf("month") }
    var data by remember { mutableStateOf<TemplateReport?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = onBack)
    val (from, to) = reportPeriod(period, LocalDate.now(zone))
    LaunchedEffect(from, to) {
        data = null
        error = null
        repo.templateReport(from.toString(), to.toString()).onSuccess { data = it }.onFailure { error = it.message }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.trp_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(
                    "week" to S.string.act_week,
                    "month" to S.string.act_month,
                    "lastmonth" to S.string.rep_last_month,
                    "30" to S.string.rep_30_days,
                    "year" to S.string.rep_this_year
                ).forEach { (k, t) -> FilterPill(stringResource(t), selected = period == k, onClick = { period = k }) }
            }
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            val d = data
            if (d == null) {
                if (error ==
                    null
                ) {
                    Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                }
                return@Column
            }
            if (d.totals.sent == 0) {
                EmptyState(stringResource(S.string.trp_empty))
                return@Column
            }
            val t = d.totals
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                StatTile("${t.sent}", stringResource(S.string.trp_sent), Modifier.weight(1f))
                StatTile("${t.leads}", stringResource(S.string.trp_leads), Modifier.weight(1f))
                StatTile("${t.replied}", stringResource(S.string.trp_replied), Modifier.weight(1f))
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                StatTile("${t.moved}", stringResource(S.string.trp_moved), Modifier.weight(1f))
                StatTile("${t.admitted}", stringResource(S.string.trp_admitted), Modifier.weight(1f))
                StatTile("${t.edited}", stringResource(S.string.trp_edited), Modifier.weight(1f))
            }
            Text(stringResource(S.string.trp_split, t.whatsapp, t.sms), style = At.type.bodySmall, color = c.textMuted)
            CapText(stringResource(S.string.trp_by_template))
            RowGroup(
                rows = d.templates.map { u ->
                    @Composable {
                        ListLine(
                            u.name + if (u.personal) " · " + stringResource(S.string.trp_personal) else "",
                            stringResource(S.string.trp_line, u.sent, u.leads, u.replied, u.moved, u.admitted)
                        )
                    }
                }
            )
            if (d.people.isNotEmpty()) {
                CapText(stringResource(S.string.trp_by_person))
                RowGroup(
                    rows = d.people.map { p ->
                        @Composable {
                            ListLine(
                                p.fullName ?: "—",
                                stringResource(S.string.trp_person_line, p.sent, p.top ?: "—")
                            )
                        }
                    }
                )
            }
            if (d.unused.isNotEmpty()) {
                CapText(stringResource(S.string.trp_unused))
                Text(d.unused.joinToString(" · ") { it.name }, style = At.type.body, color = c.textBody)
            }
        }
    }
}
