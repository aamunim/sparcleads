package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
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
import com.sparcleads.atracker.core.model.PersonActivity
import com.sparcleads.atracker.core.model.TeamActivity
import com.sparcleads.atracker.core.model.TeamLost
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
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.StaffAvatar
import com.sparcleads.atracker.core.ui.StatTile
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.TemporalAdjusters
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** Today, Yesterday, This week (Saturday → today) and This month (§4.1 4.3). */
internal fun activityPeriod(key: String, today: LocalDate): Pair<LocalDate, LocalDate> = when (key) {
    "yesterday" -> today.minusDays(1) to today.minusDays(1)
    "week" -> today.with(TemporalAdjusters.previousOrSame(DayOfWeek.SATURDAY)) to today
    "month" -> today.withDayOfMonth(1) to today
    else -> today to today
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun PeriodChips(period: String, onPick: (String) -> Unit) {
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        listOf(
            "today" to S.string.act_today,
            "yesterday" to S.string.act_yesterday,
            "week" to S.string.act_week,
            "month" to S.string.act_month
        ).forEach { (k, t) -> FilterPill(stringResource(t), selected = period == k, onClick = { onPick(k) }) }
    }
}

/** Tiles, three to a row. */
@Composable
private fun Tiles(tiles: List<Pair<String, String>>) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        tiles.chunked(3).forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                row.forEach { (v, l) -> StatTile(v, l, Modifier.weight(1f)) }
                repeat(3 - row.size) { Box(Modifier.weight(1f)) }
            }
        }
    }
}

// ---------------------------------------------------------------- Team activity (§4.1 4.3–4.4)

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun TeamActivityScreen(
    repo: LeadRepository,
    zone: ZoneId,
    onPerson: (String) -> Unit,
    onOpenLead: (String) -> Unit,
    onChanges: (() -> Unit)?,
    onBack: () -> Unit
) {
    var period by rememberSaveable { mutableStateOf("today") }
    var sort by rememberSaveable { mutableStateOf("name") }
    var data by remember { mutableStateOf<TeamActivity?>(null) }
    var lost by remember { mutableStateOf<TeamLost?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = onBack)
    val (from, to) = activityPeriod(period, LocalDate.now(zone))
    LaunchedEffect(from, to) {
        data = null
        lost = null
        error = null
        repo.teamActivity(from.toString(), to.toString()).onSuccess { data = it }.onFailure { error = it.message }
        repo.teamLost(from.toString(), to.toString()).onSuccess { lost = it }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.act_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            PeriodChips(period) { period = it }
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            val d = data
            if (d == null) {
                if (error == null) {
                    Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                }
                return@Column
            }
            if (!d.counting) Banner(stringResource(S.string.act_not_counting), c.warn, icon = AtIcons.Clock)
            Tiles(
                listOf(
                    ActivityText.duration(d.people.sumOf { it.appSec }) to stringResource(S.string.act_app_time),
                    d.people.sumOf { it.calls }.toString() to stringResource(S.string.act_calls),
                    d.people.sumOf { it.actions }.toString() to stringResource(S.string.act_changes),
                    d.people.sumOf { it.leadsAdded }.toString() to stringResource(S.string.act_added),
                    d.people.sumOf { it.admitted }.toString() to stringResource(S.string.act_admitted),
                    d.people.sumOf { it.notNow }.toString() to stringResource(S.string.act_not_now)
                )
            )
            CapText(stringResource(S.string.act_sort))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(
                    "name" to S.string.act_sort_name,
                    "app" to S.string.act_app_time,
                    "calls" to S.string.act_calls,
                    "work" to S.string.act_changes,
                    "added" to S.string.act_added
                ).forEach { (k, t) -> FilterPill(stringResource(t), selected = sort == k, onClick = { sort = k }) }
            }
            val people = when (sort) {
                "app" -> d.people.sortedByDescending { it.appSec }
                "calls" -> d.people.sortedByDescending { it.calls }
                "work" -> d.people.sortedByDescending { it.actions }
                "added" -> d.people.sortedByDescending { it.leadsAdded }
                else -> d.people
            }
            people.forEach { p -> PersonCard(p, d.alertMinutes, zone) { onPerson(p.userId) } }
            lost?.let { LostSection(it, zone, onOpenLead) }
            onChanges?.let {
                ListLine(title = stringResource(S.string.act_change_log), sub = null, onClick = it) {
                    Icon(AtIcons.ChevronRight, null, tint = c.textMuted)
                }
            }
        }
    }
}

