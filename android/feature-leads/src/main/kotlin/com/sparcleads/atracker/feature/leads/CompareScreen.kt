package com.sparcleads.atracker.feature.leads

import android.content.Intent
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
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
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
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.CompareConfig
import com.sparcleads.atracker.core.model.CompareGroup
import com.sparcleads.atracker.core.model.CompareMath
import com.sparcleads.atracker.core.model.ComparePeriod
import com.sparcleads.atracker.core.model.CompareResult
import com.sparcleads.atracker.core.model.CompareRow
import com.sparcleads.atracker.core.model.Csv
import com.sparcleads.atracker.core.model.Drill
import com.sparcleads.atracker.core.model.LookupItem
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.SavedReport
import com.sparcleads.atracker.core.model.Team
import com.sparcleads.atracker.core.model.TeamPerson
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.Segmented
import java.io.File
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonObject

@Composable
internal fun compareMetricName(key: String): String = stringResource(
    when (key) {
        "calls" -> S.string.cmp_m_calls
        "connected" -> S.string.cmp_m_connected
        "talk_sec" -> S.string.cmp_m_talk
        "avg_call_sec" -> S.string.cmp_m_avg_call
        "wa_calls" -> S.string.cmp_m_wa_calls
        "wa_messages" -> S.string.cmp_m_wa_messages
        "leads_added" -> S.string.cmp_m_leads_added
        "stage_moves" -> S.string.cmp_m_stage_moves
        "notes" -> S.string.cmp_m_notes
        "followups_done" -> S.string.cmp_m_followups
        "visits_done" -> S.string.cmp_m_visits
        "admitted" -> S.string.cmp_m_admitted
        "not_now" -> S.string.cmp_m_not_now
        "fees" -> S.string.cmp_m_fees
        "app_sec" -> S.string.cmp_m_app_time
        "active_days" -> S.string.cmp_m_active_days
        "calls_per_admission" -> S.string.cmp_m_calls_per_admission
        else -> S.string.cmp_m_response
    }
)

@Composable
private fun presetName(key: String): String = stringResource(
    when (key) {
        "today" -> S.string.cmp_p_today
        "yesterday" -> S.string.cmp_p_yesterday
        "thisweek" -> S.string.act_week
        "lastweek" -> S.string.cmp_p_last_week
        "thismonth" -> S.string.act_month
        "lastmonth" -> S.string.rep_last_month
        "thisquarter" -> S.string.cmp_p_this_quarter
        "lastquarter" -> S.string.cmp_p_last_quarter
        "thisyear" -> S.string.rep_this_year
        "lastyear" -> S.string.cmp_p_last_year
        "last7" -> S.string.cmp_p_last7
        "last30" -> S.string.rep_30_days
        "last90" -> S.string.cmp_p_last90
        "previous" -> S.string.cmp_p_previous
        else -> S.string.cmp_p_same_last_year
    }
)

