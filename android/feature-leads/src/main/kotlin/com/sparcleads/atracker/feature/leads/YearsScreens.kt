package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.AcademicYear
import com.sparcleads.atracker.core.model.CloseStage
import com.sparcleads.atracker.core.model.NextYearPlan
import com.sparcleads.atracker.core.model.WaitlistEntry
import com.sparcleads.atracker.core.model.YearClosePreview
import com.sparcleads.atracker.core.model.latinDigits
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Segmented
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** The lead's place on the waitlist (§3.1 0.9.2): position, or the held seat and until when. */
@Composable
internal fun WaitlistLine(w: WaitlistEntry, zone: ZoneId, canEdit: Boolean, onClose: () -> Unit) {
    val c = At.colors
    AtCard(color = if (w.offered) c.ok.bg else c.surfaceMuted, border = null) {
        Text(
            if (w.offered) {
                stringResource(S.string.wl_offered_line, w.batch ?: w.course.orEmpty(), LeadTime.dayTime(w.offerExpiresAt, zone).orEmpty())
            } else {
                stringResource(S.string.wl_waiting_line, w.position ?: 0, w.batch ?: localName(w.course.orEmpty(), w.courseBn))
            },
            style = At.type.body,
            color = if (w.offered) c.ok.fg else c.text
        )
        Text(
            stringResource(if (w.offered) S.string.wl_offered_hint else S.string.wl_waiting_hint),
            style = At.type.bodySmall,
            color = c.textMuted
        )
        if (canEdit) {
            AtButton(
                stringResource(if (w.offered) S.string.wl_decline else S.string.wl_remove),
                onClose,
                Modifier.fillMaxWidth(),
                kind = ButtonKind.Ghost,
                compact = true
            )
        }
    }
}

/** More → Waitlist: everyone waiting or holding a seat, by course and batch, in queue order. */
@Composable
fun WaitlistScreen(repo: LeadRepository, zone: ZoneId, onOpen: (String) -> Unit, onBack: () -> Unit) {
    var rows by remember { mutableStateOf<List<WaitlistEntry>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = onBack)
    LaunchedEffect(Unit) {
        repo.waitlist(null).onSuccess { rows = it.rows }.onFailure { error = it.message }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.wl_title), onBack = onBack, subtitle = stringResource(S.string.wl_subtitle))
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            val list = rows
            when {
                list == null && error == null -> Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator()
                }
                list.isNullOrEmpty() -> EmptyState(stringResource(S.string.wl_none), icon = AtIcons.Clock)
                else -> list.groupBy { listOfNotNull(it.course, it.batch).joinToString(" · ") }.forEach { (place, group) ->
                    CapText(place)
                    RowGroup(
                        rows = group.map<WaitlistEntry, @Composable () -> Unit> { w ->
                            {
                                ListLine(
                                    title = (w.position?.let { "$it. " } ?: "") + w.lead + if (w.priority) " ⭐" else "",
                                    sub = if (w.offered) {
                                        stringResource(S.string.wl_held_until, LeadTime.dayTime(w.offerExpiresAt, zone).orEmpty())
                                    } else {
                                        listOfNotNull(w.assignedName, LeadTime.day(w.addedAt, zone)).joinToString(" · ")
                                    },
                                    subColor = if (w.offered) c.ok.fg else c.textMuted,
                                    onClick = { onOpen(w.leadId) }
                                ) {
                                    if (w.offered) Pill(stringResource(S.string.wl_offered), c.ok)
                                }
                            }
                        }
                    )
                }
            }
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            Text(stringResource(S.string.wl_hint), style = At.type.bodySmall, color = c.textMuted)
        }
    }
}

