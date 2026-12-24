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
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.BuilderConfig
import com.sparcleads.atracker.core.model.BuilderResult
import com.sparcleads.atracker.core.model.BuilderRow
import com.sparcleads.atracker.core.model.BuilderSpec
import com.sparcleads.atracker.core.model.LookupItem
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.ReportsCfg
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BarRows
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.Donut
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.FunnelBars
import com.sparcleads.atracker.core.ui.HeatGrid
import com.sparcleads.atracker.core.ui.LineChart
import java.time.LocalDate
import java.time.ZoneId
import kotlin.math.abs
import kotlinx.coroutines.launch

@Composable
private fun builderSourceName(key: String): String = stringResource(
    when (key) {
        "admissions" -> S.string.bld_src_admissions
        "payments" -> S.string.bld_src_payments
        "calls" -> S.string.bld_src_calls
        "followups" -> S.string.bld_src_followups
        else -> S.string.bld_src_leads
    }
)

@Composable
internal fun builderMeasureName(source: String, key: String): String = stringResource(
    when (key) {
        "rate" -> when (source) {
            "calls" -> S.string.bld_m_rate_calls
            "followups" -> S.string.bld_m_rate_followups
            else -> S.string.bld_m_rate_leads
        }
        "sum" -> if (source == "calls") S.string.bld_m_sum_calls else S.string.bld_m_sum_money
        "avg" -> if (source == "calls") S.string.bld_m_avg_calls else S.string.bld_m_avg_money
        "median_days" -> S.string.bld_m_median_days
        "avg_days" -> if (source == "followups") S.string.bld_m_avg_days_late else S.string.bld_m_avg_days
        else -> S.string.bld_m_count
    }
)

/** A grouping's name; own fields (D262) by their name in [fields]. */
@Composable
private fun builderDimName(source: String, key: String, fields: Map<String, String> = emptyMap()): String = fields[key] ?: stringResource(
    when (key) {
        "stage" -> S.string.bld_d_stage
        "course" -> S.string.bld_d_course
        "source" -> S.string.bld_d_source
        "campaign" -> S.string.bld_d_campaign
        "branch" -> S.string.bld_d_branch
        "department" -> S.string.bld_d_department
        "person" -> S.string.bld_d_person
        "detail" -> when (source) {
            "calls" -> S.string.bld_d_outcome
            "payments" -> S.string.bld_d_method
            else -> S.string.bld_d_status
        }
        "day" -> S.string.bld_d_day
        "week" -> S.string.bld_d_week
        "month" -> S.string.bld_d_month
        "weekday" -> S.string.bld_d_weekday
        else -> S.string.bld_d_hour
    }
)

/** What a key reads as: a list name from the server, or the key itself for times and outcomes. */
@Composable
internal fun builderKeyName(dim: String?, key: String?, label: com.sparcleads.atracker.core.model.BuilderLabel?): String {
    val bangla = LocalConfiguration.current.locales[0].language == "bn"
    if (key == null) return "—"
    if (dim == "weekday") {
        val names = stringResource(S.string.bld_weekdays).split(",")
        return names.getOrNull((key.toIntOrNull() ?: 1) - 1) ?: key
    }
    if (dim == "hour") return "$key:00"
    return label?.display(bangla) ?: key
}

