package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.SupAiText
import com.sparcleads.atracker.core.model.SupAsk
import com.sparcleads.atracker.core.model.SupCoachState
import com.sparcleads.atracker.core.model.SupForecast
import com.sparcleads.atracker.core.model.SupImpact
import com.sparcleads.atracker.core.model.SupObjections
import com.sparcleads.atracker.core.model.SupPeriod
import com.sparcleads.atracker.core.model.SupReport
import com.sparcleads.atracker.core.model.SupReports
import com.sparcleads.atracker.core.model.SupRuleStat
import com.sparcleads.atracker.core.model.SupTargets
import com.sparcleads.atracker.core.model.SupText
import com.sparcleads.atracker.core.model.SupTipState
import com.sparcleads.atracker.core.model.latinDigits
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import java.time.Instant
import java.time.temporal.ChronoUnit
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

// The Supervisor's AI parts on the screen (§7.3 7.6–7.7): today's tip, the 📊 Reports tab, 💬 Ask, the
// coach page in the team list, and the promise follow-up.

private const val POLL_MS = 4_000L
private const val POLL_TIMES = 45

@Composable
private fun Bullets(items: List<String>, mark: String) {
    items.forEach { Text("$mark $it", style = At.type.bodySmall, color = At.colors.text) }
}

/** 💡 Today's tip for me: asked once a day, then shown until tomorrow. */
@Composable
internal fun SupTipCard(repo: LeadRepository) {
    var tip by remember { mutableStateOf<SupTipState?>(null) }
    var again by remember { mutableIntStateOf(0) }
    LaunchedEffect(again) {
        for (i in 0 until POLL_TIMES) {
            val t = repo.supervisorTip().getOrNull() ?: return@LaunchedEffect
            tip = t
            if (t.status != "pending" && t.status != "working") return@LaunchedEffect
            delay(POLL_MS)
        }
    }
    val t = tip ?: return
    if (t.status == "off" || t.status == "limit") return
    val c = At.colors
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            CapText("💡 " + stringResource(S.string.supai_tip))
            when (t.status) {
                "done" -> t.data?.let { d ->
                    Text(d.tip, style = At.type.body, color = c.text)
                    if (d.why.isNotBlank()) Text(d.why, style = At.type.bodySmall, color = c.textMuted)
                }
                "failed" -> Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        stringResource(S.string.supai_failed),
                        style = At.type.bodySmall,
                        color = c.textMuted,
                        modifier = Modifier.weight(1f)
                    )
                    TextButton(onClick = { again++ }) { Text(stringResource(S.string.sup_retry)) }
                }
                else -> Text(stringResource(S.string.supai_thinking), style = At.type.bodySmall, color = c.textMuted)
            }
        }
    }
}

@Composable
private fun ReportCard(title: String, r: SupReport) {
    val c = At.colors
    val d = r.data
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            CapText(title + (r.period?.let { " · $it" } ?: ""))
            Text(d.headline, style = At.type.name, color = c.text)
            if (d.good.isNotEmpty()) {
                Text(stringResource(S.string.supai_good), style = At.type.label, color = c.ok.fg)
                Bullets(d.good, "✅")
            }
            if (d.watch.isNotEmpty()) {
                Text(stringResource(S.string.supai_watch), style = At.type.label, color = c.warn.fg)
                Bullets(d.watch, "⚠️")
            }
            if (d.people.isNotEmpty()) {
                Text(stringResource(S.string.supai_people), style = At.type.label, color = c.textMuted)
                d.people.forEach { p -> Text("🧑‍💼 ${p.name}: ${p.note}", style = At.type.bodySmall, color = c.text) }
            }
            if (d.next.isNotEmpty()) {
                Text(stringResource(S.string.supai_next), style = At.type.label, color = c.primary)
                Bullets(d.next, "👉")
            }
        }
    }
}