/** What to do with one year (§3.2): change it, make the next year from it, open or close admission. */
@Composable
internal fun YearActionsSheet(
    year: AcademicYear,
    canClose: Boolean,
    onEdit: () -> Unit,
    onNext: () -> Unit,
    onOpenAdmission: () -> Unit,
    onClose: () -> Unit,
    onMoveLevel: () -> Unit,
    onDismiss: () -> Unit
) {
    AtSheet(title = year.label, subtitle = yearStatusLabel(year.status), onDismiss = onDismiss, buttons = {
        OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
    }) {
        RowGroup(
            rows = buildList<@Composable () -> Unit> {
                add { ListLine(stringResource(S.string.years_edit), null, onClick = onEdit) }
                add { ListLine(stringResource(S.string.yw_next), stringResource(S.string.yw_next_sub), onClick = onNext) }
                if (year.status == "planning") {
                    add { ListLine(stringResource(S.string.yw_open), stringResource(S.string.yw_open_sub), onClick = onOpenAdmission) }
                }
                if (year.levelId != null && year.status in listOf("planning", "open")) {
                    add { ListLine(stringResource(S.string.ly_move), stringResource(S.string.ly_move_sub), onClick = onMoveLevel) }
                }
                if (canClose && year.status in listOf("open", "closed")) {
                    add {
                        ListLine(
                            stringResource(if (year.status == "closed") S.string.yw_close_undo_t else S.string.yw_close),
                            stringResource(if (year.status == "closed") S.string.yw_close_undo_sub else S.string.yw_close_sub),
                            onClick = onClose
                        )
                    }
                }
            }
        )
    }
}

@Composable
internal fun yearStatusLabel(s: String) = stringResource(
    when (s) {
        "planning" -> S.string.years_s_planning
        "closed" -> S.string.years_s_closed
        "archived" -> S.string.years_s_archived
        else -> S.string.years_s_open
    }
)

/** "Create next admission year" (§3.2 0.10.2): name, dates, batches copied with seats ± %, a preview. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun NextYearSheet(repo: LeadRepository, from: AcademicYear, onDone: () -> Unit, onDismiss: () -> Unit) {
    val scope = rememberCoroutineScope()
    val start0 = runCatching { LocalDate.parse(from.startDate).plusYears(1) }.getOrNull()
    val end0 = runCatching { LocalDate.parse(from.endDate).plusYears(1) }.getOrNull()
    var name by remember { mutableStateOf(nextYearName(from.name)) }
    var start by remember { mutableStateOf(start0?.toString().orEmpty()) }
    var end by remember { mutableStateOf(end0?.toString().orEmpty()) }
    var copy by remember { mutableStateOf(true) }
    var pct by remember { mutableIntStateOf(0) }
    var plan by remember { mutableStateOf<NextYearPlan?>(null) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    fun row() = buildJsonObject {
        put("name", name.trim())
        put("start_date", start.trim())
        put("end_date", end.trim())
        put("copy_batches", copy)
        put("seats_pct", pct)
    }
    LaunchedEffect(name, copy, pct) {
        repo.yearCreateNext(from.id, row(), dry = true).onSuccess { plan = it }.onFailure { error = it.message }
    }
    AtSheet(
        title = stringResource(S.string.yw_next),
        subtitle = stringResource(S.string.yw_next_from, from.label),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy && name.isNotBlank(), onClick = {
                busy = true
                error = null
                scope.launch {
                    repo.yearCreateNext(from.id, row(), dry = false).onSuccess { onDone() }.onFailure { error = it.message }
                    busy = false
                }
            }) { Text(stringResource(S.string.yw_create)) }
        }
    ) {
        OutlinedTextField(
            value = name,
            onValueChange = { name = it.take(40) },
            label = { Text(stringResource(S.string.years_name)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        OutlinedTextField(
            value = start,
            onValueChange = { v -> start = v.latinDigits().filter { it.isDigit() || it == '-' }.take(10) },
            label = { Text(stringResource(S.string.years_start)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        OutlinedTextField(
            value = end,
            onValueChange = { v -> end = v.latinDigits().filter { it.isDigit() || it == '-' }.take(10) },
            label = { Text(stringResource(S.string.years_end)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        Toggle(stringResource(S.string.yw_copy_batches), copy, stringResource(S.string.yw_copy_batches_sub)) { copy = it }
        if (copy) {
            CapText(stringResource(S.string.yw_seats))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(-10, 0, 5, 10, 20).forEach { p ->
                    FilterPill(if (p > 0) "+$p％" else "$p％", selected = pct == p, onClick = { pct = p })
                }
            }
            plan?.batches?.takeIf { it.isNotEmpty() }?.let { list ->
                RowGroup(
                    rows = list.map<com.sparcleads.atracker.core.model.NextYearBatch, @Composable () -> Unit> { b ->
                        {
                            ListLine(
                                title = b.name,
                                sub = listOfNotNull(b.course, stringResource(S.string.yw_from_batch, b.from)).joinToString(" · ")
                            ) {
                                b.newSeats?.let { Text(stringResource(S.string.yw_seats_n, it), style = At.type.name) }
                            }
                        }
                    }
                )
            } ?: Text(stringResource(S.string.yw_no_batches), style = At.type.bodySmall, color = At.colors.textMuted)
        }
        Text(stringResource(S.string.yw_next_hint), style = At.type.bodySmall, color = At.colors.textMuted)
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}

/** "2026–27" → "2027–28", "2026" → "2027", anything else is left for the person to type. */
internal fun nextYearName(name: String): String {
    val m = Regex("(\\d{4})(\\D+)(\\d{2,4})").find(name)
    if (m != null) {
        val a = m.groupValues[1].toInt() + 1
        val bRaw = m.groupValues[3]
        val b = if (bRaw.length == 2) ((bRaw.toInt() + 1) % 100).toString().padStart(2, '0') else (bRaw.toInt() + 1).toString()
        return name.replaceRange(m.range, "$a${m.groupValues[2]}$b")
    }
    val y = Regex("\\d{4}").find(name) ?: return ""
    return name.replaceRange(y.range, (y.value.toInt() + 1).toString())
}

