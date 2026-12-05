package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.SupFinding
import com.sparcleads.atracker.core.model.SupHome
import com.sparcleads.atracker.core.model.SupPerson
import com.sparcleads.atracker.core.model.SupTask
import com.sparcleads.atracker.core.model.SupText
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.Segmented
import java.time.ZoneId
import kotlinx.coroutines.launch

/** A finding in words, from its rule and numbers. */
@Composable
internal fun findingTitle(f: SupFinding): String {
    val name = f.text("name") ?: f.leads.firstOrNull()?.name ?: ""
    return SupText.icon(f.rule) + " " + when (f.rule) {
        "new_lead" -> stringResource(S.string.sup_r_new_lead, name)
        "followup_late" -> stringResource(S.string.sup_r_followup_late, name)
        "hot_idle" -> stringResource(S.string.sup_r_hot_idle, name, f.num("days"))
        "stuck" -> stringResource(S.string.sup_r_stuck, f.num("count"), f.num("days"))
        "no_note" -> stringResource(S.string.sup_r_no_note, f.num("count"))
        "promise" -> stringResource(S.string.sup_r_promise, name, f.text("text") ?: "")
        "interest_down" -> stringResource(S.string.sup_r_interest_down, f.num("count"))
        "thin_notes" -> stringResource(S.string.sup_r_thin_notes, f.num("count"), f.num("total"))
        "fee_due" -> stringResource(S.string.sup_r_fee_due, name, f.num("due"))
        "no_calls" -> stringResource(S.string.sup_r_no_calls, SupText.hour(f.num("hour").toIntOrNull() ?: 12))
        "short_calls" -> stringResource(S.string.sup_r_short_calls, f.num("count"), f.num("seconds"))
        "not_now_high" -> stringResource(S.string.sup_r_not_now_high, f.num("count"), f.num("team_avg"))
        "workload" -> stringResource(S.string.sup_r_workload, f.num("count"), f.num("median"))
        "unassigned" -> stringResource(S.string.sup_r_unassigned, f.num("count"), f.num("hours"))
        "discount_wait" -> stringResource(S.string.sup_r_discount_wait, f.num("count"), f.num("days"))
        "bank_return" -> stringResource(S.string.sup_r_bank_return, f.num("count"), f.num("days"))
        "bank_pull" -> stringResource(S.string.sup_r_bank_pull, f.num("count"), f.num("bank"))
        else -> f.rule
    }
}

@Composable
private fun severityTone(s: String) = when (s) {
    "urgent" -> At.colors.danger
    "today" -> At.colors.warn
    else -> At.colors.ok
}

/** Home: my urgent / today / improve counts, the first findings and the first calls (§7.3 7.4). */
@Composable
fun SupervisorHomeCard(repo: LeadRepository, onOpen: (String) -> Unit, onOpenLead: (String) -> Unit) {
    var home by remember { mutableStateOf<SupHome?>(null) }
    LaunchedEffect(Unit) { repo.supervisorHome().onSuccess { home = it } }
    val h = home ?: return
    if (!h.on) return
    val c = At.colors
    AtCard(Modifier.fillMaxWidth(), onClick = { onOpen("supervisor") }) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            CapText("🧑‍💼 " + stringResource(S.string.sup_title))
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Pill("🔴 ${h.mine.urgent}", c.danger, bold = false)
                Pill("🟠 ${h.mine.today}", c.warn, bold = false)
                Pill("🟢 ${h.mine.improve}", c.ok, bold = false)
                h.team?.let { Pill("👥 ${it.total}", c.info, bold = false) }
            }
            h.findings.forEach { f -> Text(findingTitle(f), style = At.type.bodySmall, color = c.text, maxLines = 2) }
            if (h.tasks.isNotEmpty()) {
                Text(stringResource(S.string.sup_call_first), style = At.type.label, color = c.textMuted)
                h.tasks.take(3).forEach { t ->
                    Text(
                        "${SupText.taskIcon(t.kind)} ${t.name}",
                        style = At.type.body,
                        color = c.primary,
                        modifier = Modifier.clickable { onOpenLead(t.leadId) }
                    )
                }
            }
            if (h.mine.total == 0 && h.tasks.isEmpty()) {
                Text(stringResource(S.string.sup_all_clear), style = At.type.bodySmall, color = c.textMuted)
            }
        }
    }
}

