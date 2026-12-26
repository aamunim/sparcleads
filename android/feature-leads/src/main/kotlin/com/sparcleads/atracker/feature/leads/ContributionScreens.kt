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
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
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
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ActivityText
import com.sparcleads.atracker.core.model.ContribPerson
import com.sparcleads.atracker.core.model.ContribStudent
import com.sparcleads.atracker.core.model.ContribStudentRow
import com.sparcleads.atracker.core.model.ContribSummary
import com.sparcleads.atracker.core.model.ReportMath
import com.sparcleads.atracker.core.model.ScoreWeek
import com.sparcleads.atracker.core.model.Scorecard
import com.sparcleads.atracker.core.model.Share
import com.sparcleads.atracker.core.model.ShareText
import com.sparcleads.atracker.core.model.latinDigits
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.CircleIconButton
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.SectionCard
import com.sparcleads.atracker.core.ui.StatTile
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.launch

/** This month, Last month, 90 days, This year, All (§4.3 1). */
internal fun contribPeriod(key: String, today: LocalDate): Pair<LocalDate, LocalDate> = when (key) {
    "lastmonth", "year" -> reportPeriod(key, today)
    "90" -> today.minusDays(89) to today
    "all" -> today.minusYears(10).plusDays(1) to today
    else -> today.withDayOfMonth(1) to today
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ContribPeriods(period: String, onPick: (String) -> Unit) {
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        listOf(
            "month" to S.string.act_month,
            "lastmonth" to S.string.rep_last_month,
            "90" to S.string.con_90_days,
            "year" to S.string.rep_this_year,
            "all" to S.string.con_all
        ).forEach { (k, t) -> FilterPill(stringResource(t), selected = period == k, onClick = { onPick(k) }) }
    }
}

/** A bar split by person, in the order given. */
@Composable
private fun ShareBar(shares: List<Share>) {
    val c = At.colors
    val tones = listOf(c.primary, c.ok.fg, c.warn.fg, c.info.fg, c.danger.fg)
    Row(Modifier.fillMaxWidth().height(8.dp).clip(AtShape.chip).background(c.outline)) {
        shares.forEachIndexed { i, s ->
            if (s.share > 0) Box(Modifier.weight(s.share.toFloat()).fillMaxHeight().background(tones[i % tones.size]))
        }
        val left = 1f - shares.sumOf { it.share }.toFloat()
        if (left > 0.001f) Box(Modifier.weight(left).fillMaxHeight())
    }
}

@Composable
private fun Loading(error: String?) {
    val c = At.colors
    error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
        ?: Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
}