internal fun builderValue(v: Double?, measure: String): String = when {
    v == null -> "—"
    measure == "rate" -> "%.1f%%".format(v)
    measure in setOf("median_days", "avg_days") -> "%.1f".format(v)
    v == Math.floor(v) && abs(v) < 1e15 -> "%,d".format(v.toLong())
    else -> "%,.2f".format(v)
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun BuilderScreen(repo: LeadRepository, zone: ZoneId, openReportId: String? = null, onBack: () -> Unit) {
    var cfg by remember { mutableStateOf(BuilderConfig()) }
    var rcfg by remember { mutableStateOf<ReportsCfg?>(null) }
    var lookups by remember { mutableStateOf<Lookups?>(null) }
    var branches by remember { mutableStateOf<List<LookupItem>>(emptyList()) }
    // departments (D296), only when the structure has them switched on
    var departments by remember { mutableStateOf<List<LookupItem>>(emptyList()) }
    // events the person may see (D366); none when events are off
    var events by remember { mutableStateOf<List<LookupItem>>(emptyList()) }
    var result by remember { mutableStateOf<BuilderResult?>(null) }
    var running by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var filtering by remember { mutableStateOf(false) }
    var saving by remember { mutableStateOf(false) }
    var showSaved by remember { mutableStateOf(false) }
    var exporting by remember { mutableStateOf(false) }
    var scheduling by remember { mutableStateOf(false) }
    var savedId by remember { mutableStateOf<String?>(null) }
    var savedName by remember { mutableStateOf("") }
    var fields by remember { mutableStateOf<List<com.sparcleads.atracker.core.model.BuilderField>>(emptyList()) }
    val scope = rememberCoroutineScope()
    BackHandler(onBack = onBack)
    LaunchedEffect(Unit) {
        repo.reportsCfg().onSuccess { rcfg = it }.onFailure { error = it.message }
        repo.builderFields().onSuccess { fields = it }
        repo.lookups().onSuccess { lookups = it }
        repo.branches().onSuccess { branches = it.filter { b -> b.isActive } }
        repo.events("all").onSuccess { l -> events = l.sortedByDescending { it.startAt }.map { LookupItem(it.id, it.name) } }
        repo.structure().onSuccess { st ->
            departments = if (st.settings.useDepartments) {
                st.departments.filter { it.active && st.worksIn(it.branchId) }.map { d ->
                    LookupItem(
                        d.id,
                        d.branchId?.let { b -> st.branches.firstOrNull { it.id == b }?.name }?.let { "${d.name} · $it" } ?: d.name
                    )
                }
            } else {
                emptyList()
            }
        }
    }

    fun run() {
        val (from, to) = reportPeriod(cfg.period, LocalDate.now(zone))
        running = true
        error = null
        scope.launch {
            repo.builderReport(cfg.request(from.toString(), to.toString()))
                .onSuccess { result = it }
                .onFailure { error = it.message }
            running = false
        }
    }

    LaunchedEffect(openReportId) {
        val id = openReportId ?: return@LaunchedEffect
        repo.savedReports().onSuccess { list ->
            list.firstOrNull { it.id == id && it.kind == "builder" }?.let { s ->
                cfg = BuilderConfig.fromJson(s.config)
                savedId = if (s.mine) s.id else null
                savedName = s.name
                run()
            }
        }.onFailure { error = it.message }
    }

    val c = At.colors
    val bn = LocalConfiguration.current.locales[0].language == "bn"
    // own fields that fit the source come after the usual groupings (D262)
    val fieldNames = fields.associate { it.dim to it.label(bn) }
    val dims =
        BuilderSpec.shownDims(cfg.source, departments.isNotEmpty() || "department" in cfg.groupBy) +
            fields.filter { BuilderSpec.fieldFits(it.dim, cfg.source) }.map { it.dim }
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.bld_title), onBack = onBack) {
            if (savedId != null) {
                IconButton(onClick = { scheduling = true }) { Icon(AtIcons.Bell, stringResource(S.string.bld_schedule)) }
            }
            IconButton(onClick = { showSaved = true }) { Icon(AtIcons.Bookmark, stringResource(S.string.cmp_saved)) }
            IconButton(onClick = { saving = true }) { Icon(AtIcons.Save, stringResource(S.string.cmp_save)) }
            if (result != null) {
                IconButton(onClick = { exporting = true }) { Icon(AtIcons.Download, stringResource(S.string.rpx_title)) }
            }
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            if (rcfg?.canSee == false) {
                Banner(stringResource(S.string.rep_no_access), c.warn, icon = AtIcons.TriangleAlert)
                return@Column
            }
            CapText(stringResource(S.string.bld_source))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                BuilderSpec.sources.filter { it != "payments" || rcfg?.money == true }.forEach { s ->
                    FilterPill(builderSourceName(s), selected = cfg.source == s, onClick = {
                        cfg = cfg.withSource(s)
                        result = null
                    })
                }
            }
            CapText(stringResource(S.string.bld_measure))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                BuilderSpec.measures(cfg.source).forEach { m ->
                    FilterPill(builderMeasureName(cfg.source, m), selected = cfg.measure == m, onClick = { cfg = cfg.copy(measure = m) })
                }
            }
            CapText(stringResource(S.string.bld_group))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                FilterPill(stringResource(S.string.bld_none), selected = cfg.groupBy.isEmpty(), onClick = {
                    cfg = cfg.copy(groupBy = emptyList())
                })
                dims.forEach { d ->
                    FilterPill(builderDimName(cfg.source, d, fieldNames), selected = cfg.groupBy.firstOrNull() == d, onClick = {
                        cfg = cfg.copy(groupBy = listOf(d) + cfg.groupBy.drop(1).filter { it != d })
                    })
                }
            }
            if (cfg.groupBy.isNotEmpty()) {
                CapText(stringResource(S.string.bld_then))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    FilterPill(stringResource(S.string.bld_none), selected = cfg.groupBy.size < 2, onClick = {
                        cfg = cfg.copy(groupBy = cfg.groupBy.take(1))
                    })
                    dims.filter { it != cfg.groupBy.first() }.forEach { d ->
                        FilterPill(builderDimName(cfg.source, d, fieldNames), selected = cfg.groupBy.getOrNull(1) == d, onClick = {
                            cfg = cfg.copy(groupBy = listOf(cfg.groupBy.first(), d))
                        })
                    }
                }
            }
            CapText(stringResource(S.string.bld_period))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(
                    "today" to S.string.bld_today,
                    "week" to S.string.act_week,
                    "month" to S.string.act_month,
                    "lastmonth" to S.string.rep_last_month,
                    "30" to S.string.rep_30_days,
                    "year" to S.string.rep_this_year
                ).forEach { (k, t) -> FilterPill(stringResource(t), selected = cfg.period == k, onClick = { cfg = cfg.copy(period = k) }) }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(S.string.bld_prev_year), style = At.type.body, modifier = Modifier.weight(1f))
                Switch(checked = cfg.prevYear, onCheckedChange = { cfg = cfg.copy(prevYear = it) })
            }
            FilterPill(
                if (cfg.filterCount > 0) stringResource(S.string.bld_filters_x, cfg.filterCount) else stringResource(S.string.bld_filters),
                selected = cfg.filterCount > 0,
                icon = AtIcons.Filter,
                onClick = { filtering = true }
            )
            Button(onClick = { run() }, enabled = !running, modifier = Modifier.fillMaxWidth()) {
                Text(stringResource(S.string.bld_run))
            }
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            if (running) {
                Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            }
            result?.let { r ->
                // a many-choice grouping can put one record under several rows (D269)
                fields.firstOrNull { it.many && it.dim in r.groupBy }?.let { m ->
                    Text(stringResource(S.string.bld_many_note, m.label(bn)), style = At.type.caption, color = c.textMuted)
                }
                BuilderTable(r, cfg.chart) { ch -> cfg = cfg.copy(chart = ch) }
            }
        }
    }
    if (filtering) {
        AlertDialog(
            onDismissRequest = { filtering = false },
            title = { Text(stringResource(S.string.bld_filters)) },
            text = {
                Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    val l = lookups
                    FilterSection(stringResource(S.string.bld_d_course), l?.courses.orEmpty(), cfg.courseIds) {
                        cfg = cfg.copy(courseIds = it)
                    }
                    FilterSection(stringResource(S.string.bld_d_source), l?.sources.orEmpty(), cfg.sourceIds) {
                        cfg = cfg.copy(sourceIds = it)
                    }
                    FilterSection(stringResource(S.string.bld_d_branch), branches, cfg.branchIds) { cfg = cfg.copy(branchIds = it) }
                    if (departments.isNotEmpty()) {
                        FilterSection(stringResource(S.string.bld_d_department), departments, cfg.departmentIds) {
                            cfg = cfg.copy(departmentIds = it)
                        }
                    }
                    FilterSection(
                        stringResource(S.string.bld_d_stage),
                        l?.stages.orEmpty().filter { it.isActive }.map { LookupItem(it.id, it.name, it.nameBn) },
                        cfg.stageIds
                    ) { cfg = cfg.copy(stageIds = it) }
                    val hidden = stringResource(S.string.bld_event_hidden)
                    FilterSection(
                        stringResource(S.string.bld_event),
                        events + cfg.eventIds.filter { id -> events.none { it.id == id } }.map { LookupItem(it, hidden) },
                        cfg.eventIds
                    ) { cfg = cfg.copy(eventIds = it) }
                    // own choice, many-choice and yes/no fields that fit the source (D269)
                    val own = fields.filter { BuilderSpec.fieldFits(it.dim, cfg.source) }
                    if (own.isNotEmpty()) {
                        Text(stringResource(S.string.bld_own_fields), style = At.type.label, color = c.textMuted)
                    }
                    val yes = stringResource(S.string.bld_yes)
                    val no = stringResource(S.string.bld_no)
                    own.forEach { fd ->
                        val items = if (fd.type == "yes_no") {
                            listOf(LookupItem("true", yes, yes), LookupItem("false", no, no))
                        } else {
                            fd.options.map { o -> LookupItem(o.key, o.label(false), o.label(true)) }
                        }
                        FilterSection(fd.label(bn), items, cfg.fieldFilters[fd.dim].orEmpty()) { picked ->
                            cfg = cfg.copy(
                                fieldFilters = if (picked.isEmpty()) cfg.fieldFilters - fd.dim else cfg.fieldFilters + (fd.dim to picked)
                            )
                        }
                    }
                }
            },
            confirmButton = { TextButton(onClick = { filtering = false }) { Text(stringResource(S.string.common_close)) } }
        )
    }
    if (saving) {
        SaveDialog(savedName, savedId != null, onDismiss = { saving = false }) { name, shared, asNew ->
            scope.launch {
                repo.builderSave(if (asNew) null else savedId, name, cfg.toJson(), shared)
                    .onSuccess {
                        savedId = it
                        savedName = name
                        saving = false
                    }
                    .onFailure { error = it.message }
            }
        }
    }
    savedId?.takeIf { scheduling }?.let { id ->
        ScheduleDialog(repo, id, savedName, onDismiss = { scheduling = false })
    }
    result?.takeIf { exporting }?.let { r ->
        val context = LocalContext.current
        val table = builderTable(r, savedName.ifBlank { stringResource(S.string.bld_title) }, fieldNames)
        ExportDialog(onDismiss = { exporting = false }) { format ->
            exporting = false
            scope.launch { ReportExport.share(context, table, "report-${r.source}-${r.from}", format) }
        }
    }
    if (showSaved) {
        SavedDialog(repo, onDismiss = { showSaved = false }, kind = "builder") { s ->
            cfg = BuilderConfig.fromJson(s.config)
            savedId = if (s.mine) s.id else null
            savedName = s.name
            showSaved = false
            run()
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun BuilderTable(r: BuilderResult, chart: String, onChart: (String) -> Unit) {
    val c = At.colors
    val d1 = r.groupBy.getOrNull(0)
    val d2 = r.groupBy.getOrNull(1)
    AtCard {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(stringResource(S.string.bld_total), style = At.type.label, color = c.textMuted)
            Text(builderValue(r.total.v, r.measure), style = At.type.title)
            Text(stringResource(S.string.bld_records_x, r.total.n), style = At.type.bodySmall, color = c.textMuted)
            if (r.prevYear) {
                Text(
                    stringResource(S.string.bld_prev_x, builderValue(r.total.pv, r.measure), r.total.pn ?: 0),
                    style = At.type.bodySmall,
                    color = c.textMuted
                )
            }
        }
    }
    if (d1 == null) return
    if (r.rows.isEmpty()) {
        Text(stringResource(S.string.bld_empty), color = c.textMuted)
        return
    }
    if (r.truncated) Banner(stringResource(S.string.bld_truncated), c.info, icon = AtIcons.Info)
    val charts = BuilderSpec.charts(r.groupBy)
    val shown = if (chart in charts) chart else "table"
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        charts.forEach { ch -> FilterPill(builderChartName(ch), selected = shown == ch, onClick = { onChart(ch) }) }
    }
    val fmt: (Double?) -> String = { builderValue(it, r.measure) }
    val names = r.rows.map { builderKeyName(d1, it.k1, it.l1) }
    if (r.prevYear && shown != "table") {
        Text(stringResource(S.string.bld_chart_legend), style = At.type.bodySmall, color = c.textMuted)
    }
    AtCard {
        when (shown) {
            "bar" -> BarRows(r.rows.mapIndexed { i, x -> Triple(names[i], x.v, x.pv) }, showB = r.prevYear, format = fmt)
            "line" -> LineChart(names, r.rows.map { it.v }, if (r.prevYear) r.rows.map { it.pv } else null, format = fmt)
            "pie" -> Donut(r.rows.mapIndexed { i, x -> names[i] to (x.v ?: 0.0) }, stringResource(S.string.bld_other), format = fmt)
            "funnel" -> FunnelBars(r.rows.mapIndexed { i, x -> names[i] to (x.v ?: 0.0) }, format = fmt)
            "heatmap" -> {
                val rowKeys = r.rows.map { it.k1 }.distinct()
                val colKeys = r.rows.map { it.k2 }.distinct().let { k -> if (d2 in BuilderSpec.timeDims) k.sortedBy { it } else k }
                val cells = r.rows.associateBy { it.k1 to it.k2 }
                val rowNames = rowKeys.map { k -> builderKeyName(d1, k, r.rows.first { it.k1 == k }.l1) }
                val colNames = colKeys.map { k -> builderKeyName(d2, k, r.rows.first { it.k2 == k }.l2) }
                HeatGrid(rowNames, colNames, { ri, ci -> cells[rowKeys[ri] to colKeys[ci]]?.v }, format = fmt)
            }
            else -> {
                val max = r.rows.maxOf { abs(it.v ?: 0.0) }.takeIf { it > 0 } ?: 1.0
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    r.rows.forEach { row -> BuilderLine(row, d1, d2, r.measure, r.prevYear, max) }
                }
            }
        }
    }
}