/** More → Supervisor (§7.3 7.7): 📋 Today, ⚠️ Issues and, for managers, 👥 Team. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SupervisorScreen(
    repo: LeadRepository,
    zone: ZoneId,
    startTab: String?,
    onOpenLead: (String) -> Unit,
    onSettings: () -> Unit,
    onChat: () -> Unit,
    onBack: () -> Unit
) {
    var home by remember { mutableStateOf<SupHome?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var tab by rememberSaveable { mutableStateOf(startTab ?: "today") }
    var person by rememberSaveable { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var team by remember { mutableStateOf<List<SupPerson>>(emptyList()) }
    var note by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    BackHandler(onBack = onBack)
    LaunchedEffect(reload) {
        repo.supervisorHome().onSuccess {
            home = it
            error = null
        }.onFailure { error = it.message }
        if (home?.manager == true) repo.supervisorTeam().onSuccess { team = it }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.sup_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            error?.let {
                Banner(it, c.danger, icon = AtIcons.TriangleAlert, action = stringResource(S.string.sup_retry), onAction = { reload++ })
            }
            val h = home ?: return@Column
            if (!h.on) {
                EmptyState(stringResource(S.string.sup_off), body = stringResource(S.string.sup_off_d))
                return@Column
            }
            val aiOn = h.ai.on
            if ((tab == "team" || tab == "reports") && !h.manager) tab = "today"
            if (tab == "ask" && !(aiOn && h.ai.ask)) tab = "today"
            // hero
            AtCard(Modifier.fillMaxWidth()) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(stringResource(S.string.sup_hero), style = At.type.bodySmall, color = c.textMuted)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Pill("🔴 " + stringResource(S.string.sup_sev_urgent) + " ${h.mine.urgent}", c.danger, bold = false)
                        Pill("🟠 " + stringResource(S.string.sup_sev_today) + " ${h.mine.today}", c.warn, bold = false)
                        Pill("🟢 " + stringResource(S.string.sup_sev_improve) + " ${h.mine.improve}", c.ok, bold = false)
                        h.team?.let { Pill("👥 " + stringResource(S.string.sup_in_team) + " ${it.total}", c.info, bold = false) }
                    }
                    if (h.admin && h.ai.on && h.ai.chat) {
                        OutlinedButton(onClick = onChat, modifier = Modifier.fillMaxWidth()) {
                            Text("🤖 " + stringResource(S.string.supchat_open))
                        }
                    }
                    if (h.admin) {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            OutlinedButton(onClick = {
                                note = null
                                scope.launch {
                                    repo.supervisorCheckNow().onSuccess {
                                        note = it.let { r -> "+${r.new} · ✓${r.fixed} · ${r.open}" }
                                        reload++
                                    }.onFailure { error = it.message }
                                }
                            }) { Text("🔍 " + stringResource(S.string.sup_check_now)) }
                            TextButton(onClick = onSettings) { Text(stringResource(S.string.sup_settings)) }
                        }
                        note?.let { Text(stringResource(S.string.sup_check_result, it), style = At.type.bodySmall, color = c.textMuted) }
                    }
                }
            }
            // up to five tabs: pills that wrap on a narrow phone
            val tabs = buildList {
                add("today" to "📋 " + stringResource(S.string.sup_tab_today))
                add("issues" to "⚠️ " + stringResource(S.string.sup_tab_issues))
                if (h.manager) add("team" to "👥 " + stringResource(S.string.sup_tab_team))
                if (h.manager) add("reports" to "📊 " + stringResource(S.string.supai_tab_reports))
                if (aiOn && h.ai.ask) add("ask" to "💬 " + stringResource(S.string.supai_tab_ask))
            }
            if (tabs.size <= 3) {
                Segmented(tabs, tab, { tab = it })
            } else {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    tabs.forEach { (k, label) -> FilterPill(label, tab == k, { tab = k }) }
                }
            }
            if (h.manager && (tab == "today" || tab == "issues")) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    FilterPill(stringResource(S.string.sup_me), person == null, { person = null })
                    if (tab == "issues") FilterPill(stringResource(S.string.sup_whole_team), person == "*", { person = "*" })
                    team.filter { !it.me }.forEach { p -> FilterPill(p.name, person == p.userId, { person = p.userId }) }
                }
            }
            when (tab) {
                "issues" -> IssuesTab(repo, person, reload, onOpenLead, onChanged = { reload++ })
                "reports" -> ReportsTab(repo, h.admin)
                "ask" -> AskTab(repo)
                "team" -> TeamTab(repo, team, aiOn, onTasks = {
                    person = it
                    tab = "today"
                }, onIssues = {
                    person = it
                    tab = "issues"
                })
                else -> {
                    if (aiOn && person == null) SupTipCard(repo)
                    TodayTab(repo, zone, person?.takeIf { it != "*" }, reload, onOpenLead)
                }
            }
        }
    }
}

@Composable
private fun TodayTab(repo: LeadRepository, zone: ZoneId, user: String?, reload: Int, onOpenLead: (String) -> Unit) {
    var tasks by remember { mutableStateOf<List<SupTask>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var again by remember { mutableIntStateOf(0) }
    LaunchedEffect(user, reload, again) {
        tasks = null
        repo.supervisorTasks(user).onSuccess {
            tasks = it
            error = null
        }.onFailure { error = it.message }
    }
    val c = At.colors
    error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert, action = stringResource(S.string.sup_retry), onAction = { again++ }) }
    val list = tasks ?: return
    if (list.isEmpty()) {
        EmptyState("🎉 " + stringResource(S.string.sup_today_empty))
        return
    }
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            list.forEachIndexed { i, t ->
                Row(
                    Modifier.fillMaxWidth().clickable { onOpenLead(t.leadId) },
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    verticalAlignment = Alignment.Top
                ) {
                    Text("${i + 1}.", style = At.type.label, color = c.textMuted)
                    Column(Modifier.weight(1f)) {
                        Text("${SupText.taskIcon(t.kind)} ${t.name}", style = At.type.name, color = c.text, maxLines = 1)
                        val why = when (t.kind) {
                            "follow_up" -> if (t.late) {
                                stringResource(S.string.sup_task_late, LeadTime.dayTime(t.at, zone).orEmpty())
                            } else {
                                stringResource(S.string.sup_task_due, LeadTime.dayTime(t.at, zone).orEmpty())
                            }
                            "new" -> stringResource(S.string.sup_task_new)
                            "visit" -> stringResource(S.string.sup_task_visit, LeadTime.dayTime(t.at, zone).orEmpty())
                            else -> stringResource(S.string.sup_task_golden)
                        }
                        Text(
                            listOfNotNull(why, t.why?.takeIf { it.isNotBlank() }).joinToString(" · "),
                            style = At.type.bodySmall,
                            color = if (t.late) c.danger.fg else c.textMuted,
                            maxLines = 2
                        )
                        t.answerHour?.let {
                            Text(
                                "🕐 " + stringResource(S.string.sup_answers_at, SupText.hour(it)),
                                style = At.type.bodySmall,
                                color = c.textMuted
                            )
                        }
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun IssuesTab(repo: LeadRepository, person: String?, reload: Int, onOpenLead: (String) -> Unit, onChanged: () -> Unit) {
    var severity by rememberSaveable { mutableStateOf<String?>(null) }
    val rows = remember { mutableStateListOf<SupFinding>() }
    var loaded by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var again by remember { mutableIntStateOf(0) }
    var open by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(person, severity, reload, again) {
        loaded = false
        val res = when (person) {
            null -> repo.supervisorFindings("mine", null, severity)
            "*" -> repo.supervisorFindings("team", null, severity)
            else -> repo.supervisorFindings("all", person, severity)
        }
        res.onSuccess {
            rows.clear()
            rows.addAll(it)
            error = null
        }.onFailure { error = it.message }
        loaded = true
    }
    val c = At.colors
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        FilterPill(stringResource(S.string.sup_all), severity == null, { severity = null })
        listOf("urgent" to S.string.sup_sev_urgent, "today" to S.string.sup_sev_today, "improve" to S.string.sup_sev_improve)
            .forEach { (k, label) -> FilterPill(SupText.severityIcon(k) + " " + stringResource(label), severity == k, { severity = k }) }
    }
    error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert, action = stringResource(S.string.sup_retry), onAction = { again++ }) }
    if (!loaded) return
    if (rows.isEmpty()) {
        EmptyState(stringResource(S.string.sup_issues_empty))
        return
    }
    fun mark(f: SupFinding, status: String, days: Int = 1) {
        val at = rows.indexOf(f)
        rows.remove(f)
        scope.launch {
            repo.supervisorMark(listOf(f.id), status, days).onSuccess { n ->
                if (n == 0) rows.add(at.coerceIn(0, rows.size), f)
                onChanged()
            }.onFailure {
                rows.add(at.coerceIn(0, rows.size), f)
                error = it.message
            }
        }
    }
    rows.toList().forEach { f ->
        AtCard(Modifier.fillMaxWidth()) {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Pill(SupText.severityIcon(f.severity), severityTone(f.severity), bold = false)
                    Text(findingTitle(f), style = At.type.name, color = c.text, modifier = Modifier.weight(1f))
                }
                if (!f.mine && f.userName != null) Text("🧑‍💼 ${f.userName}", style = At.type.bodySmall, color = c.textMuted)
                if (f.leadCount > 1 || (f.leadCount == 1 && f.leadId == null)) {
                    Text(
                        stringResource(S.string.sup_n_leads, f.leadCount.toString()),
                        style = At.type.label,
                        color = c.primary,
                        modifier = Modifier.clickable { open = if (open == f.id) null else f.id }
                    )
                    if (open == f.id) {
                        f.leads.forEach { l ->
                            Text(
                                "👤 ${l.name}",
                                style = At.type.body,
                                color = c.primary,
                                modifier = Modifier.clickable {
                                    onOpenLead(l.id)
                                }
                            )
                        }
                    }
                } else if (f.leadId != null) {
                    Text(
                        stringResource(S.string.sup_open_lead),
                        style = At.type.label,
                        color = c.primary,
                        modifier = Modifier.clickable { onOpenLead(f.leadId!!) }
                    )
                }
                if (f.rule == "promise" && f.leadId != null) {
                    PromiseFollowUp(repo, f.leadId!!, f.text("text"), onDone = { mark(f, "done") })
                }
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    TextButton(onClick = { mark(f, "done") }) { Text("✅ " + stringResource(S.string.sup_done)) }
                    TextButton(onClick = { mark(f, "snoozed", 1) }) { Text("⏳ " + stringResource(S.string.sup_snooze)) }
                    TextButton(onClick = { mark(f, "wrong") }) { Text("❌ " + stringResource(S.string.sup_wrong)) }
                }
            }
        }
    }
}

@Composable
private fun TeamTab(repo: LeadRepository, team: List<SupPerson>, aiOn: Boolean, onTasks: (String) -> Unit, onIssues: (String) -> Unit) {
    val c = At.colors
    var coach by rememberSaveable { mutableStateOf<String?>(null) }
    if (team.isEmpty()) {
        EmptyState(stringResource(S.string.sup_team_empty))
        return
    }
    team.forEach { p ->
        AtCard(Modifier.fillMaxWidth()) {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(p.name, style = At.type.name, color = c.text)
                Text(
                    stringResource(
                        S.string.sup_person_line,
                        p.calls.toString(),
                        p.talks.toString(),
                        p.late.toString(),
                        p.openLeads.toString()
                    ),
                    style = At.type.bodySmall,
                    color = if (p.calls == 0) c.danger.fg else c.textMuted
                )
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    TextButton(onClick = { onTasks(p.userId) }) { Text("📋 " + stringResource(S.string.sup_list)) }
                    TextButton(onClick = {
                        onIssues(p.userId)
                    }) { Text("⚠️ " + stringResource(S.string.sup_issues_n, p.findings.toString())) }
                    if (aiOn && !p.me) {
                        TextButton(onClick = { coach = if (coach == p.userId) null else p.userId }) {
                            Text("🧑‍🏫 " + stringResource(S.string.supai_coach))
                        }
                    }
                }
                if (coach == p.userId) CoachPart(repo, p.userId)
            }
        }
    }
}
