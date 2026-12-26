package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.AcademicYear
import com.sparcleads.atracker.core.model.Csv
import com.sparcleads.atracker.core.model.DuplicatePair
import com.sparcleads.atracker.core.model.LeadReferrer
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.ReferralSettings
import com.sparcleads.atracker.core.model.ReferrerColumn
import com.sparcleads.atracker.core.model.ReferrerImportResult
import com.sparcleads.atracker.core.model.ReferrerPick
import com.sparcleads.atracker.core.model.RewardTier
import com.sparcleads.atracker.core.model.TopReferrer
import com.sparcleads.atracker.core.model.latinDigits
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSearchField
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.core.ui.TextButton
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive

// ---------------------------------------------------------------------------
// Top referrers (§6.2 13.12)
// ---------------------------------------------------------------------------

@Composable
fun TopReferrersScreen(repo: LeadRepository, zone: ZoneId, onOpen: (String) -> Unit, onBack: () -> Unit) {
    var period by remember { mutableStateOf("month") }
    var rows by remember { mutableStateOf<List<TopReferrer>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = onBack)
    LaunchedEffect(period) {
        rows = null
        val today = LocalDate.now(zone)
        val from = when (period) {
            "month" -> today.withDayOfMonth(1)
            "year" -> today.withDayOfYear(1)
            else -> null
        }
        repo.referrersTop(from?.toString(), null).onSuccess { rows = it }.onFailure { error = it.message }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.ref_top_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Segmented(
                listOf(
                    "month" to stringResource(S.string.ref_this_month),
                    "year" to stringResource(S.string.ref_this_year),
                    "all" to stringResource(S.string.ref_all_time)
                ),
                period,
                { period = it }
            )
            Text(stringResource(S.string.ref_top_hint), style = At.type.bodySmall, color = c.textMuted)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            val r = rows
            if (r == null) {
                Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            } else if (r.isEmpty()) {
                EmptyState(stringResource(S.string.ref_top_empty), icon = AtIcons.Star)
            } else {
                r.forEachIndexed { i, t ->
                    val medal = when (i) {
                        0 -> "🥇 "
                        1 -> "🥈 "
                        2 -> "🥉 "
                        else -> "${i + 1}. "
                    }
                    ListLine(
                        medal + t.name,
                        stringResource(S.string.ref_top_line, t.referrals, t.leads, t.admitted) +
                            (t.course?.let { " · $it" } ?: ""),
                        onClick = { onOpen(t.id) }
                    )
                }
            }
        }
    }
}