// ---------------------------------------------------------------- index (§4.3 1)

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ContributionScreen(repo: LeadRepository, zone: ZoneId, onStudent: (String) -> Unit, onPerson: (String) -> Unit, onBack: () -> Unit) {
    var period by rememberSaveable { mutableStateOf("month") }
    var search by rememberSaveable { mutableStateOf("") }
    var status by rememberSaveable { mutableStateOf("all") }
    var sum by remember { mutableStateOf<ContribSummary?>(null) }
    var rows by remember { mutableStateOf<List<ContribStudentRow>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var exporting by remember { mutableStateOf(false) }
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    BackHandler(onBack = onBack)
    val (from, to) = contribPeriod(period, LocalDate.now(zone))
    val shown = rows?.filter { status == "all" || it.method == status || (status == "manual" && it.method == "ai") }
    if (exporting) {
        ContributionExport(sum, shown.orEmpty(), from, to, zone, onDismiss = { exporting = false }) { t, format ->
            exporting = false
            scope.launch { ReportExport.share(context, t, "contribution-$from-$to", format) }
        }
    }
    LaunchedEffect(from, to) {
        sum = null
        error = null
        repo.contribSummary(from.toString(), to.toString()).onSuccess { sum = it }.onFailure { error = it.message }
    }
    LaunchedEffect(from, to, search) {
        rows = null
        repo.contribStudents(from.toString(), to.toString(), search.trim().ifEmpty { null }, null).onSuccess { rows = it }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.con_title), onBack = onBack) {
            if (sum != null && !shown.isNullOrEmpty()) {
                IconAction(AtIcons.Download, stringResource(S.string.con_export), onClick = { exporting = true })
            }
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            ContribPeriods(period) { period = it }
            val s = sum
            if (s == null) {
                Loading(error)
                return@Column
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                StatTile(s.admissions.toString(), stringResource(S.string.con_admissions), Modifier.weight(1f))
                StatTile(s.workedOut.toString(), stringResource(S.string.con_worked_out), Modifier.weight(1f))
                StatTile(s.byHand.toString(), stringResource(S.string.con_by_hand), Modifier.weight(1f))
                StatTile(s.waiting.toString(), stringResource(S.string.con_no_work), Modifier.weight(1f))
            }
            SectionCard(stringResource(S.string.con_each_person)) {
                if (s.people.isEmpty()) Text(stringResource(S.string.rep_nothing), style = At.type.bodySmall, color = c.textMuted)
                val max = s.people.maxOfOrNull { it.worth } ?: 0.0
                s.people.forEach { p ->
                    Column(
                        Modifier.fillMaxWidth().clip(AtShape.control).clickable { onPerson(p.userId) }.padding(vertical = 4.dp),
                        verticalArrangement = Arrangement.spacedBy(2.dp)
                    ) {
                        Row {
                            Text(p.name, style = At.type.body, modifier = Modifier.weight(1f))
                            Text(
                                stringResource(S.string.con_worth_x, "%.2f".format(p.worth), p.tookPart),
                                style = At.type.label,
                                color = c.textMuted
                            )
                        }
                        Box(Modifier.fillMaxWidth().height(8.dp).clip(AtShape.chip).background(c.outline)) {
                            Box(
                                Modifier.fillMaxHeight().fillMaxWidth(if (max == 0.0) 0f else (p.worth / max).toFloat())
                                    .clip(AtShape.chip).background(c.primary)
                            )
                        }
                    }
                }
            }
            if (s.bySource.isNotEmpty() || s.byCourse.isNotEmpty()) {
                SectionCard(stringResource(S.string.con_leaders)) {
                    if (s.bySource.isNotEmpty()) CapText(stringResource(S.string.con_by_source))
                    s.bySource.forEach {
                        Text(
                            localName(it.name, it.nameBn) + " · " + it.count + (it.leader?.let { l -> " · 🥇 $l" } ?: ""),
                            style = At.type.body
                        )
                    }
                    if (s.byCourse.isNotEmpty()) CapText(stringResource(S.string.con_by_course))
                    s.byCourse.forEach {
                        Text(
                            localName(it.name, it.nameBn) + " · " + it.count + (it.leader?.let { l -> " · 🥇 $l" } ?: ""),
                            style = At.type.body
                        )
                    }
                }
            }
            CapText(stringResource(S.string.con_every_student))
            OutlinedTextField(
                search,
                { search = it },
                Modifier.fillMaxWidth(),
                placeholder = { Text(stringResource(S.string.con_search)) },
                singleLine = true
            )
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(
                    "all" to S.string.con_all,
                    "auto" to S.string.con_worked_out,
                    "manual" to S.string.con_by_hand,
                    "none" to S.string.con_no_work
                ).forEach { (k, t) -> FilterPill(stringResource(t), selected = status == k, onClick = { status = k }) }
            }
            if (shown == null) {
                Loading(null)
            } else {
                if ((rows?.size ?: 0) >= 500) Banner(stringResource(S.string.con_newest_500), c.info, icon = AtIcons.Info)
                if (shown.isEmpty()) Text(stringResource(S.string.rep_nothing), style = At.type.bodySmall, color = c.textMuted)
                shown.forEach { r ->
                    AtCard(onClick = { onStudent(r.leadId) }) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text(r.name, style = At.type.name)
                                Text(
                                    listOfNotNull(
                                        r.studentRef,
                                        r.course?.let { localName(it, r.courseBn) },
                                        LeadTime.dayTime(r.admittedAt, zone)
                                    ).joinToString(" · "),
                                    style = At.type.bodySmall,
                                    color = c.textMuted
                                )
                            }
                            if (r.method == "manual") Pill(stringResource(S.string.con_set_by_hand), c.info, bold = false)
                            if (r.method == "ai") Pill("✨ AI", c.info, bold = false)
                        }
                        ShareBar(r.shares)
                        Text(
                            r.shares.joinToString(" · ") {
                                it.name + " " + ShareText.pct(it.share)
                            }.ifEmpty { stringResource(S.string.con_no_work) },
                            style = At.type.bodySmall,
                            color = c.textMuted
                        )
                    }
                }
            }
        }
    }
}

