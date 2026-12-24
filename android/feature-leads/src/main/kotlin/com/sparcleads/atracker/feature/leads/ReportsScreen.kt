package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Switch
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ActivityText
import com.sparcleads.atracker.core.model.HeatCell
import com.sparcleads.atracker.core.model.LeadReport
import com.sparcleads.atracker.core.model.NamedCount
import com.sparcleads.atracker.core.model.ReportMath
import com.sparcleads.atracker.core.model.ReportsCfg
import com.sparcleads.atracker.core.model.RoleChoice
import com.sparcleads.atracker.core.model.Trend
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.SectionCard
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.core.ui.StatTile
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.TemporalAdjusters
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** This week (Saturday → today), This month, Last month, 30 days, This year (§4.2 5.3). */
internal fun reportPeriod(key: String, today: LocalDate): Pair<LocalDate, LocalDate> = when (key) {
    "today" -> today to today
    "yesterday" -> today.minusDays(1) to today.minusDays(1)
    "week" -> today.with(TemporalAdjusters.previousOrSame(DayOfWeek.SATURDAY)) to today
    "lastmonth" -> today.minusMonths(1).withDayOfMonth(1).let { it to it.with(TemporalAdjusters.lastDayOfMonth()) }
    "30" -> today.minusDays(29) to today
    "year" -> today.withDayOfYear(1) to today
    else -> today.withDayOfMonth(1) to today
}

/** The report parts that Settings → Reports can switch off, in screen order. */
internal val reportParts = listOf("summary", "pipeline", "visits", "sources", "team", "added", "lost", "heatmap")

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ReportsScreen(repo: LeadRepository, zone: ZoneId, onOpen: (String) -> Unit, onBack: () -> Unit) {
    var period by rememberSaveable { mutableStateOf("month") }
    var tab by rememberSaveable { mutableStateOf("overview") }
    var user by rememberSaveable { mutableStateOf<String?>(null) }
    var userName by rememberSaveable { mutableStateOf("") }
    var cfg by remember { mutableStateOf<ReportsCfg?>(null) }
    var report by remember { mutableStateOf<LeadReport?>(null) }
    var trend by remember { mutableStateOf<Trend?>(null) }
    var heat by remember { mutableStateOf<List<HeatCell>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var canCompare by remember { mutableStateOf(false) }
    BackHandler(onBack = onBack)
    val (from, to) = reportPeriod(period, LocalDate.now(zone))
    LaunchedEffect(Unit) {
        repo.reportsCfg().onSuccess { cfg = it }.onFailure { error = it.message }
        repo.canCompare().onSuccess { canCompare = it }
    }
    LaunchedEffect(from, to, user) {
        report = null
        trend = null
        heat = null
        error = null
        repo.leadReport(from.toString(), to.toString(), user).onSuccess { report = it }.onFailure { error = it.message }
        // the trend is limited to 200 days: a whole year shows its last 200
        val tFrom = if (to.toEpochDay() - from.toEpochDay() >= 200) to.minusDays(199) else from
        repo.dashboardTrend(tFrom.toString(), to.toString(), user).onSuccess { trend = it }
        repo.callHeatmap(from.toString(), to.toString(), user).onSuccess { heat = it }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.rep_title), onBack = onBack) {
            if (cfg?.canSee == true) {
                IconButton(onClick = { onOpen("builder") }) { Icon(AtIcons.SlidersHorizontal, stringResource(S.string.bld_title)) }
            }
            if (canCompare) {
                IconButton(onClick = { onOpen(if (user != null) "compare/$user" else "compare") }) {
                    Icon(AtIcons.ChartColumn, stringResource(S.string.cmp_compare))
                }
            }
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            if (cfg?.canSee == false) {
                Banner(stringResource(S.string.rep_no_access), c.warn, icon = AtIcons.TriangleAlert)
                return@Column
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(
                    "week" to S.string.act_week,
                    "month" to S.string.act_month,
                    "lastmonth" to S.string.rep_last_month,
                    "30" to S.string.rep_30_days,
                    "year" to S.string.rep_this_year
                ).forEach { (k, t) -> FilterPill(stringResource(t), selected = period == k, onClick = { period = k }) }
            }
            user?.let {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Pill(stringResource(S.string.rep_person_x, userName), c.info)
                    Text(
                        stringResource(S.string.rep_whole_team),
                        style = At.type.label,
                        color = c.primary,
                        modifier = Modifier.clickable { user = null }
                    )
                }
            }
            val teamView = cfg?.team == true
            Row(Modifier.horizontalScroll(rememberScrollState())) {
                Segmented(
                    listOfNotNull(
                        "overview" to stringResource(S.string.rep_tab_overview),
                        "funnel" to stringResource(S.string.rep_tab_funnel),
                        "sources" to stringResource(S.string.rep_tab_sources),
                        if (teamView) "team" to stringResource(S.string.rep_tab_team) else null,
                        "calls" to stringResource(S.string.rep_tab_calls)
                    ),
                    selected = tab,
                    onSelect = { tab = it }
                )
            }
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            val r = report
            val k = cfg ?: ReportsCfg(canSee = true)
            if (r == null) {
                if (error == null) {
                    Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                }
                return@Column
            }
            when (tab) {
                "funnel" -> FunnelTab(r, k)
                "sources" -> SourcesTab(r, k)
                "team" -> TeamTab(r, k) { id, name ->
                    user = id
                    userName = name
                    tab = "overview"
                }
                "calls" -> {
                    CallsTab(r, heat, k)
                    WaReportSection(repo, from.toString(), to.toString(), user, zone)
                }
                else -> OverviewTab(r, trend, k, onOpen)
            }
        }
    }
}