/**
 * The comparative report (§4.8): people and groups, Period A and B, chosen activities; the summary strip, the table with
 * A / B / Δ% and ranks, the movers, drill-down, saved reports and CSV.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun CompareScreen(repo: LeadRepository, zone: ZoneId, prefillUser: String?, onOpenLead: (String) -> Unit, onBack: () -> Unit) {
    var cfg by remember { mutableStateOf(CompareConfig(people = listOfNotNull(prefillUser))) }
    var allowed by remember { mutableStateOf<Boolean?>(null) }
    var people by remember { mutableStateOf<List<TeamPerson>>(emptyList()) }
    var teams by remember { mutableStateOf<List<Team>>(emptyList()) }
    var pickingTeam by remember { mutableStateOf(false) }
    var lookups by remember { mutableStateOf<Lookups?>(null) }
    var branches by remember { mutableStateOf<List<LookupItem>>(emptyList()) }
    var filtering by remember { mutableStateOf(false) }
    var result by remember { mutableStateOf<CompareResult?>(null) }
    var running by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var view by rememberSaveable { mutableStateOf("total") }
    var picking by remember { mutableStateOf<String?>(null) } // "person" or "leader"
    var saving by remember { mutableStateOf(false) }
    var showSaved by remember { mutableStateOf(false) }
    var savedId by remember { mutableStateOf<String?>(null) }
    var savedName by remember { mutableStateOf("") }
    var drill by remember { mutableStateOf<Triple<CompareRow, String, ComparePeriod>?>(null) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    BackHandler(onBack = onBack)
    val today = LocalDate.now(zone)
    LaunchedEffect(Unit) {
        repo.canCompare().onSuccess { allowed = it }.onFailure { error = it.message }
        repo.teamActivity(today.toString(), today.toString()).onSuccess { people = it.people }
        repo.teams().onSuccess { teams = it.teams }
        repo.lookups().onSuccess { lookups = it }
        repo.branches().onSuccess { branches = it.filter { b -> b.isActive } }
    }
    val names = cfg.names + people.associate { it.userId to it.name }

    fun run() {
        running = true
        error = null
        scope.launch {
            repo.compareReport(cfg.request(today))
                .onSuccess {
                    result = it
                    view = if (it.unequal) "day" else "total"
                }
                .onFailure { error = it.message }
            running = false
        }
    }

    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.cmp_title), onBack = onBack) {
            IconButton(onClick = { showSaved = true }) { Icon(AtIcons.Bookmark, stringResource(S.string.cmp_saved)) }
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            if (allowed == false) {
                Banner(stringResource(S.string.cmp_no_access), c.warn, icon = AtIcons.TriangleAlert)
                return@Column
            }
            CapText(stringResource(S.string.cmp_people))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                cfg.people.forEach { id ->
                    FilterPill(names[id] ?: "—", selected = true, icon = AtIcons.X, onClick = { cfg = cfg.copy(people = cfg.people - id) })
                }
                cfg.groups.forEach { g ->
                    FilterPill(g.name, selected = true, icon = AtIcons.X, onClick = { cfg = cfg.copy(groups = cfg.groups - g) })
                }
                FilterPill(stringResource(S.string.cmp_add_person), selected = false, icon = AtIcons.Plus, onClick = { picking = "person" })
                val everyone = stringResource(S.string.cmp_everyone)
                if (cfg.groups.none { it.kind == "all" }) {
                    FilterPill(everyone, selected = false, icon = AtIcons.Users, onClick = {
                        cfg = cfg.copy(groups = cfg.groups + CompareGroup(everyone, "all"))
                    })
                }
                FilterPill(stringResource(S.string.cmp_add_team), selected = false, icon = AtIcons.Users, onClick = { picking = "leader" })
                if (teams.isNotEmpty()) {
                    FilterPill(stringResource(S.string.cmp_add_dept), selected = false, icon = AtIcons.Users, onClick = {
                        pickingTeam = true
                    })
                }
            }
            if (cfg.groups.any { it.kind == "team" }) {
                Segmented(
                    listOf("then" to stringResource(S.string.cmp_team_then), "current" to stringResource(S.string.cmp_team_now)),
                    selected = cfg.teamHistory,
                    onSelect = { cfg = cfg.copy(teamHistory = it) }
                )
            }
            CapText(stringResource(S.string.cmp_period_a))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                CompareMath.presets.forEach { k ->
                    FilterPill(presetName(k), selected = cfg.periodA == k, onClick = { cfg = cfg.copy(periodA = k) })
                }
            }
            CapText(stringResource(S.string.cmp_period_b))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                (listOf("previous", "sameyear") + CompareMath.presets).forEach { k ->
                    FilterPill(presetName(k), selected = cfg.periodB == k, onClick = { cfg = cfg.copy(periodB = k) })
                }
            }
            CapText(stringResource(S.string.cmp_activities))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                CompareMath.allMetrics.filter { it != "fees" || result?.money != false }.forEach { m ->
                    val on = m in cfg.metrics
                    FilterPill(compareMetricName(m), selected = on, onClick = {
                        cfg = cfg.copy(metrics = if (on) cfg.metrics - m else cfg.metrics + m)
                    })
                }
            }
            FilterPill(
                if (cfg.filterCount == 0) {
                    stringResource(S.string.cmp_filters)
                } else {
                    stringResource(S.string.cmp_filters_x, cfg.filterCount)
                },
                selected = cfg.filterCount > 0,
                icon = AtIcons.Filter,
                onClick = { filtering = true }
            )
            Button(
                onClick = { run() },
                enabled = !running && cfg.metrics.isNotEmpty() && (cfg.people.isNotEmpty() || cfg.groups.isNotEmpty()),
                modifier = Modifier.fillMaxWidth()
            ) { Text(stringResource(S.string.cmp_run)) }
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            if (running) {
                Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            }
            val r = result ?: return@Column
            if (r.hidden > 0) Banner(stringResource(S.string.cmp_hidden_x, r.hidden), c.info, icon = AtIcons.EyeOff)
            if (r.unfiltered.isNotEmpty()) {
                val names = r.unfiltered.map { compareMetricName(it) }
                Text(
                    stringResource(S.string.cmp_unfiltered_x, names.joinToString()),
                    style = At.type.bodySmall,
                    color = c.warn.fg
                )
            }
            Text(
                stringResource(S.string.cmp_periods, r.a.from, r.a.to, r.a.days, r.a.workDays, r.b.from, r.b.to, r.b.days, r.b.workDays),
                style = At.type.bodySmall,
                color = c.textMuted
            )
            Segmented(
                listOf(
                    "total" to stringResource(S.string.cmp_view_total),
                    "day" to stringResource(S.string.cmp_view_day),
                    "work" to stringResource(S.string.cmp_view_work)
                ),
                selected = view,
                onSelect = { view = it }
            )
            if (r.unequal) Text(stringResource(S.string.cmp_unequal), style = At.type.bodySmall, color = c.warn.fg)
            SummaryStrip(r, view)
            Movers(r)
            CompareTable(r, view) { row, m -> if (row.userId != null) drill = Triple(row, m, r.a) }
            Text(stringResource(S.string.cmp_tap_hint), style = At.type.bodySmall, color = c.textMuted)
            CompareCharts(repo, r, cfg.request(today))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(onClick = { saving = true }, modifier = Modifier.weight(1f)) { Text(stringResource(S.string.cmp_save)) }
                val labels = CompareMath.allMetrics.associateWith { compareMetricName(it) }
                Button(onClick = {
                    scope.launch {
                        val (header, rows) = CompareMath.csv(r) { labels[it] ?: it }
                        val file = withContext(Dispatchers.IO) {
                            val dir = File(context.cacheDir, "exports").apply { mkdirs() }
                            dir.listFiles()?.forEach { it.delete() }
                            File(dir, "compare-${r.a.from}-${r.b.from}.csv").apply { writeText(Csv.write(header, rows), Charsets.UTF_8) }
                        }
                        val uri = FileProvider.getUriForFile(context, context.packageName + ".files", file)
                        val send = Intent(Intent.ACTION_SEND).apply {
                            type = "text/csv"
                            putExtra(Intent.EXTRA_STREAM, uri)
                            putExtra(Intent.EXTRA_SUBJECT, file.name)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        context.startActivity(Intent.createChooser(send, context.getString(S.string.exp_share)))
                    }
                }, modifier = Modifier.weight(1f)) { Text(stringResource(S.string.cmp_export)) }
            }
        }
    }

    picking?.let { mode ->
        PeoplePicker(people, multi = mode == "person", chosen = cfg.people, onDismiss = { picking = null }) { picked ->
            cfg = if (mode == "person") {
                cfg.copy(people = picked, names = cfg.names + picked.associateWith { id -> names[id] ?: "—" })
            } else {
                val leader = picked.firstOrNull()
                if (leader == null) cfg else cfg.copy(groups = cfg.groups + CompareGroup("👥 " + (names[leader] ?: "—"), "leader", leader))
            }
            picking = null
        }
    }
    if (filtering) {
        val l = lookups
        AlertDialog(
            onDismissRequest = { filtering = false },
            title = { Text(stringResource(S.string.cmp_filters)) },
            text = {
                Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(stringResource(S.string.cmp_filters_hint), style = At.type.bodySmall, color = c.textMuted)
                    FilterSection(stringResource(S.string.cmp_f_course), l?.courses.orEmpty().filter { it.isActive }, cfg.courseIds) {
                        cfg = cfg.copy(courseIds = it)
                    }
                    FilterSection(stringResource(S.string.cmp_f_source), l?.sources.orEmpty().filter { it.isActive }, cfg.sourceIds) {
                        cfg = cfg.copy(sourceIds = it)
                    }
                    FilterSection(stringResource(S.string.cmp_f_branch), branches, cfg.branchIds) { cfg = cfg.copy(branchIds = it) }
                }
            },
            confirmButton = { TextButton(onClick = { filtering = false }) { Text(stringResource(S.string.cmp_done)) } },
            dismissButton = {
                TextButton(onClick = {
                    cfg = cfg.copy(courseIds = emptyList(), sourceIds = emptyList(), branchIds = emptyList())
                }) { Text(stringResource(S.string.cmp_f_clear)) }
            }
        )
    }
    if (pickingTeam) {
        AlertDialog(
            onDismissRequest = { pickingTeam = false },
            title = { Text(stringResource(S.string.cmp_add_dept)) },
            text = {
                Column(Modifier.verticalScroll(rememberScrollState())) {
                    teams.forEach { t ->
                        ListLine(t.name, t.leaderName, onClick = {
                            if (cfg.groups.none { it.teamId == t.id }) {
                                cfg = cfg.copy(groups = cfg.groups + CompareGroup(t.name, "team", teamId = t.id))
                            }
                            pickingTeam = false
                        })
                    }
                }
            },
            confirmButton = { TextButton(onClick = { pickingTeam = false }) { Text(stringResource(S.string.common_close)) } }
        )
    }
    if (saving) {
        SaveDialog(savedName, savedId != null, onDismiss = { saving = false }) { name, shared, asNew ->
            scope.launch {
                repo.saveReport(if (asNew) null else savedId, name, cfg.toJson(), shared)
                    .onSuccess {
                        savedId = it
                        savedName = name
                        saving = false
                    }
                    .onFailure { error = it.message }
            }
        }
    }
    if (showSaved) {
        SavedDialog(repo, onDismiss = { showSaved = false }) { s ->
            cfg = CompareConfig.fromJson(s.config)
            savedId = if (s.mine) s.id else null
            savedName = s.name
            showSaved = false
            run()
        }
    }
    drill?.let { (row, m, p) ->
        DrillDialog(repo, row, m, p, cfg.filters(), onDismiss = { drill = null }) {
            drill = null
            onOpenLead(it)
        }
    }
}

private fun arrow(a: Double?, b: Double?, lower: Boolean): Pair<String, Boolean?> {
    val pct = CompareMath.pct(a, b)
    val good = CompareMath.better(a, b, lower)
    val sign = when {
        a == null || b == null || a == b -> ""
        a > b -> "▲"
        else -> "▼"
    }
    return (if (pct == null) sign.ifEmpty { "—" } else "$sign${kotlin.math.abs(pct)}%") to good
}

@Composable
private fun SummaryStrip(r: CompareResult, view: String) {
    val c = At.colors
    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        r.metrics.forEach { m ->
            val a = CompareMath.scaled(m, r.total.a[m], view, r.a)
            val b = CompareMath.scaled(m, r.total.b[m], view, r.b)
            val (text, good) = arrow(a, b, m in r.lower)
            AtCard(Modifier.width(132.dp)) {
                Column(Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(compareMetricName(m), style = At.type.label, color = c.textMuted, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(CompareMath.show(m, a), style = At.type.number, color = c.text)
                    Text("B " + CompareMath.show(m, b), style = At.type.bodySmall, color = c.textMuted)
                    Text(
                        text,
                        style = At.type.label,
                        color = when (good) {
                            true -> c.ok.fg
                            false -> c.danger.fg
                            null -> c.textMuted
                        }
                    )
                }
            }
        }
    }
}

@Composable
private fun Movers(r: CompareResult) {
    if (r.up.isEmpty() && r.down.isEmpty()) return
    val c = At.colors
    val first = r.metrics.firstOrNull() ?: return
    AtCard(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            CapText(stringResource(S.string.cmp_summary_on, compareMetricName(first)))
            if (r.up.isNotEmpty()) {
                Text(
                    stringResource(S.string.cmp_up, r.up.joinToString { "${it.name} +${it.pct.toInt()}%" }),
                    style = At.type.body,
                    color = c.textBody
                )
            }
            if (r.down.isNotEmpty()) {
                Text(
                    stringResource(S.string.cmp_down, r.down.joinToString { "${it.name} ${it.pct.toInt()}%" }),
                    style = At.type.body,
                    color = c.textBody
                )
            }
        }
    }
}

@Composable
private fun CompareTable(r: CompareResult, view: String, onCell: (CompareRow, String) -> Unit) {
    val c = At.colors
    val cell = Modifier.width(58.dp)
    val total = CompareRow("total", "total", stringResource(S.string.cmp_total), a = r.total.a, b = r.total.b)
    AtCard(Modifier.fillMaxWidth()) {
        Row(Modifier.padding(vertical = 8.dp)) {
            // the names stay put while the numbers scroll sideways
            Column {
                Text("", style = At.type.label, modifier = Modifier.padding(start = 10.dp, bottom = 4.dp))
                Text("", style = At.type.label, modifier = Modifier.padding(start = 10.dp, bottom = 6.dp))
                (r.rows + total).forEach { row ->
                    Column(Modifier.width(118.dp).padding(start = 10.dp, top = 4.dp, bottom = 4.dp)) {
                        Text(row.name, style = At.type.label, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(
                            when {
                                row.isGroup -> stringResource(S.string.cmp_members_x, row.members)
                                row.overallA != null -> "#${row.overallA} " + (CompareMath.rankMove(row.overallA, row.overallB) ?: "")
                                else -> " "
                            },
                            style = At.type.bodySmall,
                            color = c.textMuted,
                            maxLines = 1
                        )
                    }
                }
            }
            Column(Modifier.horizontalScroll(rememberScrollState())) {
                Row(Modifier.padding(bottom = 4.dp)) {
                    r.metrics.forEach { m ->
                        Text(
                            compareMetricName(m),
                            style = At.type.label,
                            color = c.textMuted,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.width(58.dp * 3)
                        )
                    }
                }
                Row(Modifier.padding(bottom = 6.dp)) {
                    r.metrics.forEach { _ ->
                        listOf("A", "B", "Δ%").forEach { h ->
                            Text(h, style = At.type.bodySmall, color = c.textMuted, textAlign = TextAlign.End, modifier = cell)
                        }
                    }
                }
                (r.rows + total).forEach { row ->
                    Row(Modifier.padding(vertical = 4.dp)) {
                        r.metrics.forEach { m ->
                            val a = CompareMath.scaled(m, row.a[m], view, r.a)
                            val b = CompareMath.scaled(m, row.b[m], view, r.b)
                            val (text, good) = arrow(a, b, m in r.lower)
                            val rank = row.rankA?.get(m)
                            val avg = row.avgA?.get(m)?.let { CompareMath.show(m, CompareMath.scaled(m, it, view, r.a)) }
                            Column(cell.clickable(enabled = row.userId != null) { onCell(row, m) }) {
                                Text(
                                    CompareMath.show(m, a),
                                    style = At.type.label,
                                    color = c.text,
                                    textAlign = TextAlign.End,
                                    modifier = Modifier.fillMaxWidth()
                                )
                                Text(
                                    rank?.let { "#$it" } ?: avg?.let { "⌀$it" } ?: " ",
                                    style = At.type.bodySmall,
                                    color = c.textMuted,
                                    textAlign = TextAlign.End,
                                    modifier = Modifier.fillMaxWidth()
                                )
                            }
                            Text(
                                CompareMath.show(m, b),
                                style = At.type.bodySmall,
                                color = c.textMuted,
                                textAlign = TextAlign.End,
                                modifier = cell
                            )
                            Text(
                                text,
                                style = At.type.bodySmall,
                                textAlign = TextAlign.End,
                                color = when (good) {
                                    true -> c.ok.fg
                                    false -> c.danger.fg
                                    null -> c.textMuted
                                },
                                modifier = cell
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun PeoplePicker(
    people: List<TeamPerson>,
    multi: Boolean,
    chosen: List<String>,
    onDismiss: () -> Unit,
    onDone: (List<String>) -> Unit
) {
    var picked by remember { mutableStateOf(if (multi) chosen else emptyList()) }
    val c = At.colors
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(if (multi) S.string.cmp_add_person else S.string.cmp_pick_leader)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                if (people.isEmpty()) Text(stringResource(S.string.cmp_no_people), color = c.textMuted)
                people.forEach { p ->
                    val on = p.userId in picked
                    ListLine(
                        p.name,
                        p.role,
                        onClick = {
                            picked = when {
                                !multi -> listOf(p.userId)
                                on -> picked - p.userId
                                else -> picked + p.userId
                            }
                        }
                    ) { if (on) Icon(AtIcons.Check, null, tint = c.primary) }
                }
            }
        },
        confirmButton = { TextButton(onClick = { onDone(picked) }) { Text(stringResource(S.string.cmp_done)) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_close)) } }
    )
}

@Composable
internal fun SaveDialog(name0: String, existing: Boolean, onDismiss: () -> Unit, onSave: (String, Boolean, Boolean) -> Unit) {
    var name by remember { mutableStateOf(name0) }
    var shared by remember { mutableStateOf(false) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(S.string.cmp_save)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it.take(80) },
                    label = { Text(stringResource(S.string.cmp_name)) },
                    singleLine = true
                )
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(S.string.cmp_share), style = At.type.body, modifier = Modifier.weight(1f))
                    Switch(checked = shared, onCheckedChange = { shared = it })
                }
                Text(stringResource(S.string.cmp_relative_note), style = At.type.bodySmall, color = At.colors.textMuted)
            }
        },
        confirmButton = {
            Row {
                if (existing) {
                    TextButton(enabled = name.isNotBlank(), onClick = {
                        onSave(name, shared, true)
                    }) { Text(stringResource(S.string.cmp_save_new)) }
                }
                TextButton(enabled = name.isNotBlank(), onClick = {
                    onSave(name, shared, false)
                }) { Text(stringResource(S.string.cmp_save)) }
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_close)) } }
    )
}

@Composable
internal fun SavedDialog(repo: LeadRepository, onDismiss: () -> Unit, kind: String = "compare", onOpen: (SavedReport) -> Unit) {
    var list by remember { mutableStateOf<List<SavedReport>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(reload) { repo.savedReports().onSuccess { list = it.filter { s -> s.kind == kind } }.onFailure { error = it.message } }
    val c = At.colors
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(S.string.cmp_saved)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                error?.let { Text(it, color = c.danger.fg) }
                val l = list ?: return@Column
                if (l.isEmpty()) Text(stringResource(S.string.cmp_saved_none), color = c.textMuted)
                l.forEach { s ->
                    ListLine(
                        s.name,
                        if (s.shared) stringResource(S.string.cmp_shared) else null,
                        onClick = { onOpen(s) }
                    ) {
                        if (s.mine) {
                            IconButton(onClick = {
                                scope.launch { repo.deleteSavedReport(s.id).onSuccess { reload++ }.onFailure { error = it.message } }
                            }) { Icon(AtIcons.Trash2, stringResource(S.string.cmp_delete), tint = c.textMuted) }
                        }
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_close)) } }
    )
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun FilterSection(title: String, items: List<LookupItem>, chosen: List<String>, set: (List<String>) -> Unit) {
    if (items.isEmpty()) return
    CapText(title)
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        items.forEach { x ->
            val on = x.id in chosen
            FilterPill(x.displayName(), selected = on, onClick = { set(if (on) chosen - x.id else chosen + x.id) })
        }
    }
}

@Composable
private fun DrillDialog(
    repo: LeadRepository,
    row: CompareRow,
    metric: String,
    p: ComparePeriod,
    filters: JsonObject,
    onDismiss: () -> Unit,
    onLead: (String) -> Unit
) {
    var data by remember { mutableStateOf<Drill?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(row.userId, metric) {
        repo.compareDrilldown(row.userId ?: return@LaunchedEffect, metric, p.from, p.to, filters = filters).onSuccess {
            data = it
        }.onFailure {
            error =
                it.message
        }
    }
    val c = At.colors
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(row.name + " · " + compareMetricName(metric)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                error?.let { Text(it, color = c.danger.fg) }
                val d = data ?: return@Column
                Text(stringResource(S.string.cmp_records_x, d.count, p.from, p.to), style = At.type.bodySmall, color = c.textMuted)
                d.items.forEach { i ->
                    ListLine(
                        i.name,
                        listOfNotNull(
                            i.at?.take(16)?.replace('T', ' '),
                            i.detail?.takeIf { it.isNotBlank() },
                            i.amount?.let { "৳" + Math.round(it) }
                        ).joinToString(" · "),
                        onClick = { onLead(i.leadId) }
                    )
                }
                if (d.more) Text(stringResource(S.string.cmp_more), style = At.type.bodySmall, color = c.textMuted)
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_close)) } }
    )
}