/** The students on the screen as a file (D357): a row for each person's share; Excel gets a second sheet with the people. */
@Composable
private fun ContributionExport(
    sum: ContribSummary?,
    list: List<ContribStudentRow>,
    from: LocalDate,
    to: LocalDate,
    zone: ZoneId,
    onDismiss: () -> Unit,
    onPick: (ReportTable, String) -> Unit
) {
    val bn = LocalConfiguration.current.locales[0].language == "bn"
    val how = mapOf(
        "auto" to stringResource(S.string.con_worked_out),
        "manual" to stringResource(S.string.con_by_hand),
        "ai" to "AI"
    )
    val none = stringResource(S.string.con_no_work)
    val header = listOf(
        S.string.con_h_student,
        S.string.con_h_ref,
        S.string.con_h_course,
        S.string.con_h_date,
        S.string.con_h_how,
        S.string.con_h_person,
        S.string.con_h_share
    ).map { stringResource(it) }
    val people = ReportTable(
        stringResource(S.string.con_each_person),
        "",
        listOf(S.string.con_h_person, S.string.con_worth, S.string.con_took_part).map { stringResource(it) },
        sum?.people.orEmpty().map { listOf(it.name, it.worth, it.tookPart) }
    )
    val title = stringResource(S.string.con_export_title, from.toString(), to.toString())
    val students = ReportTable(title, "", header, ShareText.exportRows(list, zone, bn, how, none), listOf(people))
    ExportDialog(onDismiss = onDismiss) { onPick(students, it) }
}

// ---------------------------------------------------------------- one student (§4.3 2)