@Composable
private fun Kpi(value: String, label: String, now: Double, before: Double, modifier: Modifier) {
    val c = At.colors
    val d = ReportMath.deltaPct(now, before)
    StatTile(
        value,
        label + "\n" + when {
            d == null -> stringResource(S.string.rep_no_compare)
            d >= 0 -> "▲ $d%"
            else -> "▼ ${-d}%"
        },
        modifier,
        valueColor = if (d != null && d < 0) c.danger.fg else c.text
    )
}

@Composable
private fun OverviewTab(r: LeadReport, trend: Trend?, cfg: ReportsCfg, onOpen: (String) -> Unit) {
    val c = At.colors
    trend?.let { t ->
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Kpi(
                t.now.leads.toString(),
                stringResource(S.string.act_added),
                t.now.leads.toDouble(),
                t.before.leads.toDouble(),
                Modifier.weight(1f)
            )
            Kpi(
                t.now.admitted.toString(),
                stringResource(S.string.act_admitted),
                t.now.admitted.toDouble(),
                t.before.admitted.toDouble(),
                Modifier.weight(1f)
            )
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Kpi(
                t.now.connected.toString(),
                stringResource(S.string.rep_got_through),
                t.now.connected.toDouble(),
                t.before.connected.toDouble(),
                Modifier.weight(1f)
            )
            if (t.money) {
                Kpi(
                    ReportMath.shortTaka(t.now.fees ?: 0.0),
                    stringResource(S.string.rep_fees),
                    t.now.fees ?: 0.0,
                    t.before.fees ?: 0.0,
                    Modifier.weight(1f)
                )
            } else {
                Box(Modifier.weight(1f))
            }
        }
        DayByDay(t)
    }
    if (cfg.part("summary")) {
        val s = r.summary
        SectionCard(stringResource(S.string.rep_summary)) {
            Grid(
                listOf(
                    s.new.toString() to stringResource(S.string.rep_new_leads),
                    s.contacted.toString() to stringResource(S.string.rep_contacted),
                    s.admitted.toString() to stringResource(S.string.act_admitted),
                    "${s.conversion}%" to stringResource(S.string.rep_conversion),
                    s.notNow.toString() to stringResource(S.string.act_not_now),
                    (s.daysToAdmit?.toString() ?: "—") to stringResource(S.string.rep_days_to_admit)
                )
            )
            Text(
                stringResource(S.string.rep_conversion_hint, s.cohortAdmitted, s.new),
                style = At.type.bodySmall,
                color = c.textMuted
            )
        }
    }
    // the other reports already built
    RowGroup(
        rows = buildList {
            add { ListLine(title = stringResource(S.string.rep_open_whatsapp), sub = null, onClick = { onOpen("whatsapp") }) { Chev() } }
            add { ListLine(title = stringResource(S.string.trp_title), sub = null, onClick = { onOpen("templatereport") }) { Chev() } }
            if (cfg.money) {
                add {
                    ListLine(title = stringResource(S.string.rep_open_collection), sub = null, onClick = {
                        onOpen("collection")
                    }) { Chev() }
                }
            }
            add { ListLine(title = stringResource(S.string.rep_open_notnow), sub = null, onClick = { onOpen("notnow") }) { Chev() } }
            add { ListLine(title = stringResource(S.string.fbr_title), sub = null, onClick = { onOpen("feedbackreport") }) { Chev() } }
        }
    )
}

