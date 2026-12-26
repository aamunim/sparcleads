package com.sparcleads.atracker.feature.leads

import android.content.Context
import android.content.Intent
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.AdmissionTest
import com.sparcleads.atracker.core.model.ExternalApp
import com.sparcleads.atracker.core.model.LeadSelection
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.LotteriesPage
import com.sparcleads.atracker.core.model.Lottery
import com.sparcleads.atracker.core.model.LotteryEntry
import com.sparcleads.atracker.core.model.LotteryImportResult
import com.sparcleads.atracker.core.model.MeritPreview
import com.sparcleads.atracker.core.model.PortalImportResult
import com.sparcleads.atracker.core.model.TestCandidate
import com.sparcleads.atracker.core.model.TestsPage
import com.sparcleads.atracker.core.model.latinDigits
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.core.ui.Tone
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

// Selection before admission (§3.1 0.9.3): lotteries, admission tests with merit lists, and
// board / BTEB / university portal applications. Decisions D148–D151.

internal val PORTALS = listOf("board", "bteb", "nu", "university", "other")
internal val PORTAL_RESULTS = listOf("pending", "nominated", "not_nominated", "migrated_in", "migrated_out", "confirmed")

@Composable
internal fun portalLabel(p: String) = stringResource(
    when (p) {
        "board" -> S.string.sel_portal_board
        "bteb" -> S.string.sel_portal_bteb
        "nu" -> S.string.sel_portal_nu
        "university" -> S.string.sel_portal_university
        else -> S.string.sel_portal_other
    }
)

@Composable
internal fun portalResultLabel(r: String) = stringResource(
    when (r) {
        "nominated" -> S.string.sel_pr_nominated
        "not_nominated" -> S.string.sel_pr_not_nominated
        "migrated_in" -> S.string.sel_pr_migrated_in
        "migrated_out" -> S.string.sel_pr_migrated_out
        "confirmed" -> S.string.sel_pr_confirmed
        else -> S.string.sel_pr_pending
    }
)

@Composable
private fun portalResultTone(r: String): Tone = when (r) {
    "nominated", "migrated_in", "confirmed" -> At.colors.ok
    "not_nominated", "migrated_out" -> At.colors.danger
    else -> At.colors.neutral
}

@Composable
internal fun lotteryResultLabel(r: String) = stringResource(
    when (r) {
        "won" -> S.string.sel_lr_won
        "confirmed" -> S.string.sel_lr_confirmed
        "waitlist" -> S.string.sel_lr_waitlist
        "lost" -> S.string.sel_lr_lost
        "expired" -> S.string.sel_lr_expired
        "withdrawn" -> S.string.sel_lr_withdrawn
        else -> S.string.sel_lr_pending
    }
)

@Composable
private fun lotteryResultTone(r: String): Tone = when (r) {
    "won", "confirmed" -> At.colors.ok
    "waitlist" -> At.colors.warn
    "lost", "expired", "withdrawn" -> At.colors.danger
    else -> At.colors.neutral
}

@Composable
private fun statusLabel(s: String) = stringResource(
    when (s) {
        "imported" -> S.string.sel_s_imported
        "drawn" -> S.string.sel_s_drawn
        "published" -> S.string.sel_s_published
        "closed" -> S.string.sel_s_closed
        else -> S.string.sel_s_draft
    }
)

@Composable
internal fun meritLabel(s: String?) = stringResource(
    when (s) {
        "selected" -> S.string.sel_m_selected
        "waitlist" -> S.string.sel_m_waitlist
        "absent" -> S.string.sel_m_absent
        else -> S.string.sel_m_below
    }
)

/** "2027-01-10" → 5 pm that day in the institution's zone, as an ISO instant; null when not a date. */
internal fun dateAt(text: String, zone: ZoneId, hour: Int = 17): String? =
    runCatching { LocalDate.parse(text.trim()).atTime(hour, 0).atZone(zone).toInstant().toString() }.getOrNull()

/** Serials or rolls pasted one per line (commas and spaces also split). */
internal fun splitList(text: String): List<String> = text.split(Regex("[\\s,;]+")).map { it.trim() }.filter { it.isNotEmpty() }

/** "123456 nominated 2" per line (commas or tabs also split) → [{roll, result, round?}]. */
internal fun parsePortalRows(text: String): JsonArray = buildJsonArray {
    text.lines().map { it.trim() }.filter { it.isNotEmpty() }.forEach { line ->
        val parts = line.split(Regex("[\\s,;\\t]+"))
        if (parts.size >= 2) {
            add(
                buildJsonObject {
                    put("roll", parts[0])
                    put("result", parts[1].lowercase().replace('-', '_'))
                    parts.getOrNull(2)?.toIntOrNull()?.let { put("round", it) }
                }
            )
        }
    }
}

private fun shareLink(context: Context, title: String, url: String) {
    val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, "$title\n$url")
    runCatching { context.startActivity(Intent.createChooser(send, title)) }
}

internal fun marksText(v: Double?): String = num(v)

private fun num(d: Double?): String = d?.let { if (it % 1.0 == 0.0) it.toLong().toString() else it.toString() } ?: ""

@Composable
private fun ScreenFrame(title: String, subtitle: String?, onBack: () -> Unit, content: @Composable () -> Unit) {
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(title, onBack = onBack, subtitle = subtitle)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) { content() }
    }
}