@Composable
fun ContributionStudentScreen(repo: LeadRepository, leadId: String, zone: ZoneId, onOpenLead: (String) -> Unit, onBack: () -> Unit) {
    var data by remember { mutableStateOf<ContribStudent?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var editing by remember { mutableStateOf(false) }
    var reload by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    BackHandler(onBack = onBack)
    LaunchedEffect(leadId, reload) {
        repo.contribStudent(leadId).onSuccess { data = it }.onFailure { error = it.message }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(data?.name ?: stringResource(S.string.con_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            val d = data
            if (d == null) {
                Loading(error)
                return@Column
            }
            AtCard(onClick = { onOpenLead(d.leadId) }) {
                Text(d.name, style = At.type.name)
                Text(
                    listOfNotNull(
                        d.studentRef,
                        d.course,
                        LeadTime.dayTime(d.admittedAt, zone)?.let {
                            stringResource(S.string.con_admitted_on, it)
                        }
                    )
                        .joinToString(" · "),
                    style = At.type.bodySmall,
                    color = c.textMuted
                )
                Text(stringResource(S.string.con_open), style = At.type.label, color = c.primary)
            }
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            SectionCard(
                stringResource(
                    when (d.shares.method) {
                        "manual" -> S.string.con_shares_by_hand
                        "ai" -> S.string.credit_shares_by_ai
                        else -> S.string.con_shares_worked_out
                    }
                ),
                action = if (d.canSet) stringResource(S.string.con_set_by_hand) else null,
                onAction = { editing = true }
            ) {
                ShareBar(d.shares.shares)
                if (d.shares.shares.isEmpty()) Text(stringResource(S.string.con_no_work), style = At.type.bodySmall, color = c.textMuted)
                d.shares.shares.forEach { s ->
                    Column {
                        Row {
                            Text(s.name, style = At.type.name, modifier = Modifier.weight(1f))
                            Text(ShareText.pct(s.share), style = At.type.name)
                        }
                        s.reason?.takeIf { it.isNotBlank() }?.let { Text(it, style = At.type.bodySmall, color = c.textMuted) }
                    }
                }
                if (d.shares.method ==
                    "auto"
                ) {
                    Text(stringResource(S.string.con_how_worked_out), style = At.type.bodySmall, color = c.textMuted)
                }
                if (d.shares.method == "manual" && d.canSet) {
                    TextButton(onClick = {
                        scope.launch {
                            repo.contribSetManual(d.leadId, emptyMap()).onSuccess { reload++ }.onFailure { error = it.message }
                        }
                    }) { Text(stringResource(S.string.con_work_out_again)) }
                }
            }
            AiCreditPart(repo, d.leadId, onChanged = { reload++ })
            SectionCard(stringResource(S.string.con_who_did_what)) {
                if (d.timeline.isEmpty()) Text(stringResource(S.string.rep_nothing), style = At.type.bodySmall, color = c.textMuted)
                d.timeline.forEach { e ->
                    val what = when (e.kind) {
                        "call" -> (if (e.channel == "whatsapp") "💬 " else "📞 ") +
                            (if (e.outcome == "connected") ActivityText.duration(e.sec ?: 0) else e.outcome.orEmpty())
                        "note", "note_added" -> "📝 " + stringResource(S.string.con_ev_note)
                        "stage" -> "➡️ " + stringResource(S.string.con_ev_stage)
                        "visit_done" -> "🏫 " + stringResource(S.string.con_ev_visit)
                        "admitted" -> "🎓 " + stringResource(S.string.act_admitted)
                        "created" -> "➕ " + stringResource(S.string.con_ev_added)
                        else -> e.kind
                    }
                    Text("${LeadTime.dayTime(e.at, zone).orEmpty()} · ${e.who} · $what", style = At.type.bodySmall)
                }
            }
        }
    }
    val d = data
    if (editing && d != null) {
        ShareDialog(d, onDismiss = { editing = false }, onSave = { percents ->
            scope.launch {
                repo.contribSetManual(d.leadId, percents).onSuccess {
                    editing = false
                    reload++
                }.onFailure { error = it.message }
            }
        })
    }
}

@Composable
private fun ShareDialog(d: ContribStudent, onDismiss: () -> Unit, onSave: (Map<String, Int>) -> Unit) {
    // everyone who worked on the lead, starting from the current shares
    val people = (d.shares.shares.map { it.userId to it.name } + d.work.map { it.userId to it.name }).distinctBy { it.first }
    val start = ShareText.percents(people.map { p -> d.shares.shares.firstOrNull { it.userId == p.first }?.share ?: 0.0 })
    val values =
        remember {
            mutableStateMapOf<String, String>().apply {
                people.forEachIndexed { i, p -> put(p.first, start.getOrElse(i) { 0 }.toString()) }
            }
        }
    val total = values.values.sumOf { it.toIntOrNull() ?: 0 }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(S.string.con_set_by_hand)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                people.forEach { (id, name) ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(name, modifier = Modifier.weight(1f))
                        OutlinedTextField(
                            values[id].orEmpty(),
                            { v -> values[id] = v.latinDigits().filter { it.isDigit() }.take(3) },
                            Modifier.padding(start = 8.dp).fillMaxWidth(0.4f),
                            suffix = { Text("%") },
                            singleLine = true,
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number)
                        )
                    }
                }
                Text(
                    stringResource(S.string.con_total_x, total),
                    color = if (total == 100) At.colors.ok.fg else At.colors.danger.fg,
                    style = At.type.label
                )
            }
        },
        confirmButton = {
            TextButton(enabled = total == 100, onClick = { onSave(values.mapValues { it.value.toIntOrNull() ?: 0 }) }) {
                Text(stringResource(S.string.common_save))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) } }
    )
}