@Composable
private fun Chev() = Icon(AtIcons.ChevronRight, null, tint = At.colors.textMuted)

/** Day by day: leads & admitted / calls & got through / fees, as thin bars with the day's numbers on tap. */
@Composable
private fun DayByDay(t: Trend) {
    val c = At.colors
    var what by rememberSaveable { mutableStateOf("leads") }
    var picked by remember { mutableIntStateOf(-1) }
    SectionCard(stringResource(S.string.rep_day_by_day)) {
        Segmented(
            listOfNotNull(
                "leads" to stringResource(S.string.rep_leads_admitted),
                "calls" to stringResource(S.string.rep_calls_through),
                if (t.money) "fees" to stringResource(S.string.rep_fees) else null
            ),
            selected = what,
            onSelect = { what = it }
        )
        val values = t.days.map {
            when (what) {
                "calls" -> it.calls.toDouble() to it.connected.toDouble()
                "fees" -> (it.fees ?: 0.0).coerceAtLeast(0.0) to 0.0
                else -> it.leads.toDouble() to it.admitted.toDouble()
            }
        }
        val max = values.maxOfOrNull { it.first }?.takeIf { it > 0 } ?: 1.0
        Row(
            Modifier.fillMaxWidth().height(96.dp),
            horizontalArrangement = Arrangement.spacedBy(2.dp),
            verticalAlignment = Alignment.Bottom
        ) {
            values.forEachIndexed { i, (a, b) ->
                Box(
                    Modifier.weight(1f).fillMaxHeight().clickable { picked = i },
                    contentAlignment = Alignment.BottomCenter
                ) {
                    Box(
                        Modifier.fillMaxWidth().fillMaxHeight((a / max).toFloat().coerceAtLeast(0.02f))
                            .clip(AtShape.chip).background(if (picked == i) c.primary else c.primary.copy(alpha = 0.35f))
                    )
                    if (b > 0) {
                        Box(
                            Modifier.fillMaxWidth().fillMaxHeight((b / max).toFloat()).clip(AtShape.chip).background(c.ok.fg)
                        )
                    }
                }
            }
        }
        t.days.getOrNull(picked)?.let { d ->
            Text(
                d.day + " · " + when (what) {
                    "calls" -> stringResource(S.string.rep_day_calls, d.calls, d.connected)
                    "fees" -> ReportMath.shortTaka(d.fees ?: 0.0)
                    else -> stringResource(S.string.rep_day_leads, d.leads, d.admitted)
                },
                style = At.type.bodySmall,
                color = c.textMuted
            )
        } ?: Text(stringResource(S.string.rep_tap_a_day), style = At.type.bodySmall, color = c.textMuted)
    }
}

@Composable
private fun Grid(tiles: List<Pair<String, String>>) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        tiles.chunked(3).forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                row.forEach { (v, l) -> StatTile(v, l, Modifier.weight(1f)) }
                repeat(3 - row.size) { Box(Modifier.weight(1f)) }
            }
        }
    }
}

/** A labelled bar with the number next to it. */
@Composable
private fun Bar(label: String, value: Int, max: Int, extra: String? = null) {
    val c = At.colors
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Row {
            Text(label, style = At.type.body, modifier = Modifier.weight(1f))
            Text(value.toString() + (extra?.let { " · $it" } ?: ""), style = At.type.label, color = c.textMuted)
        }
        Box(Modifier.fillMaxWidth().height(8.dp).clip(AtShape.chip).background(c.outline)) {
            Box(Modifier.fillMaxHeight().fillMaxWidth(if (max == 0) 0f else value.toFloat() / max).clip(AtShape.chip).background(c.primary))
        }
    }
}