@Composable
private fun PersonCard(p: TeamPerson, alertMinutes: Int, zone: ZoneId, onClick: () -> Unit) {
    val c = At.colors
    AtCard(onClick = onClick) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            StaffAvatar(p.userId, p.name, size = 40.dp)
            Box(Modifier.size(10.dp).clip(CircleShape).background(if (p.online) c.ok.fg else c.outline))
            Column(Modifier.weight(1f)) {
                Text(p.name, style = At.type.name)
                Text(
                    listOfNotNull(
                        localName(p.role.orEmpty(), p.roleBn).takeIf { it.isNotEmpty() },
                        if (p.online) {
                            stringResource(S.string.act_online)
                        } else {
                            LeadTime.dayTime(p.lastSeen, zone)?.let { stringResource(S.string.act_last_seen, it) }
                        }
                    ).joinToString(" · "),
                    style = At.type.bodySmall,
                    color = if (p.online) c.ok.fg else c.textMuted
                )
            }
            Icon(AtIcons.ChevronRight, null, tint = c.textMuted)
        }
        Text(
            listOf(
                "⏱ " + ActivityText.duration(p.appSec),
                "📞 " + p.calls,
                "💬 " + (p.waCalls + p.waMessages),
                "✏️ " + p.actions,
                "➕ " + p.leadsAdded,
                "🎓 " + p.admitted,
                "❌ " + p.notNow
            ).joinToString("   "),
            style = At.type.body
        )
        val first = LeadTime.dayTime(p.firstAt, zone)
        val last = LeadTime.dayTime(p.lastAt, zone)
        val meta = listOfNotNull(
            if (first != null && last != null) "$first → $last" else null,
            if (p.calls > 0) stringResource(S.string.act_answered_pct, p.connected * 100 / p.calls) else null,
            if (p.talkSec > 0) stringResource(S.string.act_talk_x, ActivityText.duration(p.talkSec)) else null
        )
        if (meta.isNotEmpty()) Text(meta.joinToString(" · "), style = At.type.bodySmall, color = c.textMuted)
        p.idleMinutes?.takeIf { it >= alertMinutes }?.let { m ->
            Pill(
                if (p.lastAt ==
                    null
                ) {
                    stringResource(S.string.act_no_work_today)
                } else {
                    stringResource(S.string.act_no_work_for, m / 60, m % 60)
                },
                c.warn
            )
        }
    }
}

@Composable
private fun LostSection(lost: TeamLost, zone: ZoneId, onOpenLead: (String) -> Unit) {
    val c = At.colors
    var open by rememberSaveable { mutableStateOf<String?>(null) }
    AtCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(stringResource(S.string.act_lost_title), style = At.type.name, modifier = Modifier.weight(1f))
            Pill(lost.total.toString(), c.danger)
        }
        if (lost.rows.isEmpty()) {
            Text(stringResource(S.string.act_lost_none), style = At.type.bodySmall, color = c.textMuted)
            return@AtCard
        }
        lost.rows.groupBy { it.userId }.forEach { (uid, rows) ->
            ListLine(
                title = rows.first().name,
                sub = null,
                onClick = { open = if (open == uid) null else uid }
            ) {
                Text(rows.size.toString(), style = At.type.name)
                Icon(if (open == uid) AtIcons.ChevronDown else AtIcons.ChevronRight, null, tint = c.textMuted)
            }
            if (open == uid) {
                rows.forEach { r ->
                    Column(
                        Modifier.fillMaxWidth().clickable { onOpenLead(r.leadId) }.padding(start = 12.dp, top = 4.dp, bottom = 4.dp),
                        verticalArrangement = Arrangement.spacedBy(2.dp)
                    ) {
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text(r.lead, style = At.type.body, modifier = Modifier.weight(1f))
                            r.reason?.let { Pill(localName(it, r.reasonBn), c.warn, bold = false) }
                            if (r.reopened) Pill(stringResource(S.string.act_reopened), c.ok, bold = false)
                        }
                        Text(LeadTime.dayTime(r.at, zone).orEmpty(), style = At.type.bodySmall, color = c.textMuted)
                        r.note?.takeIf { it.isNotBlank() }?.let { Text("“$it”", style = At.type.bodySmall, color = c.textMuted) }
                    }
                }
            }
        }
        if (lost.total > lost.shown) {
            Text(stringResource(S.string.act_lost_more, lost.shown, lost.total), style = At.type.bodySmall, color = c.textMuted)
        }
    }
}