/** The result as a table: the group names, the measure, the records, and the year before when asked. */
@Composable
private fun builderTable(r: BuilderResult, title: String, fields: Map<String, String>): ReportTable {
    val d1 = r.groupBy.getOrNull(0)
    val d2 = r.groupBy.getOrNull(1)
    val measure = builderMeasureName(r.source, r.measure)
    val records = stringResource(S.string.bld_records)
    val before = stringResource(S.string.bld_year_before)
    val header =
        listOfNotNull(
            d1?.let {
                builderDimName(r.source, it, fields)
            },
            d2?.let { builderDimName(r.source, it, fields) },
            measure,
            records
        ) +
            (if (r.prevYear) listOf("$measure · $before", "$records · $before") else emptyList())
    fun tail(v: Double?, n: Int?, pv: Double?, pn: Int?): List<Any?> =
        listOf<Any?>(v, n) + (if (r.prevYear) listOf(pv, pn) else emptyList())
    val rows = r.rows.map { x ->
        listOfNotNull<Any>(
            d1?.let { builderKeyName(it, x.k1, x.l1) },
            d2?.let { builderKeyName(it, x.k2, x.l2) }
        ) + tail(x.v, x.n, x.pv, x.pn)
    }
    val totalLabel = stringResource(S.string.bld_total)
    val total: List<Any?> = when {
        d1 == null -> emptyList()
        d2 == null -> listOf(totalLabel)
        else -> listOf(totalLabel, "")
    } + tail(r.total.v, r.total.n, r.total.pv, r.total.pn)
    val sub = builderSourceName(r.source) + " · " + r.from + " – " + r.to +
        (if (r.prevYear) " · " + stringResource(S.string.bld_prev_year) else "")
    return ReportTable(title, sub, header, rows + listOf(total))
}