/**
 * "Close admission year" (§3.2 0.10.3): per stage, carry the open leads to the next year (optionally
 * only hot / warm ones), send them to the Lead Bank or close them as Not Now; the waitlist carries
 * over or closes. A close can be undone for 7 days.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun CloseYearScreen(repo: LeadRepository, year: AcademicYear, onDone: () -> Unit, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var preview by remember { mutableStateOf<YearClosePreview?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var toYear by remember { mutableStateOf<String?>(null) }
    var keep by remember { mutableStateOf(true) }
    var waitlist by remember { mutableStateOf("carry") }
    // stage id → carry | carry_hot | bank | not_now
    var choice by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    BackHandler(onBack = onBack)
    LaunchedEffect(year.id) {
        repo.yearClosePreview(year.id).onSuccess { p ->
            preview = p
            toYear = p.nextYears.firstOrNull()?.id
        }.onFailure { error = it.message }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.yw_close), onBack = onBack, subtitle = year.name)
        val p = preview
        if (p == null) {
            error?.let { Banner(it, c.danger, Modifier.padding(16.dp), icon = AtIcons.TriangleAlert) }
                ?: Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Column
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            val last = p.lastClose
            if (p.year.status == "closed") {
                if (last != null && last.canUndo) {
                    Banner(
                        stringResource(S.string.yw_closed_summary, last.summary.carried, last.summary.bank, last.summary.notNow),
                        c.info,
                        icon = AtIcons.Info
                    )
                    AtButton(stringResource(S.string.yw_close_undo), {
                        busy = true
                        error = null
                        scope.launch {
                            repo.yearCloseUndo(last.id).onSuccess { onDone() }.onFailure { error = it.message }
                            busy = false
                        }
                    }, Modifier.fillMaxWidth(), kind = ButtonKind.Outline, icon = AtIcons.Undo2, enabled = !busy)
                } else {
                    Text(stringResource(S.string.yw_closed_no_undo), style = At.type.bodySmall, color = c.textMuted)
                }
                error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
                return@Column
            }
            Text(stringResource(S.string.yw_close_intro, p.admitted), style = At.type.bodySmall, color = c.textMuted)
            CapText(stringResource(S.string.yw_to_year))
            if (p.nextYears.isEmpty()) {
                Banner(stringResource(S.string.yw_no_next_year), c.warn, icon = AtIcons.TriangleAlert)
            } else {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    p.nextYears.forEach { y -> FilterPill(y.name, selected = toYear == y.id, onClick = { toYear = y.id }) }
                }
                RowGroup(rows = listOf<@Composable () -> Unit>({ Toggle(stringResource(S.string.yw_keep_assignee), keep) { keep = it } }))
            }
            CapText(stringResource(S.string.yw_open_leads))
            if (p.stages.isEmpty()) {
                Text(stringResource(S.string.yw_no_open_leads), style = At.type.bodySmall, color = c.textMuted)
            }
            val canCarry = toYear != null
            p.stages.forEach { st ->
                val sel = choice[st.stageId] ?: if (canCarry) "carry" else "not_now"
                StageChoice(st, sel, canCarry) { choice = choice + (st.stageId to it) }
            }
            if (p.waitlist > 0) {
                CapText(stringResource(S.string.yw_waitlist, p.waitlist))
                Segmented(
                    buildList {
                        if (canCarry) add("carry" to stringResource(S.string.yw_wl_carry))
                        add("close" to stringResource(S.string.yw_wl_close))
                    },
                    selected = if (canCarry) waitlist else "close",
                    onSelect = { waitlist = it }
                )
            }
            Banner(stringResource(S.string.yw_close_warning), c.warn, icon = AtIcons.Lock)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
        }
        if (p.year.status != "closed") {
            BottomActionBar {
                AtButton(
                    stringResource(S.string.yw_close_button),
                    {
                        busy = true
                        error = null
                        val plan = buildJsonObject {
                            put("to_year_id", toYear)
                            put("keep_assignee", keep)
                            put("waitlist", if (toYear == null) "close" else waitlist)
                            put(
                                "rules",
                                JsonArray(
                                    p.stages.map { st ->
                                        val sel = choice[st.stageId] ?: if (toYear != null) "carry" else "not_now"
                                        buildJsonObject {
                                            put("stage_id", st.stageId)
                                            put("action", if (sel == "carry_hot") "carry" else sel)
                                            if (sel == "carry_hot") {
                                                put("ratings", JsonArray(listOf(JsonPrimitive("hot"), JsonPrimitive("warm"))))
                                                put("else", "not_now")
                                            }
                                        }
                                    }
                                )
                            )
                        }
                        scope.launch {
                            repo.yearClose(year.id, plan).onSuccess { onDone() }.onFailure { error = it.message }
                            busy = false
                        }
                    },
                    Modifier.weight(1f),
                    kind = ButtonKind.Danger,
                    enabled = !busy
                )
            }
        }
    }
}

@Composable
private fun StageChoice(st: CloseStage, selected: String, canCarry: Boolean, onPick: (String) -> Unit) {
    AtCard {
        ListLine(
            title = localName(st.name, st.nameBn),
            sub = stringResource(S.string.yw_stage_counts, st.leads, st.hot, st.warm, st.cold)
        )
        Segmented(
            buildList {
                if (canCarry) {
                    add("carry" to stringResource(S.string.yw_a_carry))
                    add("carry_hot" to stringResource(S.string.yw_a_carry_hot))
                }
                add("bank" to stringResource(S.string.yw_a_bank))
                add("not_now" to stringResource(S.string.yw_a_not_now))
            },
            selected = selected,
            onSelect = onPick
        )
    }
}