@Composable
private fun FunnelTab(r: LeadReport, cfg: ReportsCfg) {
    val c = At.colors
    if (cfg.part("pipeline")) {
        var all by rememberSaveable { mutableStateOf(true) }
        SectionCard(stringResource(S.string.rep_pipeline)) {
            Segmented(
                listOf("all" to stringResource(S.string.rep_all_leads), "period" to stringResource(S.string.rep_added_period)),
                selected = if (all) "all" else "period",
                onSelect = { all = it == "all" }
            )
            val rows = r.pipeline.map { localName(it.name, it.nameBn) to if (all) it.all else it.period }
            val max = rows.maxOfOrNull { it.second } ?: 0
            rows.forEach { (n, v) -> Bar(n, v, max) }
        }
    }
    if (cfg.part("visits")) {
        val v = r.visits
        SectionCard(stringResource(S.string.rep_visits)) {
            Grid(
                listOf(
                    v.visited.toString() to stringResource(S.string.rep_visited),
                    v.missed.toString() to stringResource(S.string.rep_didnt_come),
                    v.planned.toString() to stringResource(S.string.rep_planned)
                )
            )
            Text(
                stringResource(
                    S.string.rep_visit_share,
                    ReportMath.rate(v.visitedAdmitted, v.visited) ?: 0,
                    ReportMath.rate(v.notVisitedAdmitted, v.notVisited) ?: 0
                ),
                style = At.type.bodySmall,
                color = c.textMuted
            )
        }
    }
    if (cfg.part("lost")) {
        SectionCard(stringResource(S.string.rep_why_not_now)) {
            if (r.lostReasons.isEmpty()) Text(stringResource(S.string.rep_nothing), style = At.type.bodySmall, color = c.textMuted)
            val max = r.lostReasons.maxOfOrNull { it.count } ?: 0
            r.lostReasons.forEach { Bar(localName(it.name, it.nameBn), it.count, max) }
            if (r.lostFrom.isNotEmpty()) {
                CapText(stringResource(S.string.rep_left_from))
                val m2 = r.lostFrom.maxOf { it.count }
                r.lostFrom.forEach { Bar(localName(it.name, it.nameBn), it.count, m2) }
            }
        }
    }
}

@Composable
private fun SourceList(rows: List<NamedCount>) {
    val max = rows.maxOfOrNull { it.leads } ?: 0
    rows.forEach {
        Bar(
            localName(it.name, it.nameBn),
            it.leads,
            max,
            stringResource(S.string.rep_admitted_pct, it.admitted, ReportMath.rate(it.admitted, it.leads) ?: 0)
        )
    }
}

@Composable
private fun SourcesTab(r: LeadReport, cfg: ReportsCfg) {
    val c = At.colors
    if (cfg.part("sources")) {
        SectionCard(stringResource(S.string.rep_sources)) {
            if (r.sources.isEmpty()) Text(stringResource(S.string.rep_nothing), style = At.type.bodySmall, color = c.textMuted)
            SourceList(r.sources)
        }
        if (r.campaigns.isNotEmpty()) SectionCard(stringResource(S.string.rep_campaigns)) { SourceList(r.campaigns) }
    }
    if (cfg.part("added")) {
        SectionCard(stringResource(S.string.rep_added_by)) {
            if (r.addedBy.isEmpty()) Text(stringResource(S.string.rep_nothing), style = At.type.bodySmall, color = c.textMuted)
            val max = r.addedBy.maxOfOrNull { it.leads } ?: 0
            r.addedBy.forEach {
                Bar(it.name, it.leads, max, if (it.imported > 0) stringResource(S.string.rep_imported_x, it.imported) else null)
            }
        }
    }
}