/** 📊 Reports (managers): the AI's day and week reports, targets and forecast, objections, before/after, rules. */
@Composable
internal fun ReportsTab(repo: LeadRepository, admin: Boolean) {
    var reports by remember { mutableStateOf<SupReports?>(null) }
    var forecast by remember { mutableStateOf<SupForecast?>(null) }
    var objections by remember { mutableStateOf<SupObjections?>(null) }
    var impact by remember { mutableStateOf<SupImpact?>(null) }
    var stats by remember { mutableStateOf<List<SupRuleStat>>(emptyList()) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    LaunchedEffect(reload) {
        error = null
        repo.supervisorReports().onSuccess { reports = it }.onFailure { error = it.message }
        repo.supervisorForecast().onSuccess { forecast = it }.onFailure { error = it.message }
        repo.supervisorObjections(30).onSuccess { objections = it }.onFailure { error = it.message }
        repo.supervisorImpact().onSuccess { impact = it }
        repo.supervisorRuleStats(30).onSuccess { stats = it }
    }
    val c = At.colors
    error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert, action = stringResource(S.string.sup_retry), onAction = { reload++ }) }
    reports?.let { r ->
        if (!r.ready && r.daily == null && r.weekly == null) {
            Text(stringResource(S.string.supai_reports_off), style = At.type.bodySmall, color = c.textMuted)
        }
        r.daily?.let { ReportCard("📊 " + stringResource(S.string.supai_daily), it) }
        r.weekly?.let { ReportCard("🗓️ " + stringResource(S.string.supai_weekly), it) }
        if (r.ready && r.daily == null && r.weekly == null) {
            Text(stringResource(S.string.supai_reports_wait), style = At.type.bodySmall, color = c.textMuted)
        }
    }
    forecast?.let { ForecastCard(repo, it, admin, onSaved = { reload++ }) }
    objections?.let { ObjectionsCard(repo, it, onSaved = { reload++ }) }
    impact?.let { ImpactCard(it) }
    if (stats.any { it.raised > 0 }) {
        AtCard(Modifier.fillMaxWidth()) {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                CapText("📏 " + stringResource(S.string.supai_rule_stats))
                stats.filter { it.raised > 0 }.forEach { s ->
                    Text(
                        "${SupText.icon(s.rule)} " + stringResource(
                            S.string.supai_rule_stat_line,
                            s.raised.toString(),
                            s.done.toString(),
                            s.wrong.toString(),
                            s.rightPct?.let { "$it%" } ?: "—"
                        ),
                        style = At.type.bodySmall,
                        color = c.text
                    )
                }
            }
        }
    }
}

@Composable
private fun ForecastCard(repo: LeadRepository, f: SupForecast, admin: Boolean, onSaved: () -> Unit) {
    var editing by remember { mutableStateOf(false) }
    val c = At.colors
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            CapText("🎯 " + stringResource(S.string.supai_forecast, f.month.take(7), f.daysLeft.toString()))
            if (f.courses.isEmpty()) {
                Text(stringResource(S.string.supai_no_targets), style = At.type.bodySmall, color = c.textMuted)
            }
            f.courses.forEach { r ->
                Column {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(r.name, style = At.type.name, color = c.text, modifier = Modifier.weight(1f))
                        r.onTrack?.let { ok ->
                            Pill(
                                stringResource(if (ok) S.string.supai_on_track else S.string.supai_behind),
                                if (ok) c.ok else c.danger,
                                bold = false
                            )
                        }
                    }
                    Text(
                        stringResource(
                            S.string.supai_forecast_line,
                            r.admitted.toString(),
                            r.target?.toString() ?: "—",
                            SupText.number(r.expected),
                            r.pipeline.toString()
                        ),
                        style = At.type.bodySmall,
                        color = c.textMuted
                    )
                    r.neededPerDay?.let {
                        Text(stringResource(S.string.supai_needed, SupText.number(it)), style = At.type.bodySmall, color = c.textMuted)
                    }
                }
            }
            if (admin) {
                TextButton(onClick = { editing = !editing }) { Text("✏️ " + stringResource(S.string.supai_edit_targets)) }
                if (editing) {
                    TargetsEditor(repo, f.month, onSaved = {
                        editing = false
                        onSaved()
                    })
                }
            }
        }
    }
}

@Composable
private fun TargetsEditor(repo: LeadRepository, month: String, onSaved: () -> Unit) {
    var t by remember { mutableStateOf<SupTargets?>(null) }
    val values = remember { mutableStateMapOf<String, String>() }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(month) {
        repo.supervisorTargets(month).onSuccess { x ->
            t = x
            x.courses.forEach { values[it.courseId] = it.target?.toString() ?: "" }
        }.onFailure { error = it.message }
    }
    val c = At.colors
    error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
    // never save targets that did not load
    val x = t ?: return
    x.courses.forEach { course ->
        OutlinedTextField(
            value = values[course.courseId] ?: "",
            onValueChange = { v -> values[course.courseId] = v.latinDigits().filter { it.isDigit() }.take(6) },
            label = { Text(course.name) },
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
            modifier = Modifier.fillMaxWidth()
        )
    }
    Button(onClick = {
        error = null
        scope.launch {
            val items = x.courses.associate { it.courseId to (values[it.courseId]?.toIntOrNull() ?: 0) }
            repo.supervisorTargetsSet(x.month, items).onSuccess { onSaved() }.onFailure { error = it.message }
        }
    }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.common_save)) }
}

@Composable
internal fun objectionName(kind: String): String = stringResource(
    when (kind) {
        "fee" -> S.string.supai_obj_fee
        "family" -> S.string.supai_obj_family
        "distance" -> S.string.supai_obj_distance
        "time" -> S.string.supai_obj_time
        "other_college" -> S.string.supai_obj_other_college
        "job" -> S.string.supai_obj_job
        "doubt" -> S.string.supai_obj_doubt
        "documents" -> S.string.supai_obj_documents
        else -> S.string.supai_obj_other
    }
)