// ---------------------------------------------------------------- one person (§4.3 3)

@Composable
fun ContributionPersonScreen(repo: LeadRepository, userId: String, zone: ZoneId, onStudent: (String) -> Unit, onBack: () -> Unit) {
    var period by rememberSaveable { mutableStateOf("year") }
    var data by remember { mutableStateOf<ContribPerson?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = onBack)
    val (from, to) = contribPeriod(period, LocalDate.now(zone))
    LaunchedEffect(userId, from, to) {
        data = null
        repo.contribPerson(userId, from.toString(), to.toString()).onSuccess { data = it }.onFailure { error = it.message }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(data?.name ?: stringResource(S.string.act_person), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            ContribPeriods(period) { period = it }
            val d = data
            if (d == null) {
                Loading(error)
                return@Column
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                StatTile("%.2f".format(d.worth), stringResource(S.string.con_worth), Modifier.weight(1f))
                StatTile(d.tookPart.toString(), stringResource(S.string.con_took_part), Modifier.weight(1f))
                StatTile(d.biggest.toString(), stringResource(S.string.con_biggest), Modifier.weight(1f))
                StatTile(ShareText.pct(d.avgShare), stringResource(S.string.con_avg_share), Modifier.weight(1f))
            }
            if (d.months.isNotEmpty()) {
                SectionCard(stringResource(S.string.con_by_month)) {
                    val max = d.months.maxOf { it.worth }
                    d.months.forEach { m ->
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(m.month, style = At.type.label, modifier = Modifier.fillMaxWidth(0.22f))
                            Box(Modifier.weight(1f).height(8.dp).clip(AtShape.chip).background(c.outline)) {
                                Box(
                                    Modifier.fillMaxHeight().fillMaxWidth(if (max == 0.0) 0f else (m.worth / max).toFloat())
                                        .clip(AtShape.chip).background(c.primary)
                                )
                            }
                            Text("%.2f".format(m.worth), style = At.type.label, color = c.textMuted)
                        }
                    }
                }
            }
            d.rows.forEach { r ->
                AtCard(onClick = { onStudent(r.leadId) }) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(r.name, style = At.type.name)
                            Text(
                                listOfNotNull(r.studentRef, LeadTime.dayTime(r.admittedAt, zone)).joinToString(" · "),
                                style = At.type.bodySmall,
                                color = c.textMuted
                            )
                        }
                        Pill(
                            if (r.place ==
                                1
                            ) {
                                stringResource(S.string.con_biggest_pill)
                            } else {
                                stringResource(S.string.con_place_x, r.place, r.people)
                            },
                            if (r.place == 1) c.ok else c.neutral,
                            bold = false
                        )
                    }
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Box(Modifier.weight(1f).height(8.dp).clip(AtShape.chip).background(c.outline)) {
                            Box(Modifier.fillMaxHeight().fillMaxWidth(r.share.toFloat()).clip(AtShape.chip).background(c.primary))
                        }
                        Text(ShareText.pct(r.share), style = At.type.label)
                    }
                }
            }
        }
    }
}

// ---------------------------------------------------------------- weekly scorecard (§4.4)