@Composable
private fun builderChartName(key: String): String = stringResource(
    when (key) {
        "bar" -> S.string.bld_c_bar
        "line" -> S.string.bld_c_line
        "pie" -> S.string.bld_c_pie
        "funnel" -> S.string.bld_c_funnel
        "heatmap" -> S.string.bld_c_heatmap
        else -> S.string.bld_c_table
    }
)

@Composable
private fun BuilderLine(row: BuilderRow, d1: String, d2: String?, measure: String, prev: Boolean, max: Double) {
    val c = At.colors
    Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(builderKeyName(d1, row.k1, row.l1), style = At.type.body)
                if (d2 != null) Text(builderKeyName(d2, row.k2, row.l2), style = At.type.bodySmall, color = c.textMuted)
            }
            Column(horizontalAlignment = Alignment.End) {
                Text(builderValue(row.v, measure), style = At.type.label)
                if (prev) Text(builderValue(row.pv, measure), style = At.type.bodySmall, color = c.textMuted)
            }
        }
        val frac = (abs(row.v ?: 0.0) / max).toFloat().coerceIn(0f, 1f)
        Box(Modifier.fillMaxWidth().height(6.dp).clip(RoundedCornerShape(3.dp)).background(c.divider)) {
            Box(Modifier.fillMaxWidth(frac).height(6.dp).clip(RoundedCornerShape(3.dp)).background(c.primary))
        }
    }
}