@Composable
private fun TeamTab(r: LeadReport, cfg: ReportsCfg, onPerson: (String, String) -> Unit) {
    val c = At.colors
    val rows = r.team.orEmpty()
    if (!cfg.part("team") || rows.isEmpty()) {
        Text(stringResource(S.string.rep_nothing), style = At.type.bodySmall, color = c.textMuted)
        return
    }
    val days = r.summary.days.coerceAtLeast(1)
    rows.forEach { p ->
        AtCard(onClick = { onPerson(p.userId, p.name) }) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(p.name, style = At.type.name, modifier = Modifier.weight(1f))
                if (p.overdue > 0) Pill(stringResource(S.string.rep_overdue_x, p.overdue), c.danger, bold = false)
            }
            Text(
                listOf(
                    stringResource(S.string.rep_given_x, p.given),
                    "📞 ${p.calls} (${p.calls / days}/d)",
                    "⏱ " + ActivityText.duration(p.talkSec),
                    if (p.connected > 0) "⌀ " + ActivityText.duration(p.talkSec / p.connected) else null,
                    "🎓 ${p.admitted}"
                ).filterNotNull().joinToString(" · "),
                style = At.type.bodySmall,
                color = c.textMuted
            )
        }
    }
}

@Composable
private fun CallsTab(r: LeadReport, heat: List<HeatCell>?, cfg: ReportsCfg) {
    val c = At.colors
    val s = r.summary
    SectionCard(stringResource(S.string.rep_calls)) {
        Grid(
            listOf(
                s.calls.toString() to stringResource(S.string.act_calls),
                "${ReportMath.rate(s.connected, s.calls) ?: 0}%" to stringResource(S.string.act_answered),
                ActivityText.duration(s.talkSec) to stringResource(S.string.act_talk),
                (if (s.new > 0) "%.1f".format(s.calls.toDouble() / s.new) else "—") to stringResource(S.string.rep_calls_per_lead),
                (s.calls / s.days.coerceAtLeast(1)).toString() to stringResource(S.string.rep_calls_per_day),
                ActivityText.duration(s.avgCall) to stringResource(S.string.act_avg_call)
            )
        )
    }
    if (cfg.part("heatmap")) {
        SectionCard(stringResource(S.string.rep_best_time)) {
            val cells = heat.orEmpty().associateBy { it.dow to it.hour }
            if (cells.isEmpty()) {
                Text(stringResource(S.string.rep_nothing), style = At.type.bodySmall, color = c.textMuted)
                return@SectionCard
            }
            val hours = (cells.keys.minOf { it.second }.coerceAtMost(9))..(cells.keys.maxOf { it.second }.coerceAtLeast(20))
            // Saturday first, as the week in Bangladesh
            val days = listOf(6, 0, 1, 2, 3, 4, 5)
            val names = stringResource(S.string.rep_week_short).split(",")
            Row(Modifier.horizontalScroll(rememberScrollState())) {
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                        Box(Modifier.width(34.dp))
                        hours.forEach { h ->
                            Text("$h", style = At.type.caption, color = c.textMuted, modifier = Modifier.width(22.dp))
                        }
                    }
                    days.forEachIndexed { i, d ->
                        Row(horizontalArrangement = Arrangement.spacedBy(2.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text(names.getOrElse(i) { "" }, style = At.type.caption, color = c.textMuted, modifier = Modifier.width(34.dp))
                            hours.forEach { h ->
                                val x = cells[d to h]
                                val rate = x?.let { ReportMath.rate(it.connected, it.calls) }
                                Box(
                                    Modifier.size(22.dp).clip(AtShape.chip)
                                        .background(if (rate == null) c.outline else c.primary.copy(alpha = 0.15f + 0.85f * rate / 100f))
                                )
                            }
                        }
                    }
                }
            }
            Text(stringResource(S.string.rep_heat_hint), style = At.type.bodySmall, color = c.textMuted)
        }
    }
}

// ---------------------------------------------------------------- Settings → Reports (§4.2 5.4)