/** A reason for a change after publishing (or a re-draw); at least 5 letters. */
@Composable
private fun ReasonAsk(title: String, busy: Boolean, error: String?, onOk: (String) -> Unit, onDismiss: () -> Unit) {
    var reason by remember { mutableStateOf("") }
    AtSheet(title = title, onDismiss = onDismiss, buttons = {
        OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
        Button(enabled = !busy && reason.trim().length >= 5, onClick = {
            onOk(reason.trim())
        }) { Text(stringResource(S.string.common_save)) }
    }) {
        OutlinedTextField(
            value = reason,
            onValueChange = { reason = it.take(300) },
            label = { Text(stringResource(S.string.sel_reason)) },
            modifier = Modifier.fillMaxWidth()
        )
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}

// ---------------------------------------------------------------------------------------------
// Settings → Lottery, tests & portals
// ---------------------------------------------------------------------------------------------

@Composable
fun SelectionScreen(
    repo: LeadRepository,
    lookups: Lookups,
    zone: ZoneId,
    onOpenLottery: (String) -> Unit,
    onOpenTest: (String) -> Unit,
    onOpenLead: (String) -> Unit,
    onBack: () -> Unit
) {
    var tab by rememberSaveable { mutableStateOf("lottery") }
    var lotteries by remember { mutableStateOf<LotteriesPage?>(null) }
    var tests by remember { mutableStateOf<TestsPage?>(null) }
    var apps by remember { mutableStateOf<com.sparcleads.atracker.core.model.ExternalAppsPage?>(null) }
    var portal by rememberSaveable { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var newLottery by remember { mutableStateOf(false) }
    var newTest by remember { mutableStateOf(false) }
    var importing by remember { mutableStateOf(false) }
    var reload by remember { mutableIntStateOf(0) }
    BackHandler(onBack = onBack)
    LaunchedEffect(tab, portal, reload) {
        error = null
        when (tab) {
            "lottery" -> repo.lotteries(null).onSuccess { lotteries = it }.onFailure { error = it.message }
            "test" -> repo.tests(null).onSuccess { tests = it }.onFailure { error = it.message }
            else -> repo.externalApps(portal, null).onSuccess { apps = it }.onFailure { error = it.message }
        }
    }
    val c = At.colors
    ScreenFrame(stringResource(S.string.sel_title), stringResource(S.string.sel_subtitle), onBack) {
        Segmented(
            listOf(
                "lottery" to stringResource(S.string.sel_tab_lottery),
                "test" to stringResource(S.string.sel_tab_test),
                "portal" to stringResource(S.string.sel_tab_portal)
            ),
            selected = tab,
            onSelect = { tab = it }
        )
        when (tab) {
            "lottery" -> {
                val page = lotteries
                if (page == null && error == null) Loading()
                if (page?.canManage == true) {
                    AtButton(stringResource(S.string.sel_lottery_new), { newLottery = true }, Modifier.fillMaxWidth(), icon = AtIcons.Plus)
                }
                if (page != null && page.rows.isEmpty()) EmptyState(stringResource(S.string.sel_lottery_none), icon = AtIcons.Sparkles)
                if (page != null && page.rows.isNotEmpty()) {
                    RowGroup(
                        rows = page.rows.map<Lottery, @Composable () -> Unit> { l ->
                            {
                                ListLine(
                                    title = l.name,
                                    sub = listOfNotNull(
                                        localName(l.course.orEmpty(), l.courseBn),
                                        l.year,
                                        stringResource(
                                            S.string.sel_lottery_counts,
                                            l.counts.entries,
                                            l.counts.won + l.counts.confirmed,
                                            l.counts.waitlist
                                        )
                                    ).joinToString(" · "),
                                    onClick = { onOpenLottery(l.id) }
                                ) { Pill(statusLabel(l.status), if (l.published) c.ok else c.neutral) }
                            }
                        }
                    )
                }
                Text(stringResource(S.string.sel_lottery_hint), style = At.type.bodySmall, color = c.textMuted)
            }
            "test" -> {
                val page = tests
                if (page == null && error == null) Loading()
                if (page?.canManage == true) {
                    AtButton(stringResource(S.string.sel_test_new), { newTest = true }, Modifier.fillMaxWidth(), icon = AtIcons.Plus)
                }
                if (page != null && page.rows.isEmpty()) EmptyState(stringResource(S.string.sel_test_none), icon = AtIcons.ListChecks)
                if (page != null && page.rows.isNotEmpty()) {
                    RowGroup(
                        rows = page.rows.map<AdmissionTest, @Composable () -> Unit> { t ->
                            {
                                ListLine(
                                    title = t.name,
                                    sub = listOfNotNull(
                                        localName(t.course.orEmpty(), t.courseBn),
                                        LeadTime.day(t.heldAt, zone),
                                        stringResource(S.string.sel_test_counts, t.counts.candidates, t.counts.marked)
                                    ).joinToString(" · "),
                                    onClick = { onOpenTest(t.id) }
                                ) { Pill(statusLabel(t.status), if (t.status == "published") c.ok else c.neutral) }
                            }
                        }
                    )
                }
            }
            else -> {
                PortalFilter(portal) { portal = it }
                val page = apps
                if (page == null && error == null) Loading()
                if (page?.canImport == true) {
                    AtButton(
                        stringResource(S.string.sel_portal_import),
                        { importing = true },
                        Modifier.fillMaxWidth(),
                        kind = ButtonKind.Outline,
                        icon = AtIcons.Upload
                    )
                }
                if (page != null && page.rows.isEmpty()) EmptyState(stringResource(S.string.sel_portal_none), icon = AtIcons.Landmark)
                if (page != null && page.rows.isNotEmpty()) {
                    RowGroup(
                        rows = page.rows.map<ExternalApp, @Composable () -> Unit> { a ->
                            {
                                ListLine(
                                    title = a.lead.orEmpty(),
                                    sub = listOfNotNull(
                                        portalLabel(a.portal) + (a.portalName?.let { " ($it)" } ?: ""),
                                        a.roll?.let { stringResource(S.string.sel_roll_n, it) },
                                        a.deadlineOn?.let { stringResource(S.string.sel_deadline_d, it) }
                                    ).joinToString(" · "),
                                    onClick = { onOpenLead(a.leadId) }
                                ) { Pill(portalResultLabel(a.result), portalResultTone(a.result)) }
                            }
                        }
                    )
                }
                Text(stringResource(S.string.sel_portal_hint), style = At.type.bodySmall, color = c.textMuted)
            }
        }
        error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
    }

    if (newLottery) {
        LotteryEditSheet(repo, lookups, zone, null, onSaved = {
            newLottery = false
            onOpenLottery(it)
        }, onDismiss = { newLottery = false })
    }
    if (newTest) {
        TestEditSheet(repo, lookups, zone, null, onSaved = {
            newTest = false
            onOpenTest(it)
        }, onDismiss = { newTest = false })
    }
    if (importing) {
        PortalImportSheet(repo, portal ?: "board", onDone = {
            importing = false
            reload++
        }, onDismiss = { importing = false })
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun PortalFilter(portal: String?, onPick: (String?) -> Unit) {
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        FilterPill(stringResource(S.string.sel_all), selected = portal == null, onClick = { onPick(null) })
        PORTALS.forEach { p -> FilterPill(portalLabel(p), selected = portal == p, onClick = { onPick(p) }) }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun PortalImportSheet(repo: LeadRepository, startPortal: String, onDone: () -> Unit, onDismiss: () -> Unit) {
    var portal by remember { mutableStateOf(startPortal) }
    var text by remember { mutableStateOf("") }
    var preview by remember { mutableStateOf<PortalImportResult?>(null) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val rows = parsePortalRows(text)
    AtSheet(title = stringResource(S.string.sel_portal_import), onDismiss = onDismiss, buttons = {
        OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
        Button(enabled = !busy && rows.isNotEmpty(), onClick = {
            busy = true
            scope.launch {
                val dry = preview == null
                repo.importPortalResults(portal, rows, dry).onSuccess {
                    if (dry) preview = it else onDone()
                }.onFailure { error = it.message }
                busy = false
            }
        }) { Text(stringResource(if (preview == null) S.string.sel_check else S.string.sel_apply)) }
    }) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            PORTALS.forEach { p ->
                FilterPill(portalLabel(p), selected = portal == p, onClick = {
                    portal = p
                    preview = null
                })
            }
        }
        OutlinedTextField(
            value = text,
            onValueChange = {
                text = it.take(200_000)
                preview = null
            },
            label = { Text(stringResource(S.string.sel_portal_paste)) },
            minLines = 5,
            modifier = Modifier.fillMaxWidth()
        )
        Text(stringResource(S.string.sel_portal_paste_hint), style = At.type.bodySmall, color = At.colors.textMuted)
        preview?.let { p ->
            Banner(
                stringResource(S.string.sel_portal_preview, p.matched, p.unmatched.size, p.conflicting.size, p.badResult.size),
                if (p.conflicting.isEmpty() && p.badResult.isEmpty()) At.colors.ok else At.colors.warn,
                icon = AtIcons.Info
            )
            if (p.unmatched.isNotEmpty()) {
                Text(stringResource(S.string.sel_unmatched, p.unmatched.take(20).joinToString(", ")), style = At.type.bodySmall)
            }
        }
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}

// ---------------------------------------------------------------------------------------------
// Lottery
// ---------------------------------------------------------------------------------------------

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun LotteryEditSheet(
    repo: LeadRepository,
    lookups: Lookups,
    zone: ZoneId,
    lottery: Lottery?,
    onSaved: (String) -> Unit,
    onDismiss: () -> Unit
) {
    val courses = lookups.courses.filter { it.isActive }
    var name by remember { mutableStateOf(lottery?.name.orEmpty()) }
    var courseId by remember { mutableStateOf(lottery?.courseId ?: courses.firstOrNull()?.id) }
    var source by remember { mutableStateOf(lottery?.source ?: "own") }
    var seats by remember { mutableStateOf(lottery?.seats?.toString().orEmpty()) }
    var confirmBy by remember {
        mutableStateOf(lottery?.confirmBy?.let { LeadTime.parse(it)?.atZone(zone)?.toLocalDate()?.toString() }.orEmpty())
    }
    var hours by remember { mutableStateOf((lottery?.confirmHours ?: 48).toString()) }
    // quotas typed as "Freedom fighter 2" per line
    var quotas by remember { mutableStateOf(lottery?.quotas?.joinToString("\n") { "${it.label} ${it.seats}" }.orEmpty()) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val locked = lottery?.published == true
    AtSheet(title = stringResource(if (lottery == null) S.string.sel_lottery_new else S.string.sel_edit), onDismiss = onDismiss, buttons = {
        OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
        Button(enabled = !busy && name.isNotBlank() && courseId != null && (seats.toIntOrNull() ?: 0) > 0, onClick = {
            busy = true
            error = null
            scope.launch {
                val row = buildJsonObject {
                    put("name", name.trim())
                    put("course_id", courseId)
                    put("source", source)
                    put("seats", seats.toInt())
                    put("confirm_by", if (confirmBy.isBlank()) null else dateAt(confirmBy, zone))
                    put("confirm_hours", hours.toIntOrNull() ?: 48)
                    put("quotas", quotaJson(quotas))
                }
                repo.saveLottery(lottery?.id, row).onSuccess { onSaved(it) }.onFailure { error = it.message }
                busy = false
            }
        }) { Text(stringResource(S.string.common_save)) }
    }) {
        OutlinedTextField(name, {
            name = it.take(120)
        }, label = { Text(stringResource(S.string.sel_name)) }, singleLine = true, modifier = Modifier.fillMaxWidth())
        if (lottery == null) {
            CapText(stringResource(S.string.sel_course))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                courses.forEach { co ->
                    FilterPill(localName(co.name, co.nameBn), selected = courseId == co.id, onClick = { courseId = co.id })
                }
            }
        }
        if (!locked) {
            Segmented(
                listOf("own" to stringResource(S.string.sel_source_own), "government" to stringResource(S.string.sel_source_gov)),
                selected = source,
                onSelect = { source = it }
            )
            OutlinedTextField(
                seats,
                { v -> seats = v.latinDigits().filter { it.isDigit() }.take(5) },
                label = { Text(stringResource(S.string.sel_seats)) },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                modifier = Modifier.fillMaxWidth()
            )
            OutlinedTextField(
                quotas,
                { quotas = it.take(1000) },
                label = { Text(stringResource(S.string.sel_quotas)) },
                minLines = 2,
                modifier = Modifier.fillMaxWidth()
            )
            Text(stringResource(S.string.sel_quotas_hint), style = At.type.bodySmall, color = At.colors.textMuted)
        }
        OutlinedTextField(
            confirmBy,
            { v -> confirmBy = v.latinDigits().filter { it.isDigit() || it == '-' }.take(10) },
            label = { Text(stringResource(S.string.sel_confirm_by)) },
            placeholder = { Text("2027-01-10") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        OutlinedTextField(
            hours,
            { v -> hours = v.latinDigits().filter { it.isDigit() }.take(3) },
            label = { Text(stringResource(S.string.sel_confirm_hours)) },
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
            modifier = Modifier.fillMaxWidth()
        )
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}

/** "Freedom fighter 2" per line → [{key, label, seats}]. */
internal fun quotaJson(text: String): JsonArray = buildJsonArray {
    val used = mutableSetOf<String>()
    text.lines().map { it.trim() }.filter { it.isNotEmpty() }.forEach { line ->
        val m = Regex("^(.*?)[\\s:,-]+(\\d+)$").find(line)
        val label = (m?.groupValues?.get(1) ?: line).trim()
        val seats = m?.groupValues?.get(2)?.toIntOrNull() ?: 0
        var key = label.lowercase().replace(Regex("[^a-z0-9]+"), "_").trim('_').take(26).ifEmpty { "quota" }
        if (!key.first().isLetter()) key = "q_$key"
        var k = key
        var n = 2
        while (!used.add(k)) k = "${key}_${n++}"
        add(
            buildJsonObject {
                put("key", k)
                put("label", label)
                put("seats", seats)
            }
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun LotteryScreen(
    repo: LeadRepository,
    lookups: Lookups,
    id: String,
    zone: ZoneId,
    resultsBase: String?,
    onOpenLead: (String) -> Unit,
    onBack: () -> Unit
) {
    var lottery by remember { mutableStateOf<Lottery?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var note by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var reload by remember { mutableIntStateOf(0) }
    var editing by remember { mutableStateOf(false) }
    var redraw by remember { mutableStateOf(false) }
    var importing by remember { mutableStateOf(false) }
    var publishing by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    BackHandler(onBack = onBack)
    LaunchedEffect(id, reload) {
        repo.lottery(id).onSuccess { lottery = it }.onFailure { error = it.message }
    }
    fun act(block: suspend () -> Result<*>, done: (Any?) -> Unit = {}) {
        busy = true
        error = null
        scope.launch {
            block().onSuccess {
                done(it)
                reload++
            }.onFailure { error = it.message }
            busy = false
        }
    }
    val c = At.colors
    val l = lottery
    ScreenFrame(
        l?.name ?: stringResource(S.string.sel_tab_lottery),
        l?.let {
            listOfNotNull(localName(it.course.orEmpty(), it.courseBn), it.year).joinToString(" · ")
        },
        onBack
    ) {
        if (l == null) {
            if (error == null) Loading()
        } else {
            AtCard {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        stringResource(S.string.sel_lottery_seats, l.seats) +
                            l.quotas.joinToString("") { " · ${it.label} ${it.seats}" },
                        style = At.type.body,
                        modifier = Modifier.weight(1f)
                    )
                    Pill(statusLabel(l.status), if (l.published) c.ok else c.neutral)
                }
                Text(
                    stringResource(S.string.sel_lottery_counts, l.counts.entries, l.counts.won + l.counts.confirmed, l.counts.waitlist),
                    style = At.type.bodySmall,
                    color = c.textMuted
                )
                l.confirmBy?.let {
                    Text(
                        stringResource(S.string.sel_confirm_by_d, LeadTime.dayTime(it, zone).orEmpty()),
                        style = At.type.bodySmall,
                        color = c.textMuted
                    )
                }
                if (l.canManage && l.status != "closed") {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        AtButton(stringResource(S.string.sel_edit), {
                            editing = true
                        }, kind = ButtonKind.Outline, icon = AtIcons.Pencil, compact = true)
                        if (!l.published && l.source == "own") {
                            AtButton(stringResource(S.string.sel_draw), {
                                if (l.draws.any { it.supersededAt == null }) {
                                    redraw = true
                                } else {
                                    act({ repo.lotteryDraw(l.id, null) })
                                }
                            }, kind = ButtonKind.Outline, icon = AtIcons.Sparkles, enabled = !busy && l.counts.entries > 0, compact = true)
                        }
                        if (!l.published && l.source == "government") {
                            AtButton(stringResource(S.string.sel_import_result), {
                                importing = true
                            }, kind = ButtonKind.Outline, icon = AtIcons.Upload, compact = true)
                        }
                        if (l.status in listOf("drawn", "imported")) {
                            AtButton(stringResource(S.string.sel_publish), {
                                publishing = true
                            }, icon = AtIcons.Send, enabled = !busy, compact = true)
                        }
                        if (l.status == "published") {
                            AtButton(stringResource(S.string.sel_close), {
                                act({ repo.lotteryClose(l.id) })
                            }, kind = ButtonKind.Outline, icon = AtIcons.Lock, enabled = !busy, compact = true)
                        }
                    }
                }
                if (l.published && l.publicToken != null && resultsBase != null) {
                    AtButton(
                        stringResource(S.string.sel_share_page),
                        { shareLink(context, l.name, resultsBase + l.publicToken) },
                        Modifier.fillMaxWidth(),
                        kind = ButtonKind.Outline,
                        icon = AtIcons.Share2,
                        compact = true
                    )
                }
            }
            if (!l.published) Text(stringResource(S.string.sel_lottery_add_hint), style = At.type.bodySmall, color = c.textMuted)
            note?.let { Banner(it, c.ok, icon = AtIcons.CircleCheck) }
            if (l.entries.isEmpty()) {
                EmptyState(stringResource(S.string.sel_entries_none), icon = AtIcons.Users)
            } else {
                CapText(stringResource(S.string.sel_entries))
                RowGroup(
                    rows = l.entries.map<LotteryEntry, @Composable () -> Unit> { e ->
                        {
                            ListLine(
                                title = "#${e.serial} · ${e.lead}",
                                sub = listOfNotNull(
                                    e.quota?.let { q -> l.quotas.firstOrNull { it.key == q }?.label ?: q },
                                    e.waitNo?.let { stringResource(S.string.sel_wait_no, it) },
                                    e.confirmBy?.takeIf {
                                        e.result == "won"
                                    }?.let { stringResource(S.string.sel_confirm_by_d, LeadTime.dayTime(it, zone).orEmpty()) }
                                ).joinToString(" · ").ifEmpty { null },
                                onClick = { onOpenLead(e.leadId) }
                            ) {
                                if (e.result != "pending") Pill(lotteryResultLabel(e.result), lotteryResultTone(e.result))
                                if (l.canManage && !l.published) {
                                    IconAction(AtIcons.Trash2, stringResource(S.string.sel_remove), {
                                        act({ repo.lotteryRemoveEntry(e.id) })
                                    }, enabled = !busy)
                                }
                            }
                        }
                    }
                )
            }
            if (l.draws.isNotEmpty()) {
                CapText(stringResource(S.string.sel_draws))
                l.draws.forEach { d ->
                    AtCard {
                        Text(
                            listOfNotNull(LeadTime.dayTime(d.drawnAt, zone), d.drawnBy).joinToString(" · ") +
                                if (d.supersededAt != null) " · " + stringResource(S.string.sel_draw_replaced) else "",
                            style = At.type.bodySmall,
                            color = c.textMuted
                        )
                        Text(stringResource(S.string.sel_seed, d.seed), style = At.type.bodySmall)
                        d.reason?.let { Text(stringResource(S.string.sel_reason_d, it), style = At.type.bodySmall) }
                        AtButton(stringResource(S.string.sel_verify), {
                            act({ repo.lotteryVerify(d.id) }) { r ->
                                val check = r as com.sparcleads.atracker.core.model.DrawCheck
                                note =
                                    context.getString(
                                        if (check.orderSame &&
                                            check.entriesSame
                                        ) {
                                            S.string.sel_verify_ok
                                        } else {
                                            S.string.sel_verify_differs
                                        }
                                    )
                            }
                        }, kind = ButtonKind.Outline, icon = AtIcons.ShieldCheck, enabled = !busy, compact = true)
                    }
                }
                Text(stringResource(S.string.sel_draw_hint), style = At.type.bodySmall, color = c.textMuted)
            }
        }
        error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
    }

    if (editing && l != null) {
        LotteryEditSheet(repo, lookups, zone, l, onSaved = {
            editing = false
            reload++
        }, onDismiss = { editing = false })
    }
    if (redraw && l != null) {
        ReasonAsk(stringResource(S.string.sel_redraw), busy, error, onOk = { reason ->
            redraw = false
            act({ repo.lotteryDraw(l.id, reason) })
        }, onDismiss = { redraw = false })
    }
    if (publishing && l != null) {
        AtSheet(title = stringResource(S.string.sel_publish), onDismiss = { publishing = false }, buttons = {
            OutlinedButton(onClick = { publishing = false }) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy, onClick = {
                publishing = false
                act({ repo.lotteryPublish(l.id) })
            }) { Text(stringResource(S.string.sel_publish)) }
        }) {
            Text(stringResource(S.string.sel_publish_lottery_body), style = At.type.body)
        }
    }
    if (importing && l != null) {
        LotteryImportSheet(repo, l.id, onDone = {
            importing = false
            reload++
        }, onDismiss = { importing = false })
    }
}

@Composable
private fun LotteryImportSheet(repo: LeadRepository, lotteryId: String, onDone: () -> Unit, onDismiss: () -> Unit) {
    var winners by remember { mutableStateOf("") }
    var waiting by remember { mutableStateOf("") }
    var preview by remember { mutableStateOf<LotteryImportResult?>(null) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    AtSheet(title = stringResource(S.string.sel_import_result), onDismiss = onDismiss, buttons = {
        OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
        Button(enabled = !busy && splitList(winners).isNotEmpty() && preview?.duplicate.isNullOrEmpty(), onClick = {
            busy = true
            error = null
            scope.launch {
                val dry = preview == null
                repo.lotteryImport(lotteryId, splitList(winners), splitList(waiting), dry).onSuccess {
                    if (dry) preview = it else onDone()
                }.onFailure { error = it.message }
                busy = false
            }
        }) { Text(stringResource(if (preview == null) S.string.sel_check else S.string.sel_apply)) }
    }) {
        OutlinedTextField(
            winners,
            {
                winners = it.take(100_000)
                preview = null
            },
            label = { Text(stringResource(S.string.sel_winners)) },
            minLines = 3,
            modifier = Modifier.fillMaxWidth()
        )
        OutlinedTextField(
            waiting,
            {
                waiting = it.take(100_000)
                preview = null
            },
            label = { Text(stringResource(S.string.sel_waitlist_serials)) },
            minLines = 2,
            modifier = Modifier.fillMaxWidth()
        )
        Text(stringResource(S.string.sel_serials_hint), style = At.type.bodySmall, color = At.colors.textMuted)
        preview?.let { p ->
            Banner(
                stringResource(S.string.sel_import_preview, p.matched, p.notFound.size, p.duplicate.size, p.othersLost),
                if (p.notFound.isEmpty() && p.duplicate.isEmpty()) At.colors.ok else At.colors.warn,
                icon = AtIcons.Info
            )
            if (p.notFound.isNotEmpty()) {
                Text(
                    stringResource(S.string.sel_unmatched, p.notFound.take(20).joinToString(", ")),
                    style = At.type.bodySmall
                )
            }
            if (p.duplicate.isNotEmpty()) {
                Text(
                    stringResource(S.string.sel_duplicates, p.duplicate.joinToString(", ")),
                    style = At.type.bodySmall
                )
            }
        }
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}

// ---------------------------------------------------------------------------------------------
// Admission test and merit list
// ---------------------------------------------------------------------------------------------

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun TestEditSheet(
    repo: LeadRepository,
    lookups: Lookups,
    zone: ZoneId,
    test: AdmissionTest?,
    onSaved: (String) -> Unit,
    onDismiss: () -> Unit
) {
    val courses = lookups.courses.filter { it.isActive }
    var name by remember { mutableStateOf(test?.name.orEmpty()) }
    var courseId by remember { mutableStateOf(test?.courseId ?: courses.firstOrNull()?.id) }
    var day by remember { mutableStateOf(test?.heldAt?.let { LeadTime.parse(it)?.atZone(zone)?.toLocalDate()?.toString() }.orEmpty()) }
    var hour by remember { mutableStateOf(test?.heldAt?.let { LeadTime.parse(it)?.atZone(zone)?.hour?.toString() } ?: "10") }
    var centre by remember { mutableStateOf(test?.centre.orEmpty()) }
    var rooms by remember { mutableStateOf(test?.rooms?.joinToString("\n") { "${it.name} ${it.seats}" }.orEmpty()) }
    var total by remember { mutableStateOf(num(test?.totalMarks ?: 100.0)) }
    var prefix by remember { mutableStateOf(test?.cardPrefix.orEmpty()) }
    var tie by remember { mutableStateOf(test?.tieRule ?: "admit_card") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    AtSheet(title = stringResource(if (test == null) S.string.sel_test_new else S.string.sel_edit), onDismiss = onDismiss, buttons = {
        OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
        Button(enabled = !busy && name.isNotBlank() && courseId != null, onClick = {
            busy = true
            error = null
            scope.launch {
                val roomJson = buildJsonArray {
                    rooms.lines().map { it.trim() }.filter { it.isNotEmpty() }.forEach { line ->
                        val m = Regex("^(.*?)[\\s:,-]+(\\d+)$").find(line)
                        add(
                            buildJsonObject {
                                put("name", (m?.groupValues?.get(1) ?: line).trim())
                                put("seats", m?.groupValues?.get(2)?.toIntOrNull() ?: 0)
                            }
                        )
                    }
                }
                val row = buildJsonObject {
                    put("name", name.trim())
                    put("course_id", courseId)
                    put("held_at", if (day.isBlank()) null else dateAt(day, zone, hour.toIntOrNull()?.coerceIn(0, 23) ?: 10))
                    put("centre", centre.trim())
                    put("rooms", roomJson)
                    put("total_marks", total.toDoubleOrNull() ?: 100.0)
                    put("card_prefix", prefix.trim().uppercase())
                    put("tie_rule", tie)
                }
                repo.saveTest(test?.id, row).onSuccess { onSaved(it) }.onFailure { error = it.message }
                busy = false
            }
        }) { Text(stringResource(S.string.common_save)) }
    }) {
        OutlinedTextField(name, {
            name = it.take(120)
        }, label = { Text(stringResource(S.string.sel_name)) }, singleLine = true, modifier = Modifier.fillMaxWidth())
        if (test == null) {
            CapText(stringResource(S.string.sel_course))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                courses.forEach { co ->
                    FilterPill(localName(co.name, co.nameBn), selected = courseId == co.id, onClick = { courseId = co.id })
                }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(
                day,
                { v -> day = v.latinDigits().filter { it.isDigit() || it == '-' }.take(10) },
                label = { Text(stringResource(S.string.sel_test_day)) },
                placeholder = { Text("2027-01-15") },
                singleLine = true,
                modifier = Modifier.weight(2f)
            )
            OutlinedTextField(
                hour,
                { v -> hour = v.latinDigits().filter { it.isDigit() }.take(2) },
                label = { Text(stringResource(S.string.sel_test_hour)) },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                modifier = Modifier.weight(1f)
            )
        }
        OutlinedTextField(centre, {
            centre = it.take(200)
        }, label = { Text(stringResource(S.string.sel_centre)) }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(rooms, {
            rooms = it.take(2000)
        }, label = { Text(stringResource(S.string.sel_rooms)) }, minLines = 2, modifier = Modifier.fillMaxWidth())
        Text(stringResource(S.string.sel_rooms_hint), style = At.type.bodySmall, color = At.colors.textMuted)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(
                total,
                { v -> total = v.latinDigits().filter { it.isDigit() || it == '.' }.take(6) },
                label = { Text(stringResource(S.string.sel_total_marks)) },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                modifier = Modifier.weight(1f)
            )
            OutlinedTextField(
                prefix,
                { v -> prefix = v.uppercase().filter { it.isLetterOrDigit() || it == '-' }.take(8) },
                label = { Text(stringResource(S.string.sel_card_prefix)) },
                singleLine = true,
                modifier = Modifier.weight(1f)
            )
        }
        CapText(stringResource(S.string.sel_tie_rule))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf(
                "admit_card" to S.string.sel_tie_card,
                "dob" to S.string.sel_tie_dob,
                "gpa" to S.string.sel_tie_gpa,
                "lottery" to S.string.sel_tie_lottery
            ).forEach { (k, label) -> FilterPill(stringResource(label), selected = tie == k, onClick = { tie = k }) }
        }
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun TestScreen(
    repo: LeadRepository,
    lookups: Lookups,
    id: String,
    zone: ZoneId,
    resultsBase: String?,
    onOpenLead: (String) -> Unit,
    onBack: () -> Unit
) {
    var test by remember { mutableStateOf<AdmissionTest?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var reload by remember { mutableIntStateOf(0) }
    var editing by remember { mutableStateOf(false) }
    var meritOpen by remember { mutableStateOf(false) }
    var slotsOpen by remember { mutableStateOf(false) }
    var unpublishing by remember { mutableStateOf(false) }
    var reasonFor by remember { mutableStateOf<JsonArray?>(null) }
    // marks typed but not saved yet: lead id → text ("" = no marks, "A" = absent)
    val typed = remember { mutableStateMapOf<String, String>() }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    BackHandler(onBack = onBack)
    LaunchedEffect(id, reload) {
        repo.test(id).onSuccess {
            test = it
            typed.clear()
        }.onFailure { error = it.message }
    }
    fun saveMarks(rows: JsonArray, reason: String?) {
        busy = true
        error = null
        scope.launch {
            repo.saveMarks(id, rows, reason).onSuccess { reload++ }.onFailure { error = it.message }
            busy = false
        }
    }

    // no reload here: it would throw away marks that are typed but not saved
    fun remind(on: Boolean) {
        error = null
        scope.launch {
            repo.setTestReminder(id, on).onSuccess { test = test?.copy(remindSms = on) }.onFailure { error = it.message }
        }
    }
    val c = At.colors
    val t = test
    ScreenFrame(
        t?.name ?: stringResource(S.string.sel_tab_test),
        t?.let {
            listOfNotNull(localName(it.course.orEmpty(), it.courseBn), it.year).joinToString(" · ")
        },
        onBack
    ) {
        if (t == null) {
            if (error == null) Loading()
        } else {
            val published = t.status == "published"
            AtCard {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        listOfNotNull(LeadTime.dayTime(t.heldAt, zone), t.centre).joinToString(" · ").ifEmpty {
                            stringResource(S.string.sel_test_no_date)
                        },
                        style = At.type.body,
                        modifier = Modifier.weight(1f)
                    )
                    Pill(statusLabel(t.status), if (published) c.ok else c.neutral)
                }
                Text(
                    stringResource(S.string.sel_test_counts, t.counts.candidates, t.counts.marked) +
                        " · " + stringResource(S.string.sel_out_of, num(t.totalMarks)),
                    style = At.type.bodySmall,
                    color = c.textMuted
                )
                t.merit?.let { m ->
                    Text(
                        stringResource(S.string.sel_merit_summary, m.selected, m.waiting, num(m.cutOff)),
                        style = At.type.bodySmall,
                        color = c.ok.fg
                    )
                    m.offerUntil?.let {
                        Text(
                            stringResource(S.string.sel_offer_until, LeadTime.dayTime(it, zone).orEmpty()),
                            style = At.type.bodySmall,
                            color = c.textMuted
                        )
                    }
                }
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (t.canManage) {
                        AtButton(stringResource(S.string.sel_edit), {
                            editing = true
                        }, kind = ButtonKind.Outline, icon = AtIcons.Pencil, compact = true)
                    }
                    if (t.canManage && t.counts.marked > 0) {
                        AtButton(
                            stringResource(if (published) S.string.sel_merit_again else S.string.sel_merit_publish),
                            { meritOpen = true },
                            icon = AtIcons.ListChecks,
                            enabled = !busy,
                            compact = true
                        )
                    }
                    if (t.canManage && published) {
                        AtButton(stringResource(S.string.sel_unpublish), {
                            unpublishing = true
                        }, kind = ButtonKind.Outline, icon = AtIcons.EyeOff, enabled = !busy, compact = true)
                    }
                }
                if (published && t.publicToken != null && resultsBase != null) {
                    AtButton(
                        stringResource(S.string.sel_share_page),
                        { shareLink(context, t.name, resultsBase + t.publicToken) },
                        Modifier.fillMaxWidth(),
                        kind = ButtonKind.Outline,
                        icon = AtIcons.Share2,
                        compact = true
                    )
                }
            }
            if (t.slots.isNotEmpty() || t.canManage && t.status == "draft") {
                val open = t.canManage && t.status == "draft"
                TestSlotsBlock(
                    t,
                    zone,
                    onRemind = if (open) ::remind else null,
                    onEdit = if (open) ({ slotsOpen = true }) else null
                )
            }
            if (t.status == "draft") Text(stringResource(S.string.sel_test_add_hint), style = At.type.bodySmall, color = c.textMuted)
            if (t.candidates.isEmpty()) {
                EmptyState(stringResource(S.string.sel_candidates_none), icon = AtIcons.Users)
            } else {
                CapText(stringResource(S.string.sel_candidates))
                RowGroup(
                    rows = t.candidates.map<TestCandidate, @Composable () -> Unit> { m ->
                        {
                            CandidateRow(t, m, typed, busy, zone, onOpenLead) { act ->
                                if (act ==
                                    "remove"
                                ) {
                                    scope.launch {
                                        repo.testRemoveCandidate(t.id, m.leadId).onSuccess { reload++ }.onFailure {
                                            error =
                                                it.message
                                        }
                                    }
                                }
                            }
                        }
                    }
                )
                if (t.canMark && typed.isNotEmpty()) {
                    val rows = buildJsonArray {
                        typed.forEach { (lead, v) ->
                            add(
                                buildJsonObject {
                                    put("lead_id", lead)
                                    if (v.equals("A", ignoreCase = true)) put("absent", true) else put("marks", v.toDoubleOrNull())
                                }
                            )
                        }
                    }
                    AtButton(
                        stringResource(S.string.sel_save_marks, typed.size),
                        { if (published) reasonFor = rows else saveMarks(rows, null) },
                        Modifier.fillMaxWidth(),
                        icon = AtIcons.Save,
                        enabled = !busy
                    )
                }
                if (t.canMark) Text(stringResource(S.string.sel_marks_hint), style = At.type.bodySmall, color = c.textMuted)
            }
        }
        error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
    }

    if (editing && t != null) {
        TestEditSheet(repo, lookups, zone, t, onSaved = {
            editing = false
            reload++
        }, onDismiss = { editing = false })
    }
    reasonFor?.let { rows ->
        ReasonAsk(stringResource(S.string.sel_marks_change), busy, error, onOk = { reason ->
            reasonFor = null
            saveMarks(rows, reason)
        }, onDismiss = { reasonFor = null })
    }
    if (unpublishing && t != null) {
        ReasonAsk(stringResource(S.string.sel_unpublish), busy, error, onOk = { reason ->
            unpublishing = false
            scope.launch { repo.meritUnpublish(t.id, reason).onSuccess { reload++ }.onFailure { error = it.message } }
        }, onDismiss = { unpublishing = false })
    }
    if (slotsOpen && t != null) {
        TestSlotsSheet(repo, t, zone, onDone = {
            slotsOpen = false
            reload++
        }, onDismiss = { slotsOpen = false })
    }
    if (meritOpen && t != null) {
        MeritSheet(repo, t, onDone = {
            meritOpen = false
            reload++
        }, onDismiss = { meritOpen = false })
    }
}

@Composable
private fun CandidateRow(
    t: AdmissionTest,
    m: TestCandidate,
    typed: MutableMap<String, String>,
    busy: Boolean,
    zone: ZoneId,
    onOpenLead: (String) -> Unit,
    onAction: (String) -> Unit
) {
    val c = At.colors
    ListLine(
        title = listOfNotNull(m.rank?.let { "$it." }, m.lead).joinToString(" "),
        sub = listOfNotNull(
            m.admitCardNo,
            m.slotAt?.let { LeadTime.dayTime(it, zone) },
            m.room,
            m.waitNo?.let { stringResource(S.string.sel_wait_no, it) },
            answerLabel(m.answer)
        ).joinToString(" · "),
        onClick = { onOpenLead(m.leadId) }
    ) {
        if (m.status != null) {
            Pill(
                meritLabel(m.status),
                if (m.status == "selected") {
                    c.ok
                } else if (m.status == "waitlist") {
                    c.warn
                } else {
                    c.neutral
                }
            )
        }
        if (t.canMark) {
            val shown = typed[m.leadId] ?: if (m.absent) "A" else num(m.marks)
            OutlinedTextField(
                value = shown,
                onValueChange = { v ->
                    val clean = v.latinDigits().uppercase().filter { it.isDigit() || it == '.' || it == 'A' }.take(6)
                    val was = if (m.absent) "A" else num(m.marks)
                    if (clean == was) typed.remove(m.leadId) else typed[m.leadId] = clean
                },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Text),
                modifier = Modifier.width(84.dp)
            )
        } else {
            Text(if (m.absent) stringResource(S.string.sel_m_absent) else num(m.marks), style = At.type.body)
        }
        if (t.canManage && t.status == "draft" && m.marks == null && !m.absent) {
            IconAction(AtIcons.Trash2, stringResource(S.string.sel_remove), { onAction("remove") }, enabled = !busy)
        }
    }
}

@Composable
private fun MeritSheet(repo: LeadRepository, t: AdmissionTest, onDone: () -> Unit, onDismiss: () -> Unit) {
    var cutOff by remember { mutableStateOf(num(t.merit?.cutOff)) }
    var seats by remember { mutableStateOf(t.merit?.seats?.toString().orEmpty()) }
    var wait by remember { mutableStateOf((t.merit?.waitlist ?: 0).toString()) }
    var days by remember { mutableStateOf("7") }
    var reason by remember { mutableStateOf("") }
    var preview by remember { mutableStateOf<MeritPreview?>(null) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val again = t.merit != null
    LaunchedEffect(cutOff, seats, wait) {
        val s = seats.toIntOrNull() ?: return@LaunchedEffect
        repo.meritPreview(t.id, cutOff.toDoubleOrNull(), s, wait.toIntOrNull() ?: 0).onSuccess { preview = it }
    }
    AtSheet(title = stringResource(if (again) S.string.sel_merit_again else S.string.sel_merit_publish), onDismiss = onDismiss, buttons = {
        OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
        Button(enabled = !busy && (seats.toIntOrNull() ?: 0) > 0 && (!again || reason.trim().length >= 5), onClick = {
            busy = true
            error = null
            scope.launch {
                val row: JsonObject = buildJsonObject {
                    put("cut_off", cutOff.toDoubleOrNull())
                    put("seats", seats.toInt())
                    put("waitlist", wait.toIntOrNull() ?: 0)
                    put("offer_days", days.toIntOrNull() ?: 0)
                }
                repo.meritPublish(t.id, row, if (again) reason.trim() else null).onSuccess { onDone() }.onFailure { error = it.message }
                busy = false
            }
        }) { Text(stringResource(S.string.sel_publish)) }
    }) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf(
                Triple(cutOff, S.string.sel_cut_off) { v: String -> cutOff = v.latinDigits().filter { it.isDigit() || it == '.' }.take(6) },
                Triple(seats, S.string.sel_seats) { v: String -> seats = v.latinDigits().filter { it.isDigit() }.take(5) },
                Triple(wait, S.string.sel_waitlist_size) { v: String -> wait = v.latinDigits().filter { it.isDigit() }.take(5) }
            ).forEach { (value, label, set) ->
                OutlinedTextField(
                    value,
                    set,
                    label = { Text(stringResource(label)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    modifier = Modifier.weight(1f)
                )
            }
        }
        OutlinedTextField(
            days,
            { v -> days = v.latinDigits().filter { it.isDigit() }.take(3) },
            label = { Text(stringResource(S.string.sel_offer_days)) },
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
            modifier = Modifier.fillMaxWidth()
        )
        preview?.let { p ->
            Banner(
                stringResource(S.string.sel_merit_preview, p.selected, p.waitlist, p.below, p.absent),
                At.colors.info,
                icon = AtIcons.Info
            )
        }
        if (again) {
            OutlinedTextField(reason, {
                reason = it.take(300)
            }, label = { Text(stringResource(S.string.sel_reason)) }, modifier = Modifier.fillMaxWidth())
        }
        Text(stringResource(S.string.sel_merit_hint), style = At.type.bodySmall, color = At.colors.textMuted)
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}

// ---------------------------------------------------------------------------------------------
// Lead page card
// ---------------------------------------------------------------------------------------------

/**
 * Lotteries, tests and portal applications of one lead (§3.1 0.9.3): the results, Confirm / Gave up for
 * a lottery winner, add to an open lottery or test of the lead's course, and the portal applications.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun SelectionCard(repo: LeadRepository, leadId: String, courseIds: List<String>, zone: ZoneId, onChanged: () -> Unit) {
    var data by remember { mutableStateOf<LeadSelection?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var editingApp by remember { mutableStateOf<ExternalApp?>(null) }
    var addingApp by remember { mutableStateOf(false) }
    var joining by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(leadId, reload) {
        repo.leadSelection(leadId).onSuccess { data = it }.onFailure { error = it.message }
    }
    val d = data ?: return
    if (d.isEmpty && !d.canEdit) return
    fun act(block: suspend () -> Result<*>) {
        busy = true
        error = null
        scope.launch {
            block().onSuccess {
                reload++
                onChanged()
            }.onFailure { error = it.message }
            busy = false
        }
    }
    val c = At.colors
    AtCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(AtIcons.Landmark, null, Modifier.size(20.dp), tint = c.textMuted)
            Text(stringResource(S.string.sel_card_title), style = At.type.name, modifier = Modifier.weight(1f))
        }
        d.lotteries.forEach { l ->
            ListLine(
                title = l.name,
                sub = listOfNotNull(
                    stringResource(S.string.sel_serial_n, l.serial),
                    l.waitNo?.let { stringResource(S.string.sel_wait_no, it) },
                    l.confirmBy?.takeIf {
                        l.result == "won"
                    }?.let { stringResource(S.string.sel_confirm_by_d, LeadTime.dayTime(it, zone).orEmpty()) }
                ).joinToString(" · ")
            ) { Pill(lotteryResultLabel(l.result), lotteryResultTone(l.result)) }
            if (d.canEdit && l.result == "won") {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    AtButton(stringResource(S.string.sel_confirm_seat), {
                        act({ repo.lotteryEntrySet(l.entryId, "confirmed", null) })
                    }, icon = AtIcons.Check, enabled = !busy, compact = true)
                    AtButton(stringResource(S.string.sel_gave_up), {
                        act({ repo.lotteryEntrySet(l.entryId, "withdrawn", null) })
                    }, kind = ButtonKind.Outline, enabled = !busy, compact = true)
                }
            }
        }
        d.tests.forEach { LeadTestLine(it, zone) }
        d.applications.forEach { a ->
            ListLine(
                title = portalLabel(a.portal) + (a.portalName?.let { " · $it" } ?: ""),
                sub = listOfNotNull(
                    a.applicationNo,
                    a.roll?.let { stringResource(S.string.sel_roll_n, it) },
                    stringResource(S.string.sel_round_n, a.round),
                    if (a.confirmationFeePaid) stringResource(S.string.sel_fee_paid) else null,
                    a.deadlineOn?.let { stringResource(S.string.sel_deadline_d, it) }
                ).joinToString(" · "),
                onClick = if (d.canEdit) ({ editingApp = a }) else null
            ) { Pill(portalResultLabel(a.result), portalResultTone(a.result)) }
        }
        if (d.canEdit) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                AtButton(stringResource(S.string.sel_add_portal), {
                    addingApp = true
                }, kind = ButtonKind.Outline, icon = AtIcons.Plus, compact = true)
                AtButton(stringResource(S.string.sel_join), {
                    joining = true
                }, kind = ButtonKind.Outline, icon = AtIcons.Plus, compact = true)
            }
        }
        error?.let { Text(it, color = c.danger.fg, style = At.type.bodySmall) }
    }

    if (addingApp || editingApp != null) {
        ExternalAppSheet(
            editingApp,
            busy,
            error,
            onSave = { row ->
                act({ repo.saveExternalApp(leadId, editingApp?.id, row) })
                addingApp = false
                editingApp = null
            },
            onDelete = editingApp?.let { e ->
                {
                    act({ repo.deleteExternalApp(e.id) })
                    editingApp = null
                }
            },
            onDismiss = {
                addingApp = false
                editingApp = null
            }
        )
    }
    if (joining) {
        JoinSheet(repo, leadId, courseIds, d, onDone = {
            joining = false
            reload++
            onChanged()
        }, onDismiss = { joining = false })
    }
}

/** Add the lead to an open lottery or test of one of its courses. */
@Composable
private fun JoinSheet(
    repo: LeadRepository,
    leadId: String,
    courseIds: List<String>,
    d: LeadSelection,
    onDone: () -> Unit,
    onDismiss: () -> Unit
) {
    var lotteries by remember { mutableStateOf<List<Lottery>>(emptyList()) }
    var tests by remember { mutableStateOf<List<AdmissionTest>>(emptyList()) }
    var loaded by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(Unit) {
        repo.lotteries(null).onSuccess { p ->
            lotteries = p.rows.filter {
                p.canManage && !it.published && it.courseId in courseIds && d.lotteries.none { x -> x.lotteryId == it.id }
            }
        }
        repo.tests(null).onSuccess { p ->
            tests =
                p.rows.filter { p.canManage && it.status == "draft" && it.courseId in courseIds && d.tests.none { x -> x.testId == it.id } }
        }
        loaded = true
    }
    AtSheet(title = stringResource(S.string.sel_join), onDismiss = onDismiss, buttons = {
        OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
    }) {
        if (!loaded) Loading()
        if (loaded && lotteries.isEmpty() && tests.isEmpty()) {
            Text(stringResource(S.string.sel_join_none), style = At.type.body, color = At.colors.textMuted)
        }
        val rows = lotteries.map<Lottery, @Composable () -> Unit> { l ->
            {
                ListLine(l.name, stringResource(S.string.sel_tab_lottery), onClick = {
                    if (!busy) {
                        busy = true
                        scope.launch {
                            repo.lotteryAddEntries(l.id, buildJsonArray { add(buildJsonObject { put("lead_id", leadId) }) })
                                .onSuccess { onDone() }.onFailure { error = it.message }
                            busy = false
                        }
                    }
                })
            }
        } + tests.map<AdmissionTest, @Composable () -> Unit> { t ->
            {
                ListLine(t.name, stringResource(S.string.sel_tab_test), onClick = {
                    if (!busy) {
                        busy = true
                        scope.launch {
                            repo.testAddCandidates(t.id, listOf(leadId)).onSuccess { onDone() }.onFailure { error = it.message }
                            busy = false
                        }
                    }
                })
            }
        }
        if (rows.isNotEmpty()) RowGroup(rows = rows)
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ExternalAppSheet(
    app: ExternalApp?,
    busy: Boolean,
    error: String?,
    onSave: (JsonObject) -> Unit,
    onDelete: (() -> Unit)?,
    onDismiss: () -> Unit
) {
    var portal by remember { mutableStateOf(app?.portal ?: "board") }
    var portalName by remember { mutableStateOf(app?.portalName.orEmpty()) }
    var number by remember { mutableStateOf(app?.applicationNo.orEmpty()) }
    var roll by remember { mutableStateOf(app?.roll.orEmpty()) }
    var applied by remember { mutableStateOf(app?.appliedOn.orEmpty()) }
    var choices by remember { mutableStateOf(app?.choices?.joinToString("\n").orEmpty()) }
    var result by remember { mutableStateOf(app?.result ?: "pending") }
    var round by remember { mutableStateOf((app?.round ?: 1).toString()) }
    var feePaid by remember { mutableStateOf(app?.confirmationFeePaid ?: false) }
    var deadline by remember { mutableStateOf(app?.deadlineOn.orEmpty()) }
    var note by remember { mutableStateOf(app?.note.orEmpty()) }
    AtSheet(title = stringResource(if (app == null) S.string.sel_add_portal else S.string.sel_edit), onDismiss = onDismiss, buttons = {
        if (onDelete != null) {
            OutlinedButton(enabled = !busy, onClick = onDelete) { Text(stringResource(S.string.sel_remove)) }
        } else {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
        }
        Button(enabled = !busy, onClick = {
            onSave(
                buildJsonObject {
                    put("portal", portal)
                    put("portal_name", portalName.trim())
                    put("application_no", number.trim())
                    put("roll", roll.trim())
                    put("applied_on", applied.trim().ifEmpty { null })
                    put(
                        "choices",
                        JsonArray(
                            choices.lines().map {
                                it.trim()
                            }.filter { it.isNotEmpty() }.take(20).map { JsonPrimitive(it) }
                        )
                    )
                    put("result", result)
                    put("round", round.toIntOrNull() ?: 1)
                    put("confirmation_fee_paid", feePaid)
                    put("deadline_on", deadline.trim().ifEmpty { null })
                    put("note", note.trim())
                }
            )
        }) { Text(stringResource(S.string.common_save)) }
    }) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            PORTALS.forEach { p -> FilterPill(portalLabel(p), selected = portal == p, onClick = { portal = p }) }
        }
        if (portal == "university" || portal == "other") {
            OutlinedTextField(portalName, {
                portalName = it.take(80)
            }, label = { Text(stringResource(S.string.sel_portal_name)) }, singleLine = true, modifier = Modifier.fillMaxWidth())
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(number, {
                number = it.take(30)
            }, label = { Text(stringResource(S.string.sel_app_no)) }, singleLine = true, modifier = Modifier.weight(1f))
            OutlinedTextField(
                roll,
                { v -> roll = v.filter { it.isDigit() || it in '০'..'৯' }.take(12) },
                label = { Text(stringResource(S.string.sel_roll)) },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                modifier = Modifier.weight(1f)
            )
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(
                applied,
                { v -> applied = v.latinDigits().filter { it.isDigit() || it == '-' }.take(10) },
                label = { Text(stringResource(S.string.sel_applied_on)) },
                placeholder = { Text("2026-12-01") },
                singleLine = true,
                modifier = Modifier.weight(1f)
            )
            OutlinedTextField(
                deadline,
                { v -> deadline = v.latinDigits().filter { it.isDigit() || it == '-' }.take(10) },
                label = { Text(stringResource(S.string.sel_deadline)) },
                placeholder = { Text("2027-01-05") },
                singleLine = true,
                modifier = Modifier.weight(1f)
            )
        }
        OutlinedTextField(choices, {
            choices = it.take(2000)
        }, label = { Text(stringResource(S.string.sel_choices)) }, minLines = 2, modifier = Modifier.fillMaxWidth())
        CapText(stringResource(S.string.sel_result))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            PORTAL_RESULTS.forEach { r -> FilterPill(portalResultLabel(r), selected = result == r, onClick = { result = r }) }
        }
        OutlinedTextField(
            round,
            { v -> round = v.latinDigits().filter { it.isDigit() }.take(2) },
            label = { Text(stringResource(S.string.sel_round)) },
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
            modifier = Modifier.fillMaxWidth()
        )
        Toggle(stringResource(S.string.sel_fee_paid), feePaid) { feePaid = it }
        OutlinedTextField(note, {
            note = it.take(500)
        }, label = { Text(stringResource(S.string.sel_note)) }, modifier = Modifier.fillMaxWidth())
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}