// ---------------------------------------------------------------------------
// Import (§6.2 13.6, reduced): from admitted applicants, or a CSV file
// ---------------------------------------------------------------------------

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ReferrerImportScreen(repo: LeadRepository, lookups: Lookups, onBack: () -> Unit) {
    var years by remember { mutableStateOf<List<AcademicYear>>(emptyList()) }
    var year by remember { mutableStateOf<String?>(null) }
    var yearCourse by remember { mutableStateOf<String?>(null) }
    var preview by remember { mutableStateOf<Int?>(null) }
    var done by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var header by remember { mutableStateOf<List<String>>(emptyList()) }
    var fileRows by remember { mutableStateOf<List<List<String>>>(emptyList()) }
    val mapping = remember { mutableStateMapOf<ReferrerColumn, Int>() }
    var fileCourse by remember { mutableStateOf<String?>(null) }
    var update by remember { mutableStateOf(false) }
    var result by remember { mutableStateOf<ReferrerImportResult?>(null) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val bangla = LocalConfiguration.current.locales[0].language == "bn"
    val addedText = stringResource(S.string.ref_from_admitted_done)
    BackHandler(onBack = onBack)
    LaunchedEffect(Unit) { repo.academicYears().onSuccess { years = it } }
    LaunchedEffect(year, yearCourse) {
        preview = null
        val y = year ?: return@LaunchedEffect
        repo.referrersFromAdmitted(y, yearCourse, true).onSuccess { preview = it["count"]?.jsonPrimitive?.intOrNull }
            .onFailure { error = it.message }
    }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            val parsed = withContext(Dispatchers.IO) {
                runCatching { Csv.parse(context.contentResolver.openInputStream(uri)!!.use { it.readBytes().decodeToString() }) }
            }
            val all = parsed.getOrElse {
                error = it.message
                return@launch
            }
            if (all.size < 2) {
                error = context.getString(S.string.ref_file_empty)
                return@launch
            }
            header = all.first()
            fileRows = all.drop(1).take(5000)
            mapping.clear()
            mapping.putAll(ReferrerColumn.guess(header))
            result = null
        }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.ref_import_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            CapText(stringResource(S.string.ref_from_admitted))
            AtCard(Modifier.fillMaxWidth()) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(stringResource(S.string.ref_from_admitted_hint), style = At.type.bodySmall, color = c.textMuted)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        years.forEach { y -> FilterChip(selected = year == y.id, onClick = { year = y.id }, label = { Text(y.label) }) }
                    }
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        FilterChip(selected = yearCourse == null, onClick = { yearCourse = null }, label = {
                            Text(stringResource(S.string.ref_all_courses))
                        })
                        lookups.courses.forEach { co ->
                            FilterChip(selected = yearCourse == co.id, onClick = { yearCourse = co.id }, label = {
                                Text(if (bangla && !co.nameBn.isNullOrBlank()) co.nameBn!! else co.name)
                            })
                        }
                    }
                    done?.let { Banner(it, c.ok, icon = AtIcons.CircleCheck) }
                    val y = year
                    if (y != null && preview != null) {
                        Button(enabled = !busy && (preview ?: 0) > 0, onClick = {
                            busy = true
                            scope.launch {
                                repo.referrersFromAdmitted(y, yearCourse, false).onSuccess {
                                    done = addedText.format(it["added"]?.jsonPrimitive?.intOrNull ?: 0)
                                    preview = 0
                                }.onFailure { error = it.message }
                                busy = false
                            }
                        }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.ref_make_n, preview ?: 0)) }
                    }
                }
            }
            CapText(stringResource(S.string.ref_from_file))
            AtCard(Modifier.fillMaxWidth()) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(stringResource(S.string.ref_from_file_hint), style = At.type.bodySmall, color = c.textMuted)
                    OutlinedButton(onClick = { picker.launch(arrayOf("text/*", "text/csv", "text/comma-separated-values")) }) {
                        Text(stringResource(S.string.ref_pick_file))
                    }
                    if (fileRows.isNotEmpty()) {
                        Text(stringResource(S.string.ref_file_rows, fileRows.size), style = At.type.body, color = c.text)
                        ReferrerColumn.entries.forEach { col ->
                            val idx = mapping[col]
                            ListLine(columnLabel(col), idx?.let { header.getOrNull(it) } ?: stringResource(S.string.ref_not_in_file))
                        }
                        if (mapping[ReferrerColumn.NAME] ==
                            null
                        ) {
                            Banner(stringResource(S.string.ref_need_name), c.danger, icon = AtIcons.TriangleAlert)
                        }
                        CapText(stringResource(S.string.ref_course_all_rows))
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            FilterChip(selected = fileCourse == null, onClick = { fileCourse = null }, label = {
                                Text(stringResource(S.string.ref_course_from_file))
                            })
                            lookups.courses.forEach { co ->
                                FilterChip(selected = fileCourse == co.id, onClick = { fileCourse = co.id }, label = {
                                    Text(if (bangla && !co.nameBn.isNullOrBlank()) co.nameBn!! else co.name)
                                })
                            }
                        }
                        Toggle(stringResource(S.string.ref_fill_in), update) { update = it }
                        Button(enabled = !busy && mapping[ReferrerColumn.NAME] != null, onClick = {
                            busy = true
                            scope.launch {
                                repo.referrersImport(ReferrerColumn.rows(fileRows, mapping.toMap()), fileCourse, update)
                                    .onSuccess { result = it }.onFailure { error = it.message }
                                busy = false
                            }
                        }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.ref_import_n, fileRows.size)) }
                    }
                    result?.let { r ->
                        Banner(
                            stringResource(S.string.ref_import_done, r.added, r.updated, r.there, r.failed),
                            c.ok,
                            icon = AtIcons.CircleCheck
                        )
                        r.errors.forEach { e ->
                            Text(
                                stringResource(S.string.ref_row_error, e.row, importErrorLabel(e.error)),
                                style = At.type.bodySmall,
                                color = c.danger.fg
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun columnLabel(col: ReferrerColumn): String = stringResource(
    when (col) {
        ReferrerColumn.NAME -> S.string.ref_f_name
        ReferrerColumn.PHONE -> S.string.ref_f_phone
        ReferrerColumn.WHATSAPP -> S.string.ref_f_wa
        ReferrerColumn.PASSING_YEAR -> S.string.ref_f_year
        ReferrerColumn.SESSION -> S.string.ref_f_session
        ReferrerColumn.STUDENT_REF -> S.string.ref_f_roll
        ReferrerColumn.COURSE -> S.string.ref_f_course
    }
)

@Composable
private fun importErrorLabel(e: String): String = stringResource(
    when (e) {
        "name" -> S.string.ref_err_name
        "course" -> S.string.ref_err_course
        else -> S.string.ref_err_phone
    }
)

// ---------------------------------------------------------------------------
// Duplicates (§6.2 13.7, reduced)
// ---------------------------------------------------------------------------

@Composable
fun ReferrerDuplicatesScreen(repo: LeadRepository, onBack: () -> Unit) {
    var rows by remember { mutableStateOf<List<DuplicatePair>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var merging by remember { mutableStateOf<DuplicatePair?>(null) }
    val scope = rememberCoroutineScope()
    BackHandler(onBack = onBack)
    LaunchedEffect(reload) { repo.referrerDuplicates().onSuccess { rows = it }.onFailure { error = it.message } }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.ref_dup_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Text(stringResource(S.string.ref_dup_hint), style = At.type.bodySmall, color = c.textMuted)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            val r = rows
            if (r == null) {
                Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            } else if (r.isEmpty()) {
                EmptyState(stringResource(S.string.ref_dup_none), icon = AtIcons.CircleCheck)
            }
            r?.forEach { p ->
                AtCard(Modifier.fillMaxWidth()) {
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        listOf(p.a, p.b).forEach { x ->
                            ListLine(
                                x.name,
                                listOfNotNull(x.phone, stringResource(S.string.ref_n_referred_x, x.referrals)).joinToString(" · ")
                            )
                        }
                        Button(onClick = { merging = p }, modifier = Modifier.fillMaxWidth()) {
                            Text(stringResource(S.string.ref_merge_into_x, p.keep.name))
                        }
                    }
                }
            }
        }
    }
    merging?.let { p ->
        val keep = p.keep
        val drop = if (keep.id == p.a.id) p.b else p.a
        AlertDialog(
            onDismissRequest = { merging = null },
            title = { Text(stringResource(S.string.ref_merge_q, keep.name, drop.name)) },
            confirmButton = {
                TextButton(onClick = {
                    merging = null
                    scope.launch { repo.referrerMerge(keep.id, drop.id).onSuccess { reload++ }.onFailure { error = it.message } }
                }) { Text(stringResource(S.string.ref_merge)) }
            },
            dismissButton = { TextButton(onClick = { merging = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
}

// ---------------------------------------------------------------------------
// Settings → Referrals (§6.1 12.3 items 1–3 and 10)
// ---------------------------------------------------------------------------

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ReferralSettingsScreen(repo: LeadRepository, lookups: Lookups, onBack: () -> Unit) {
    var loaded by remember { mutableStateOf(false) }
    var version by remember { mutableIntStateOf(0) }
    var rewardsOn by remember { mutableStateOf(false) }
    var amount by remember { mutableStateOf("") }
    val byCourse = remember { mutableStateMapOf<String, String>() }
    val tiers = remember { mutableStateListOf<Pair<String, String>>() }
    var thanksBn by remember { mutableStateOf("") }
    var thanksEn by remember { mutableStateOf("") }
    var linksOn by remember { mutableStateOf(true) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val bangla = LocalConfiguration.current.locales[0].language == "bn"
    BackHandler(onBack = onBack)
    LaunchedEffect(Unit) {
        repo.settings().onSuccess { all ->
            val (v, ver) = all["referrals"] ?: return@onSuccess
            val s = ReferralSettings.fromJson(v)
            version = ver
            rewardsOn = s.rewardsOn
            amount = s.amount.takeIf { it > 0 }?.toString() ?: ""
            byCourse.clear()
            s.byCourse.forEach { (k, a) -> byCourse[k] = a.toString() }
            tiers.clear()
            tiers.addAll(s.tiers.map { it.at.toString() to it.amount.toString() })
            thanksBn = s.thanksBn
            thanksEn = s.thanksEn
            linksOn = s.linksOn
            loaded = true
        }.onFailure { error = it.message }
    }
    LaunchedEffect(saved) {
        if (saved) {
            delay(3000)
            saved = false
        }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.ref_settings_title), onBack = onBack)
        if (!loaded) {
            error?.let { Banner(it, c.danger, Modifier.padding(16.dp), icon = AtIcons.TriangleAlert) }
                ?: Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Column
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            if (saved) Banner(stringResource(S.string.ref_saved), c.ok, icon = AtIcons.CircleCheck)
            Text(stringResource(S.string.ref_settings_who), style = At.type.bodySmall, color = c.textMuted)
            CapText(stringResource(S.string.ref_rewards_title))
            Toggle(stringResource(S.string.ref_rewards_on), rewardsOn, stringResource(S.string.ref_rewards_on_hint)) { rewardsOn = it }
            if (rewardsOn) {
                OutlinedTextField(
                    amount,
                    { amount = it.latinDigits().filter { ch -> ch.isDigit() }.take(7) },
                    label = { Text(stringResource(S.string.ref_amount)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    modifier = Modifier.fillMaxWidth()
                )
                CapText(stringResource(S.string.ref_by_course))
                lookups.courses.filter { it.isActive }.forEach { co ->
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(
                            if (bangla && !co.nameBn.isNullOrBlank()) co.nameBn!! else co.name,
                            style = At.type.body,
                            color = c.text,
                            modifier = Modifier.weight(1f)
                        )
                        OutlinedTextField(
                            byCourse[co.id] ?: "",
                            { v -> byCourse[co.id] = v.latinDigits().filter { ch -> ch.isDigit() }.take(7) },
                            placeholder = { Text(amount.ifBlank { "0" }) },
                            singleLine = true,
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                            modifier = Modifier.width(120.dp)
                        )
                    }
                }
                CapText(stringResource(S.string.ref_tiers))
                tiers.forEachIndexed { i, (at, amt) ->
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedTextField(
                            at,
                            { v -> tiers[i] = v.latinDigits().filter { ch -> ch.isDigit() }.take(4) to amt },
                            label = { Text(stringResource(S.string.ref_tier_at)) },
                            singleLine = true,
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                            modifier = Modifier.weight(1f)
                        )
                        OutlinedTextField(
                            amt,
                            { v -> tiers[i] = at to v.latinDigits().filter { ch -> ch.isDigit() }.take(7) },
                            label = { Text(stringResource(S.string.ref_tier_amount)) },
                            singleLine = true,
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                            modifier = Modifier.weight(1f)
                        )
                        IconAction(AtIcons.X, stringResource(S.string.ref_remove), onClick = { tiers.removeAt(i) })
                    }
                }
                if (tiers.size < 10) TextButton(onClick = { tiers.add("" to "") }) { Text(stringResource(S.string.ref_add_tier)) }
            }
            CapText(stringResource(S.string.ref_thanks_title))
            OutlinedTextField(thanksBn, { thanksBn = it.take(1000) }, label = { Text("বাংলা") }, modifier = Modifier.fillMaxWidth())
            OutlinedTextField(thanksEn, { thanksEn = it.take(1000) }, label = { Text("English") }, modifier = Modifier.fillMaxWidth())
            Text(stringResource(S.string.ref_thanks_hint), style = At.type.bodySmall, color = c.textMuted)
            CapText(stringResource(S.string.ref_links_title))
            Toggle(stringResource(S.string.ref_links_on), linksOn, stringResource(S.string.ref_links_hint)) { linksOn = it }
            Button(onClick = {
                error = null
                val s = ReferralSettings(
                    rewardsOn = rewardsOn,
                    amount = amount.toIntOrNull() ?: 0,
                    byCourse = byCourse.mapNotNull { (k, v) -> v.toIntOrNull()?.let { k to it } }.toMap(),
                    tiers = tiers.mapNotNull { (at, a) ->
                        val n = at.toIntOrNull()?.takeIf { it >= 2 } ?: return@mapNotNull null
                        RewardTier(n, a.toIntOrNull() ?: 0)
                    },
                    thanksBn = thanksBn,
                    thanksEn = thanksEn,
                    linksOn = linksOn
                )
                scope.launch {
                    repo.setSetting("referrals", s.toJson(), version).onSuccess {
                        version++
                        saved = true
                    }.onFailure { error = it.message }
                }
            }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.common_save)) }
        }
    }
}

// ---------------------------------------------------------------------------
// The lead page: "Referred by" (§6.2 13.8 "Alumni referral: <name>", one referrer per lead)
// ---------------------------------------------------------------------------

@Composable
fun LeadReferrerLine(repo: LeadRepository, leadId: String, onOpenReferrer: (String) -> Unit) {
    var info by remember(leadId) { mutableStateOf<LeadReferrer?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var picking by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(leadId, reload) { repo.leadReferrer(leadId).onSuccess { info = it } }
    val i = info ?: return
    if (i.referrer == null && !i.canSet) return
    val c = At.colors
    Column {
        error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
        ListLine(
            stringResource(S.string.ref_lead_by),
            i.referrer?.name ?: stringResource(S.string.ref_lead_none),
            onClick = i.referrer?.takeIf { i.canView }?.let { r -> { onOpenReferrer(r.id) } }
        ) {
            if (i.canSet) TextButton(onClick = { picking = true }) { Text(stringResource(S.string.ref_change)) }
        }
    }
    if (picking) {
        ReferrerPicker(repo, canClear = i.referrer != null, onDismiss = { picking = false }) { pick ->
            picking = false
            scope.launch { repo.setLeadReferrer(leadId, pick?.id).onSuccess { reload++ }.onFailure { error = it.message } }
        }
    }
}

@Composable
private fun ReferrerPicker(repo: LeadRepository, canClear: Boolean, onDismiss: () -> Unit, onPick: (ReferrerPick?) -> Unit) {
    var q by remember { mutableStateOf("") }
    var rows by remember { mutableStateOf<List<ReferrerPick>>(emptyList()) }
    LaunchedEffect(q) {
        if (q.isBlank()) {
            rows = emptyList()
            return@LaunchedEffect
        }
        delay(300)
        repo.referrersFind(q).onSuccess { rows = it }
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(S.string.ref_lead_by)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                AtSearchField(q, { q = it }, stringResource(S.string.ref_search))
                rows.forEach { r ->
                    ListLine(
                        r.name,
                        listOfNotNull(r.phone, r.course, r.passingYear?.toString()).joinToString(" · "),
                        onClick = { onPick(r) }
                    )
                }
                if (canClear) TextButton(onClick = { onPick(null) }) { Text(stringResource(S.string.ref_lead_clear)) }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) } }
    )
}