// ---------------------------------------------------------------- the person page (§4.1 4.6)

@Composable
fun PersonActivityScreen(repo: LeadRepository, userId: String, zone: ZoneId, onCompare: (() -> Unit)? = null, onBack: () -> Unit) {
    var period by rememberSaveable { mutableStateOf("today") }
    var data by remember { mutableStateOf<PersonActivity?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = onBack)
    val (from, to) = activityPeriod(period, LocalDate.now(zone))
    LaunchedEffect(userId, from, to) {
        data = null
        error = null
        repo.personActivity(userId, from.toString(), to.toString()).onSuccess { data = it }.onFailure { error = it.message }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(data?.name ?: stringResource(S.string.act_person), onBack = onBack) {
            onCompare?.let { IconButton(onClick = it) { Icon(AtIcons.ChartColumn, stringResource(S.string.cmp_compare)) } }
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            PeriodChips(period) { period = it }
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            val d = data
            if (d == null) {
                if (error == null) {
                    Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                }
                return@Column
            }
            val n = d.now
            val b = d.before
            fun t(now: Int, before: Int, text: String = now.toString()) = text + " " + ActivityText.trend(now, before)
            Section(stringResource(S.string.act_overview), open = true) {
                Tiles(
                    listOf(
                        t(n.appSec, b.appSec, ActivityText.duration(n.appSec)) to stringResource(S.string.act_app_time),
                        t(n.calls, b.calls) to stringResource(S.string.act_calls),
                        t(n.connected, b.connected) to stringResource(S.string.act_answered),
                        t(n.talkSec, b.talkSec, ActivityText.duration(n.talkSec)) to stringResource(S.string.act_talk),
                        t(n.waCalls + n.waMessages, b.waCalls + b.waMessages) to "WhatsApp",
                        t(n.actions, b.actions) to stringResource(S.string.act_changes),
                        t(n.admitted, b.admitted) to stringResource(S.string.act_admitted),
                        t(n.leadsAdded, b.leadsAdded) to stringResource(S.string.act_added),
                        t(n.sessions, b.sessions) to stringResource(S.string.act_sessions)
                    )
                )
                Text(stringResource(S.string.act_vs_before), style = At.type.bodySmall, color = c.textMuted)
            }
            Section(stringResource(S.string.act_hours)) {
                d.hours.filter { it.calls + it.changes + it.appMin > 0 }.forEach { h ->
                    Text(
                        "%02d:00  📞 %d · ✏️ %d · ⏱ %dm".format(h.hour, h.calls, h.changes, h.appMin),
                        style = At.type.body
                    )
                }
                val gaps = d.gaps
                if (gaps == null) {
                    Text(stringResource(S.string.act_gaps_one_day), style = At.type.bodySmall, color = c.textMuted)
                } else if (gaps.isNotEmpty()) {
                    CapText(stringResource(S.string.act_gaps))
                    gaps.forEach { g ->
                        Text(
                            "${LeadTime.dayTime(
                                g.from,
                                zone
                            ).orEmpty()} → ${LeadTime.dayTime(g.to, zone)?.substringAfter(", ").orEmpty()} · " +
                                ActivityText.duration(g.minutes * 60),
                            style = At.type.body,
                            color = c.warn.fg
                        )
                    }
                }
            }
            Section(stringResource(S.string.act_phone_calls)) {
                val k = d.calls
                Tiles(
                    listOf(
                        k.outgoing.toString() to stringResource(S.string.act_outgoing),
                        k.incoming.toString() to stringResource(S.string.act_incoming),
                        k.missed.toString() to stringResource(S.string.act_missed),
                        (if (n.calls > 0) "${k.answered * 100 / n.calls}%" else "—") to stringResource(S.string.act_answered),
                        ActivityText.duration(k.avgTalk) to stringResource(S.string.act_avg_call),
                        ActivityText.duration(k.longest) to stringResource(S.string.act_longest)
                    )
                )
                Text(
                    stringResource(S.string.act_call_meters, k.withNote, k.noAnswer, k.short),
                    style = At.type.bodySmall,
                    color = c.textMuted
                )
            }
            Section("WhatsApp") {
                val w = d.whatsapp
                Tiles(
                    listOf(
                        w.calls.toString() to stringResource(S.string.act_calls),
                        w.answered.toString() to stringResource(S.string.act_answered),
                        ActivityText.duration(w.talkSec) to stringResource(S.string.act_talk),
                        w.missed.toString() to stringResource(S.string.act_missed),
                        w.sent.toString() to stringResource(S.string.act_sent),
                        w.received.toString() to stringResource(S.string.act_received)
                    )
                )
                if (w.templates >
                    0
                ) {
                    Text(stringResource(S.string.act_templates_x, w.templates), style = At.type.bodySmall, color = c.textMuted)
                }
                WaPersonOpens(repo, userId, from.toString(), to.toString(), zone)
            }
            Section(stringResource(S.string.act_next_calls)) {
                val f = d.followUps
                Tiles(
                    listOf(
                        f.due.toString() to stringResource(S.string.act_due),
                        f.onTime.toString() to stringResource(S.string.act_on_time),
                        f.late.toString() to stringResource(S.string.act_late),
                        f.notDone.toString() to stringResource(S.string.act_not_done),
                        ActivityText.duration(f.avgLateMin * 60) to stringResource(S.string.act_avg_late),
                        f.overdueNow.toString() to stringResource(S.string.act_overdue_now)
                    )
                )
            }
            Section(stringResource(S.string.act_leads_results)) {
                Tiles(
                    listOf(
                        d.leads.openNow.toString() to stringResource(S.string.act_open_now),
                        n.admitted.toString() to stringResource(S.string.act_admitted),
                        n.notNow.toString() to stringResource(S.string.act_not_now)
                    )
                )
                d.leads.byStage.forEach { s -> Text(localName(s.stage.orEmpty(), s.stageBn) + " · " + s.count, style = At.type.body) }
                if (d.leads.notNowReasons.isNotEmpty()) {
                    CapText(stringResource(S.string.act_not_now))
                    d.leads.notNowReasons.forEach { r ->
                        Text(localName(r.reason.orEmpty(), r.reasonBn) + " · " + r.count, style = At.type.body)
                    }
                }
            }
            Section(stringResource(S.string.act_last_14)) {
                d.days.forEach { x ->
                    Text(
                        x.day + "  ⏱ " + ActivityText.duration(
                            x.appSec
                        ) + " · ✏️ " + x.actions + " · 📞 " + x.calls + " · 💬 " + x.whatsapp,
                        style = At.type.body
                    )
                }
            }
            Section(stringResource(S.string.act_sessions)) {
                if (d.sessions.isEmpty()) Text(stringResource(S.string.act_no_sessions), style = At.type.bodySmall, color = c.textMuted)
                d.sessions.forEach { s ->
                    ListLine(
                        title = listOfNotNull(s.device, s.version).joinToString(" · "),
                        sub = LeadTime.dayTime(s.startedAt, zone).orEmpty() + " → " +
                            LeadTime.dayTime(s.lastSeenAt, zone)?.substringAfter(", ").orEmpty()
                    ) { Text(ActivityText.duration(s.activeSec), style = At.type.name) }
                }
            }
        }
    }
}