@Composable
fun ScorecardScreen(repo: LeadRepository, zone: ZoneId, onBack: () -> Unit) {
    // null = last week; otherwise any day of the week shown
    var day by rememberSaveable { mutableStateOf<String?>(null) }
    var data by remember { mutableStateOf<Scorecard?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = onBack)
    LaunchedEffect(day) {
        data = null
        error = null
        repo.scorecard(day).onSuccess { data = it }.onFailure { error = it.message }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.sc_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            val d = data
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                CircleIconButton(AtIcons.ChevronLeft, stringResource(S.string.sc_earlier), {
                    d?.let { day = LocalDate.parse(it.week).minusDays(7).toString() }
                })
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(
                        when {
                            d == null -> "…"
                            LocalDate.parse(d.week).plusDays(7).toString() == d.thisWeek -> stringResource(S.string.sc_last_week)
                            d.week == d.thisWeek -> stringResource(S.string.sc_this_week)
                            else -> d.week
                        },
                        style = At.type.name
                    )
                    Text(
                        d?.let { stringResource(S.string.sc_range, it.week, it.weekEnd) } ?: "",
                        style = At.type.bodySmall,
                        color = c.textMuted
                    )
                }
                val canNext = d != null && d.week < d.thisWeek
                CircleIconButton(AtIcons.ChevronRight, stringResource(S.string.sc_later), {
                    if (canNext) d?.let { day = LocalDate.parse(it.week).plusDays(7).toString() }
                })
            }
            if (d == null) {
                Loading(error)
                return@Column
            }
            if (d.people.isEmpty()) {
                Text(stringResource(S.string.sc_empty), style = At.type.bodySmall, color = c.textMuted)
                return@Column
            }
            if (d.people.size > 1) {
                SectionCard(stringResource(S.string.rep_whole_team)) { WeekTiles(d.total.now, d.total.before) }
            }
            d.people.forEachIndexed { i, p ->
                AtCard {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        val medal = if (p.now.admitted > 0) listOf("🥇 ", "🥈 ", "🥉 ").getOrNull(i).orEmpty() else ""
                        Text(medal + p.name, style = At.type.name, modifier = Modifier.weight(1f))
                    }
                    WeekTiles(p.now, p.before)
                    val n = p.now
                    Text(
                        listOfNotNull(
                            n.firstCallMin?.let { stringResource(S.string.sc_first_call, ActivityText.duration(it * 60)) },
                            if (n.fuDue > 0) stringResource(S.string.sc_fu_missed, n.fuMissed, n.fuDue) else null
                        ).joinToString(" · "),
                        style = At.type.bodySmall,
                        color = c.textMuted
                    )
                }
            }
        }
    }
}

@Composable
private fun WeekTiles(n: ScoreWeek, b: ScoreWeek) {
    val c = At.colors

    @Composable
    fun tile(value: String, diff: String, label: String, modifier: Modifier) =
        StatTile(value, "$label\n$diff", modifier, valueColor = if (diff.startsWith("−")) c.danger.fg else c.text)
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            tile(n.leads.toString(), ShareText.diff(n.leads, b.leads), stringResource(S.string.sc_leads), Modifier.weight(1f))
            tile(n.calls.toString(), ShareText.diff(n.calls, b.calls), stringResource(S.string.act_calls), Modifier.weight(1f))
            tile(
                n.connected.toString(),
                ShareText.diff(n.connected, b.connected),
                stringResource(S.string.act_answered),
                Modifier.weight(1f)
            )
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            tile(n.admitted.toString(), ShareText.diff(n.admitted, b.admitted), stringResource(S.string.act_admitted), Modifier.weight(1f))
            val d = n.taken - b.taken
            StatTile(
                ReportMath.shortTaka(n.taken),
                stringResource(S.string.home_tile_taken) + "\n" + (if (d >= 0) "+" else "−") + ReportMath.shortTaka(kotlin.math.abs(d)),
                Modifier.weight(2f),
                valueColor = if (d < 0) c.danger.fg else c.text
            )
        }
    }
}