@Composable
fun ReportSettingsScreen(repo: LeadRepository, onBack: () -> Unit) {
    var cfg by remember { mutableStateOf<JsonObject?>(null) }
    var version by remember { mutableIntStateOf(0) }
    var roles by remember { mutableStateOf<List<RoleChoice>>(emptyList()) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    BackHandler(onBack = onBack)
    LaunchedEffect(Unit) {
        repo.settings().onSuccess { all ->
            val (v, ver) = all["reports"] ?: (JsonObject(emptyMap()) to 0)
            cfg = v
            version = ver
        }.onFailure { error = it.message }
        repo.roleChoices().onSuccess { roles = it }
    }
    val c = At.colors
    val pickRole = stringResource(S.string.rep_set_pick_role)
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.rep_settings_title), onBack = onBack)
        val a = cfg
        if (a == null) {
            error?.let { Banner(it, c.danger, Modifier.padding(16.dp), icon = AtIcons.TriangleAlert) }
                ?: Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Column
        }
        val who = (a["who"] as? JsonPrimitive)?.content ?: "everyone"
        val picked = (a["roles"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.content }.orEmpty()
        val parts = a["parts"] as? JsonObject ?: JsonObject(emptyMap())
        fun on(k: String, d: Boolean = true) = (a[k] as? JsonPrimitive)?.content?.toBooleanStrictOrNull() ?: d
        fun part(k: String) = (parts[k] as? JsonPrimitive)?.content?.toBooleanStrictOrNull() ?: true
        fun edit(k: String, v: JsonElement) {
            cfg = JsonObject(a + (k to v))
            saved = false
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            CapText(stringResource(S.string.rep_set_who))
            Segmented(
                listOf("everyone" to stringResource(S.string.rep_set_everyone), "roles" to stringResource(S.string.rep_set_roles)),
                selected = if (who == "people") "roles" else who,
                onSelect = { edit("who", JsonPrimitive(it)) }
            )
            Text(
                stringResource(if (who == "everyone") S.string.rep_set_everyone_d else S.string.rep_set_admins_always),
                style = At.type.bodySmall,
                color = c.textMuted
            )
            if (who != "everyone") {
                RowGroup(
                    rows = roles.filter { it.key != "admin" }.map { r ->
                        val key = r.key
                        @Composable {
                            ListLine(title = localName(r.name, r.nameBn), sub = null) {
                                Switch(checked = key in picked, onCheckedChange = { yes ->
                                    edit("roles", JsonArray((if (yes) picked + key else picked - key).map { JsonPrimitive(it) }))
                                    edit("who", JsonPrimitive("roles"))
                                })
                            }
                        }
                    }
                )
            }
            CapText(stringResource(S.string.rep_set_home))
            RowGroup(
                rows = listOf(
                    {
                        ListLine(title = stringResource(S.string.rep_set_home_card), sub = null) {
                            Switch(checked = on("home_card"), onCheckedChange = { edit("home_card", JsonPrimitive(it)) })
                        }
                    },
                    {
                        ListLine(title = stringResource(S.string.rep_set_weekly), sub = stringResource(S.string.rep_set_weekly_d)) {
                            Switch(checked = on("weekly"), onCheckedChange = { edit("weekly", JsonPrimitive(it)) })
                        }
                    }
                )
            )
            CapText(stringResource(S.string.rep_set_parts))
            val names = mapOf(
                "summary" to S.string.rep_summary,
                "pipeline" to S.string.rep_pipeline,
                "visits" to S.string.rep_visits,
                "sources" to S.string.rep_sources,
                "team" to S.string.rep_tab_team,
                "added" to S.string.rep_added_by,
                "lost" to S.string.rep_why_not_now,
                "heatmap" to S.string.rep_best_time
            )
            RowGroup(
                rows = reportParts.map { k ->
                    @Composable {
                        ListLine(title = stringResource(names.getValue(k)), sub = null) {
                            Switch(checked = part(k), onCheckedChange = { edit("parts", JsonObject(parts + (k to JsonPrimitive(it)))) })
                        }
                    }
                }
            )
            Text(stringResource(S.string.rep_set_team_note), style = At.type.bodySmall, color = c.textMuted)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            if (saved) Banner(stringResource(S.string.act_saved), c.ok, icon = AtIcons.Check)
            Button(enabled = !busy, onClick = {
                if (who != "everyone" && picked.isEmpty()) {
                    error = pickRole
                    return@Button
                }
                busy = true
                error = null
                scope.launch {
                    val body = buildJsonObject {
                        put("who", if (who == "people") "roles" else who)
                        put("roles", JsonArray(picked.map { JsonPrimitive(it) }))
                        put("home_card", on("home_card"))
                        put("weekly", on("weekly"))
                        put("parts", parts)
                    }
                    repo.setSetting("reports", body, version).onSuccess {
                        saved = true
                        version += 1
                    }.onFailure { error = it.message }
                    busy = false
                }
            }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.common_save)) }
        }
    }
}