@Composable
private fun Section(title: String, open: Boolean = false, content: @Composable () -> Unit) {
    var shown by rememberSaveable(title) { mutableStateOf(open) }
    val c = At.colors
    AtCard {
        Row(Modifier.fillMaxWidth().clickable { shown = !shown }, verticalAlignment = Alignment.CenterVertically) {
            Text(title, style = At.type.name, modifier = Modifier.weight(1f))
            Icon(if (shown) AtIcons.ChevronDown else AtIcons.ChevronRight, null, tint = c.textMuted)
        }
        if (shown) content()
    }
}

// ---------------------------------------------------------------- Settings → Team activity (§4.1 4.1)

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ActivitySettingsScreen(repo: LeadRepository, onBack: () -> Unit) {
    var cfg by remember { mutableStateOf<JsonObject?>(null) }
    var version by remember { mutableIntStateOf(0) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    BackHandler(onBack = onBack)
    LaunchedEffect(Unit) {
        repo.settings().onSuccess { all ->
            val (v, ver) = all["activity"] ?: (JsonObject(emptyMap()) to 0)
            cfg = v
            version = ver
        }.onFailure { error = it.message }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.act_settings_title), onBack = onBack)
        val a = cfg
        if (a == null) {
            error?.let { Banner(it, c.danger, Modifier.padding(16.dp), icon = AtIcons.TriangleAlert) }
                ?: Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Column
        }
        fun bool(k: String, d: Boolean) = (a[k] as? JsonPrimitive)?.content?.toBooleanStrictOrNull() ?: d
        fun int(k: String, d: Int) = (a[k] as? JsonPrimitive)?.content?.toIntOrNull() ?: d
        fun edit(k: String, v: Any) {
            cfg = JsonObject(
                a + (
                    k to when (v) {
                        is Boolean -> JsonPrimitive(v)
                        is Int -> JsonPrimitive(v)
                        else -> JsonPrimitive(v.toString())
                    }
                    )
            )
            saved = false
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            RowGroup(
                rows = listOf(
                    {
                        ListLine(title = stringResource(S.string.act_set_count), sub = stringResource(S.string.act_set_count_d)) {
                            Switch(checked = bool("enabled", true), onCheckedChange = { edit("enabled", it) })
                        }
                    },
                    {
                        ListLine(title = stringResource(S.string.act_set_team_leads), sub = null) {
                            Switch(checked = bool("team_leads", true), onCheckedChange = { edit("team_leads", it) })
                        }
                    }
                )
            )
            CapText(stringResource(S.string.act_set_idle))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(5, 10, 15, 30).forEach { m ->
                    FilterPill(stringResource(S.string.act_minutes, m), selected = int("idle_minutes", 10) == m, onClick = {
                        edit("idle_minutes", m)
                    })
                }
            }
            CapText(stringResource(S.string.act_set_alert))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(30, 60, 120).forEach { m ->
                    FilterPill(stringResource(S.string.act_minutes, m), selected = int("alert_minutes", 60) == m, onClick = {
                        edit("alert_minutes", m)
                    })
                }
            }
            CapText(stringResource(S.string.act_set_keep))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(30, 90, 180).forEach { dd ->
                    FilterPill(stringResource(S.string.act_days, dd), selected = int("keep_days", 90) == dd, onClick = {
                        edit("keep_days", dd)
                    })
                }
            }
            Text(stringResource(S.string.act_set_hint), style = At.type.bodySmall, color = c.textMuted)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            if (saved) Banner(stringResource(S.string.act_saved), c.ok, icon = AtIcons.Check)
            Button(enabled = !busy, onClick = {
                busy = true
                error = null
                scope.launch {
                    val body = buildJsonObject {
                        put("enabled", bool("enabled", true))
                        put("team_leads", bool("team_leads", true))
                        put("idle_minutes", int("idle_minutes", 10))
                        put("alert_minutes", int("alert_minutes", 60))
                        put("keep_days", int("keep_days", 90))
                    }
                    repo.setSetting("activity", body, version).onSuccess {
                        saved = true
                        version += 1
                    }.onFailure { error = it.message }
                    busy = false
                }
            }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.common_save)) }
        }
    }
}