@Composable
private fun ObjectionsCard(repo: LeadRepository, o: SupObjections, onSaved: () -> Unit) {
    var editing by remember { mutableStateOf(false) }
    var open by remember { mutableStateOf<String?>(null) }
    val c = At.colors
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            CapText("📚 " + stringResource(S.string.supai_objections))
            if (o.kinds.isEmpty()) Text(stringResource(S.string.supai_objections_none), style = At.type.bodySmall, color = c.textMuted)
            o.kinds.forEach { k ->
                Column {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(objectionName(k.kind), style = At.type.body, color = c.text, modifier = Modifier.weight(1f))
                        Text(k.count.toString(), style = At.type.name, color = c.text)
                    }
                    if (!k.answer.isNullOrBlank()) {
                        Text(
                            if (open == k.kind) "📖 " + k.answer else "📖 " + stringResource(S.string.supai_playbook_show),
                            style = At.type.bodySmall,
                            color = if (open == k.kind) c.text else c.primary,
                            modifier = Modifier.clickable { open = if (open == k.kind) null else k.kind }
                        )
                    }
                }
            }
            if (o.canEdit) {
                TextButton(onClick = { editing = !editing }) { Text("✏️ " + stringResource(S.string.supai_edit_playbook)) }
                if (editing) {
                    PlaybookEditor(repo, o, onSaved = {
                        editing = false
                        onSaved()
                    })
                }
            }
        }
    }
}

@Composable
private fun PlaybookEditor(repo: LeadRepository, o: SupObjections, onSaved: () -> Unit) {
    val values = remember { mutableStateMapOf<String, String>().apply { o.playbook.forEach { put(it.kind, it.answer) } } }
    var version by remember { mutableStateOf<Int?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(Unit) {
        repo.settings().onSuccess { version = it["supervisor_playbook"]?.second ?: 0 }.onFailure { error = it.message }
    }
    val c = At.colors
    error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
    SupAiText.OBJECTIONS.forEach { k ->
        OutlinedTextField(
            value = values[k] ?: "",
            onValueChange = { values[k] = it.take(1500) },
            label = { Text(objectionName(k)) },
            minLines = 2,
            modifier = Modifier.fillMaxWidth()
        )
    }
    // the stored version did not load: refuse to save, so stored answers are never wiped
    val v = version ?: return
    Button(onClick = {
        error = null
        scope.launch {
            repo.supervisorPlaybookSave(SupAiText.cleanPlaybook(values), v).onSuccess { onSaved() }.onFailure { error = it.message }
        }
    }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.common_save)) }
}

@Composable
private fun ImpactCard(i: SupImpact) {
    val c = At.colors
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            CapText("📈 " + stringResource(S.string.supai_impact))
            val b = i.before
            val a = i.after
            if (!i.ready || b == null || a == null) {
                Text(stringResource(S.string.supai_impact_wait), style = At.type.bodySmall, color = c.textMuted)
                return@Column
            }
            fun n(v: Double?) = v?.let { SupText.number(it) } ?: "—"
            ImpactLine(stringResource(S.string.supai_imp_calls), n(b.callsPerDay), n(a.callsPerDay))
            ImpactLine(stringResource(S.string.supai_imp_late), n(b.followUpsLatePct) + "%", n(a.followUpsLatePct) + "%")
            ImpactLine(stringResource(S.string.supai_imp_first), n(b.firstCallHours), n(a.firstCallHours))
            ImpactLine(stringResource(S.string.supai_imp_admitted), perMonth(b), perMonth(a))
        }
    }
}

private fun perMonth(p: SupPeriod): String = SupText.number(Math.round(p.admitted * 30.0 / p.days.coerceAtLeast(1) * 10) / 10.0)

@Composable
private fun ImpactLine(label: String, before: String, after: String) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label, style = At.type.bodySmall, color = At.colors.text, modifier = Modifier.weight(1f))
        Text("$before → $after", style = At.type.name, color = At.colors.text)
    }
}

