package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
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
import com.sparcleads.atracker.core.model.CompareResult
import com.sparcleads.atracker.core.model.CompareTrend
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.BarRows
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.Donut
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.HeatGrid
import com.sparcleads.atracker.core.ui.LineChart
import kotlinx.serialization.json.JsonObject

/**
 * The comparative report's charts (§4.8.5) for one activity: A vs B bars per person, the trend of both periods
 * aligned by day (or week), each person's share, a person × day heatmap and the weekday × hour heatmap of calls.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun CompareCharts(repo: LeadRepository, r: CompareResult, request: JsonObject) {
    val c = At.colors
    var metric by rememberSaveable(r.metrics) { mutableStateOf(r.metrics.firstOrNull() ?: "calls") }
    var kind by rememberSaveable { mutableStateOf("bars") }
    var trend by remember(r, metric) { mutableStateOf<CompareTrend?>(null) }
    var error by remember(r, metric) { mutableStateOf<String?>(null) }
    val needsTrend = kind in setOf("trend", "people_days", "hours")
    LaunchedEffect(r, metric, needsTrend) {
        if (!needsTrend || trend != null) return@LaunchedEffect
        repo.compareTrend(request, metric).onSuccess { trend = it }.onFailure { error = it.message }
    }
    CapText(stringResource(S.string.cmp_charts))
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        r.metrics.forEach { m -> FilterPill(compareMetricName(m), selected = metric == m, onClick = { metric = m }) }
    }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        listOf(
            "bars" to S.string.cmp_ch_bars,
            "trend" to S.string.cmp_ch_trend,
            "share" to S.string.cmp_ch_share,
            "people_days" to S.string.cmp_ch_days,
            "hours" to S.string.cmp_ch_hours
        ).forEach { (k, t) -> FilterPill(stringResource(t), selected = kind == k, onClick = { kind = k }) }
    }
    val people = r.rows.filter { !it.isGroup }
    AtCard {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            when (kind) {
                "bars" -> {
                    Text(stringResource(S.string.cmp_ch_ab), style = At.type.bodySmall, color = c.textMuted)
                    BarRows(people.map { Triple(it.name, it.a[metric], it.b[metric]) }, showB = true)
                }
                "share" -> Donut(people.map { it.name to (it.a[metric] ?: 0.0) }, stringResource(S.string.bld_other))
                else -> {
                    error?.let { Text(it, color = c.danger.fg) }
                    val t = trend
                    if (t == null) {
                        if (error == null) {
                            Box(Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                        }
                    } else {
                        TrendChart(kind, t)
                    }
                }
            }
        }
    }
}

@Composable
private fun TrendChart(kind: String, t: CompareTrend) {
    val c = At.colors
    val labels = t.a.buckets.map { it.takeLast(5) }
    when (kind) {
        "trend" -> {
            Text(
                stringResource(
                    if (t.step ==
                        7
                    ) {
                        S.string.cmp_ch_by_week
                    } else {
                        S.string.cmp_ch_by_day
                    }
                ),
                style = At.type.bodySmall,
                color = c.textMuted
            )
            LineChart(labels, t.total.a.orEmpty(), t.total.b.orEmpty())
        }
        "people_days" -> {
            HeatGrid(t.people.map { it.name }, labels, { r, k -> t.people[r].a.getOrNull(k) })
            if (t.more) Text(stringResource(S.string.cmp_ch_first20), style = At.type.bodySmall, color = c.textMuted)
        }
        else -> {
            val cells = t.hours.associateBy { it.dow to it.hour }
            if (cells.isEmpty()) {
                Text(stringResource(S.string.rep_nothing), style = At.type.bodySmall, color = c.textMuted)
                return
            }
            val hours = (cells.keys.minOf { it.second }.coerceAtMost(9))..(cells.keys.maxOf { it.second }.coerceAtLeast(20))
            // Saturday first, as the week in Bangladesh (ISO: 6 = Saturday)
            val days = listOf(6, 7, 1, 2, 3, 4, 5)
            val names = stringResource(S.string.rep_week_short).split(",")
            HeatGrid(
                days.indices.map { names.getOrElse(it) { "" } },
                hours.map { "$it" },
                { r, k -> cells[days[r] to hours.first + k]?.n?.toDouble() }
            )
            Text(stringResource(S.string.cmp_ch_hours_note), style = At.type.bodySmall, color = c.textMuted)
        }
    }
}
