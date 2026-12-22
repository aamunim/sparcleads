package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.EventCompare
import com.sparcleads.atracker.core.model.EventCompareRow
import com.sparcleads.atracker.core.model.EventMeasure
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BarRows
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.RowGroup
import java.time.ZoneId

// Events side by side (§6.5.6, D320).

private fun measureLabel(m: EventMeasure): Int = when (m) {
    EventMeasure.LEADS -> S.string.ev_cmp_leads
    EventMeasure.ADMITTED -> S.string.ev_admitted
    EventMeasure.RATE -> S.string.ev_cmp_rate
    EventMeasure.COST_PER_LEAD -> S.string.ev_cmp_cpl
    EventMeasure.COST_PER_ADMISSION -> S.string.ev_cmp_cpa
}

internal fun measureText(m: EventMeasure, v: Double?): String = when {
    v == null -> "—"
    m.money -> taka(v)
    m == EventMeasure.RATE -> "%.0f%%".format(java.util.Locale.ENGLISH, v)
    else -> v.toInt().toString()
}

@Composable
fun EventCompareScreen(repo: LeadRepository, zone: ZoneId, onOpen: (String) -> Unit, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    var year by remember { mutableStateOf<Int?>(null) }
    var data by remember { mutableStateOf<EventCompare?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(year) {
        error = null
        repo.eventsCompare(year).onSuccess { data = it }.onFailure { error = it.message }
    }
    AtScreen(stringResource(S.string.ev_cmp_title), onBack = onBack) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            error?.let { Banner(it, At.colors.danger, icon = AtIcons.TriangleAlert) }
            val d = data
            if (d == null) {
                if (error == null) Loading()
            } else {
                EventCompareBody(d, year, zone, onYear = { year = it }, onOpen = onOpen)
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun EventCompareBody(d: EventCompare, year: Int?, zone: ZoneId, onYear: (Int?) -> Unit, onOpen: (String) -> Unit) {
    var sort by remember { mutableStateOf(EventMeasure.LEADS) }
    if (d.years.size > 1) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            FilterPill(stringResource(S.string.ev_tab_all), selected = year == null, onClick = { onYear(null) })
            d.years.forEach { y -> FilterPill(y.toString(), selected = year == y, onClick = { onYear(y) }) }
        }
    }
    if (d.rows.isEmpty()) {
        EmptyState(stringResource(S.string.ev_empty), icon = AtIcons.CalendarDays)
        return
    }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        EventMeasure.entries.forEach { m -> FilterPill(stringResource(measureLabel(m)), selected = sort == m, onClick = { sort = m }) }
    }
    val rows = sort.sort(d.rows)
    AtCard(Modifier.fillMaxWidth()) {
        BarRows(rows.map { Triple(it.name, sort.of(it), null) }, format = { measureText(sort, it) })
    }
    if (sort.lowIsGood) Text(stringResource(S.string.ev_cmp_low), style = At.type.bodySmall, color = At.colors.textMuted)
    RowGroup(rows = rows.map<_, @Composable () -> Unit> { r -> { CompareLine(r, zone, onOpen) } })
}

@Composable
private fun CompareLine(r: EventCompareRow, zone: ZoneId, onOpen: (String) -> Unit) {
    ListLine(
        title = r.name,
        sub = listOfNotNull(
            LeadTime.dayTime(r.startAt, zone),
            stringResource(S.string.ev_r_leads_x, r.total, r.new, r.metAgain, r.qr),
            stringResource(S.string.ev_cmp_funnel_x, r.contacted, r.admitted),
            if (r.cost > 0) stringResource(S.string.ev_r_cost_x, taka(r.cost)) else null
        ).joinToString(" · "),
        onClick = { onOpen(r.id) }
    )
}