/** 💬 Ask the supervisor: questions answered from the numbers I may see. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun AskTab(repo: LeadRepository) {
    var asks by remember { mutableStateOf<List<SupAsk>?>(null) }
    var ready by remember { mutableStateOf(true) }
    var text by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    var sending by remember { mutableStateOf(false) }
    var tick by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tick) {
        for (i in 0 until POLL_TIMES) {
            val r = repo.supervisorAsks(20).onFailure { error = it.message }.getOrNull() ?: return@LaunchedEffect
            asks = r.asks
            ready = r.ready
            if (r.asks.none { it.waiting }) return@LaunchedEffect
            delay(POLL_MS)
        }
    }
    val c = At.colors
    error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
    if (!ready) {
        EmptyState(stringResource(S.string.supai_ask_off))
        return
    }
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(
                value = text,
                onValueChange = { text = it.take(500) },
                placeholder = { Text(stringResource(S.string.supai_ask_hint)) },
                minLines = 2,
                modifier = Modifier.fillMaxWidth()
            )
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(S.string.supai_ask_idea_1, S.string.supai_ask_idea_2, S.string.supai_ask_idea_3).forEach { id ->
                    val idea = stringResource(id)
                    FilterPill(idea, false, { text = idea })
                }
            }
            Button(onClick = {
                error = null
                sending = true
                scope.launch {
                    repo.supervisorAsk(text.trim()).onSuccess {
                        text = ""
                        tick++
                    }.onFailure { error = it.message }
                    sending = false
                }
            }, enabled = !sending && text.trim().length >= 2, modifier = Modifier.fillMaxWidth()) {
                Text("💬 " + stringResource(S.string.supai_ask_send))
            }
        }
    }
    asks?.forEach { a ->
        AtCard(Modifier.fillMaxWidth()) {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text("❓ " + a.question, style = At.type.name, color = c.text)
                when {
                    a.status == "done" && a.answer != null -> {
                        Text(a.answer!!.answer, style = At.type.body, color = c.text)
                        Bullets(a.answer!!.points, "•")
                        a.provider?.let { Text("🤖 $it", style = At.type.label, color = c.textMuted) }
                    }
                    a.status == "failed" -> Text(
                        stringResource(S.string.supai_failed) + (a.error?.let { " ($it)" } ?: ""),
                        style = At.type.bodySmall,
                        color = c.danger.fg
                    )
                    else -> Text(stringResource(S.string.supai_thinking), style = At.type.bodySmall, color = c.textMuted)
                }
            }
        }
    }
}

/** 🧑‍🏫 The coach page about one person, inside the team card (managers, not about yourself). */
@Composable
internal fun CoachPart(repo: LeadRepository, userId: String) {
    var state by remember(userId) { mutableStateOf<SupCoachState?>(null) }
    var make by remember(userId) { mutableIntStateOf(0) }
    var error by remember(userId) { mutableStateOf<String?>(null) }
    LaunchedEffect(userId, make) {
        error = null
        for (i in 0 until POLL_TIMES) {
            val s = repo.supervisorCoach(userId, make > 0 && i == 0).onFailure { error = it.message }.getOrNull() ?: return@LaunchedEffect
            state = s
            if (s.status != "pending" && s.status != "working") return@LaunchedEffect
            delay(POLL_MS)
        }
    }
    val c = At.colors
    error?.let { Text(it, style = At.type.bodySmall, color = c.danger.fg) }
    val s = state ?: return
    when (s.status) {
        "done" -> s.data?.let { d ->
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text("🧑‍🏫 " + d.headline, style = At.type.name, color = c.text)
                if (d.strengths.isNotEmpty()) {
                    Text(stringResource(S.string.supai_strengths), style = At.type.label, color = c.ok.fg)
                    Bullets(d.strengths, "✅")
                }
                if (d.improve.isNotEmpty()) {
                    Text(stringResource(S.string.supai_improve), style = At.type.label, color = c.warn.fg)
                    d.improve.forEach { p ->
                        Text("🔧 ${p.what}", style = At.type.bodySmall, color = c.text)
                        if (p.how.isNotBlank()) Text("   ${p.how}", style = At.type.bodySmall, color = c.textMuted)
                    }
                }
                if (d.say.isNotBlank()) Text("💬 " + d.say, style = At.type.bodySmall, color = c.primary)
            }
        }
        "pending", "working" -> Text(stringResource(S.string.supai_thinking), style = At.type.bodySmall, color = c.textMuted)
        else -> if (s.ready) {
            OutlinedButton(onClick = { make++ }) {
                Text("🧑‍🏫 " + stringResource(if (s.status == "failed") S.string.supai_coach_again else S.string.supai_coach_make))
            }
        }
    }
}

/** 🤝 A promise finding: plan a follow-up call in an hour, with what was promised as the note. */
@Composable
internal fun PromiseFollowUp(repo: LeadRepository, leadId: String, text: String?, onDone: () -> Unit) {
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    TextButton(onClick = {
        busy = true
        scope.launch {
            repo.scheduleFollowUp(leadId, Instant.now().plus(1, ChronoUnit.HOURS).toString(), text?.let { "🤝 $it" })
                .onSuccess { onDone() }.onFailure { error = it.message }
            busy = false
        }
    }, enabled = !busy) { Text("📅 " + stringResource(S.string.supai_plan_follow_up)) }
    error?.let { Text(it, style = At.type.bodySmall, color = At.colors.danger.fg) }
}
