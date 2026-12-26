package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ChangeKind
import com.sparcleads.atracker.core.model.ChangeLine
import com.sparcleads.atracker.core.model.ChangePeriod
import com.sparcleads.atracker.core.model.DeletedLead
import com.sparcleads.atracker.core.model.HandoverPerson
import com.sparcleads.atracker.core.model.MessageDates
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSearchField
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.TextButton
import com.sparcleads.atracker.core.ui.Tone
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.launch

/** 🗑 Deleted leads (§2.21 additions): search, 30 a page, Restore one or up to 200 marked. */
@Composable
fun DeletedLeadsScreen(repo: LeadRepository, zone: ZoneId, onOpen: (String) -> Unit, onBack: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var q by remember { mutableStateOf("") }
    var rows by remember { mutableStateOf<List<DeletedLead>?>(null) }
    var more by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    var confirm by remember { mutableStateOf<List<DeletedLead>?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    val marked = remember { mutableStateListOf<String>() }
    BackHandler(onBack = onBack)
    LaunchedEffect(q, reload) {
        rows = null
        marked.clear()
        repo.deletedLeads(q.ifBlank { null }, 0).onSuccess {
            rows = it
            more = it.size == 30
        }.onFailure { error = it.message }
    }
    confirm?.let { list ->
        AlertDialog(
            onDismissRequest = { confirm = null },
            title = {
                Text(
                    if (list.size == 1) {
                        stringResource(S.string.trash_restore_one, list.first().name)
                    } else {
                        stringResource(S.string.trash_restore_many, list.size)
                    }
                )
            },
            text = { Text(stringResource(S.string.trash_restore_body)) },
            confirmButton = {
                Button(onClick = {
                    confirm = null
                    scope.launch {
                        repo.restoreLeads(list.map { it.id }).onSuccess { r ->
                            message = context.getString(S.string.trash_restored, r.restored) +
                                if (r.unassigned > 0) " " + context.getString(S.string.trash_unassigned, r.unassigned) else ""
                            reload++
                        }.onFailure { error = it.message }
                    }
                }) { Text(stringResource(S.string.lead_restore)) }
            },
            dismissButton = { OutlinedButton(onClick = { confirm = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.trash_title), onBack = onBack)
        LazyColumn(
            Modifier.weight(1f),
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            item { AtSearchField(q, { q = it.take(60) }, stringResource(S.string.trash_search)) }
            message?.let { m -> item { Banner(m, c.ok, icon = AtIcons.CircleCheck) } }
            error?.let { e -> item { Banner(e, c.danger, icon = AtIcons.TriangleAlert) } }
            val list = rows
            when {
                list == null -> if (error == null) item { Loading() }
                list.isEmpty() -> item { EmptyState(stringResource(S.string.trash_empty), icon = AtIcons.Trash2) }
                else -> {
                    item {
                        RowGroup(
                            rows = list.map<DeletedLead, @Composable () -> Unit> { d ->
                                {
                                    ListLine(
                                        title = d.name,
                                        sub = listOfNotNull(d.phone, LeadTime.dayTime(d.deletedAt, zone), d.deletedBy).joinToString(" · "),
                                        onClick = { onOpen(d.id) },
                                        leading = {
                                            Checkbox(checked = d.id in marked, onCheckedChange = { on ->
                                                if (on && marked.size < 200) marked.add(d.id) else marked.remove(d.id)
                                            })
                                        }
                                    ) {
                                        AtButton(stringResource(S.string.lead_restore), {
                                            confirm = listOf(d)
                                        }, kind = ButtonKind.Outline, compact = true)
                                    }
                                }
                            }
                        )
                    }
                    if (more) {
                        item {
                            MoreButton {
                                scope.launch {
                                    repo.deletedLeads(q.ifBlank { null }, list.size).onSuccess {
                                        rows = list + it
                                        more = it.size == 30
                                    }.onFailure { error = it.message }
                                }
                            }
                        }
                    }
                }
            }
        }
        if (marked.isNotEmpty()) {
            BottomActionBar {
                AtButton(stringResource(S.string.common_cancel), { marked.clear() }, Modifier.weight(1f), kind = ButtonKind.Outline)
                AtButton(
                    stringResource(S.string.trash_restore_marked, marked.size),
                    { confirm = rows.orEmpty().filter { it.id in marked } },
                    Modifier.weight(2f)
                )
            }
        }
    }
}

@Composable
private fun MoreButton(onClick: () -> Unit) {
    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        OutlinedButton(onClick = onClick) { Text(stringResource(S.string.bank_more)) }
    }
}

@Composable
private fun kindTone(k: ChangeKind): Tone {
    val c = At.colors
    return when (k) {
        ChangeKind.STAGE, ChangeKind.NEXT_CALL -> c.info
        ChangeKind.CALL, ChangeKind.VISIT -> c.teal
        ChangeKind.ADDED -> c.ok
        ChangeKind.REMOVED_ENTRY -> c.danger
        ChangeKind.ASSIGN, ChangeKind.MERGED -> c.ai
        ChangeKind.RATING, ChangeKind.TAG -> c.warn
        else -> c.neutral
    }
}

@Composable
private fun kindLabel(k: ChangeKind): String = stringResource(
    when (k) {
        ChangeKind.STAGE -> S.string.chg_stage
        ChangeKind.TAG -> S.string.chg_tag
        ChangeKind.CALL -> S.string.chg_call
        ChangeKind.NOTE -> S.string.chg_note
        ChangeKind.NEXT_CALL -> S.string.chg_next_call
        ChangeKind.ASSIGN -> S.string.chg_assign
        ChangeKind.RATING -> S.string.chg_rating
        ChangeKind.DETAILS -> S.string.chg_details
        ChangeKind.VISIT -> S.string.chg_visit
        ChangeKind.REMOVED_ENTRY -> S.string.chg_removed_entry
        ChangeKind.ADDED -> S.string.chg_added
        ChangeKind.MERGED -> S.string.chg_merged
        ChangeKind.OTHER -> S.string.chg_other
    }
)

/**
 * The change log (§2.22): period, "Whose changes?", kind chips with counts and a search; 50 lines a
 * page; a delete line offers Restore. Tapping a line opens the lead.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ChangeLogScreen(repo: LeadRepository, zone: ZoneId, onOpen: (String) -> Unit, onBack: () -> Unit, canUndoMerge: Boolean = false) {
    val scope = rememberCoroutineScope()
    var period by remember { mutableStateOf(ChangePeriod.TODAY) }
    var person by remember { mutableStateOf<String?>(null) }
    var kind by remember { mutableStateOf<ChangeKind?>(null) }
    var q by remember { mutableStateOf("") }
    var people by remember { mutableStateOf<List<HandoverPerson>>(emptyList()) }
    var counts by remember { mutableStateOf<Map<String, Int>>(emptyMap()) }
    var rows by remember { mutableStateOf<List<ChangeLine>?>(null) }
    var more by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var undoing by remember { mutableStateOf<ChangeLine?>(null) }
    var undone by remember { mutableStateOf(false) }
    BackHandler(onBack = onBack)
    undoing?.let { line ->
        AlertDialog(
            onDismissRequest = { undoing = null },
            title = { Text(stringResource(S.string.chg_unmerge_title)) },
            text = { Text(stringResource(S.string.chg_unmerge_body)) },
            confirmButton = {
                TextButton(onClick = {
                    undoing = null
                    scope.launch {
                        repo.unmergeLead(line.mergeId ?: return@launch)
                            .onSuccess {
                                undone = true
                                reload++
                            }
                            .onFailure { error = it.message }
                    }
                }) { Text(stringResource(S.string.chg_unmerge)) }
            },
            dismissButton = { TextButton(onClick = { undoing = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
    val (from, to) = period.range(LocalDate.now(zone))
    LaunchedEffect(Unit) { repo.changePeople().onSuccess { people = it } }
    LaunchedEffect(period, person, kind, q, reload) {
        rows = null
        error = null
        repo.changeCounts(from.toString(), to.toString(), person, q.ifBlank { null }).onSuccess { counts = it }
        repo.changeFeed(from.toString(), to.toString(), person, kind?.let { listOf(it.key) }, q.ifBlank { null }, null)
            .onSuccess {
                rows = it
                more = it.size == 50
            }
            .onFailure { error = it.message }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.chg_title), onBack = onBack, subtitle = stringResource(S.string.chg_subtitle))
        LazyColumn(
            Modifier.weight(1f),
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            item {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    listOf(
                        ChangePeriod.TODAY to S.string.exp_today,
                        ChangePeriod.YESTERDAY to S.string.chg_yesterday,
                        ChangePeriod.THIS_WEEK to S.string.chg_this_week,
                        ChangePeriod.THIS_MONTH to S.string.exp_this_month
                    ).forEach { (p, s) ->
                        FilterPill(stringResource(s), selected = period == p, onClick = { period = p })
                    }
                }
            }
            item {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    AtSearchField(q, { q = it.take(60) }, stringResource(S.string.chg_search))
                    ChoiceButton(
                        label = stringResource(S.string.chg_whose),
                        options = people.map { it.userId to it.name },
                        selected = person,
                        none = stringResource(S.string.chg_everyone)
                    ) { person = it }
                }
            }
            item {
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    FilterPill(stringResource(S.string.bank_all) + " · " + counts.values.sum(), selected = kind == null, onClick = {
                        kind =
                            null
                    })
                    ChangeKind.entries.filter { (counts[it.key] ?: 0) > 0 || kind == it }.forEach { k ->
                        FilterPill(
                            kindLabel(k) + " · " + (counts[k.key] ?: 0),
                            selected = kind == k,
                            onClick = { kind = if (kind == k) null else k }
                        )
                    }
                }
            }
            error?.let { e -> item { Banner(e, c.danger, icon = AtIcons.TriangleAlert) } }
            if (undone) item { Banner(stringResource(S.string.chg_unmerged_done), c.ok, icon = AtIcons.Check) }
            val list = rows
            val now = java.time.Instant.now()
            when {
                list == null -> if (error == null) item { Loading() }
                list.isEmpty() -> item { EmptyState(stringResource(S.string.chg_empty), icon = AtIcons.History) }
                else -> {
                    item {
                        ChangeRows(
                            list = list,
                            zone = zone,
                            now = now,
                            canUndoMerge = canUndoMerge,
                            onOpen = onOpen,
                            onUnmerge = { undoing = it },
                            onRestore = { line ->
                                scope.launch { repo.restore(line.id).onSuccess { reload++ }.onFailure { error = it.message } }
                            }
                        )
                    }
                    if (more) {
                        item {
                            MoreButton {
                                scope.launch {
                                    repo.changeFeed(
                                        from.toString(),
                                        to.toString(),
                                        person,
                                        kind?.let {
                                            listOf(it.key)
                                        },
                                        q.ifBlank { null },
                                        list.last()
                                    )
                                        .onSuccess {
                                            rows = list + it
                                            more = it.size == 50
                                        }
                                        .onFailure { error = it.message }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun count(n: Int): String =
    if (LocalConfiguration.current.locales[0].language == "bn") MessageDates.bnDigits(n.toString()) else n.toString()

/** The lines of the change log. A line for many leads (D356) opens to their names instead of to a lead. */
@Composable
fun ChangeRows(
    list: List<ChangeLine>,
    zone: ZoneId,
    now: java.time.Instant,
    canUndoMerge: Boolean,
    onOpen: (String) -> Unit,
    onUnmerge: (ChangeLine) -> Unit,
    onRestore: (ChangeLine) -> Unit,
    opened: Long? = null
) {
    var open by remember { mutableStateOf(setOfNotNull(opened)) }
    val c = At.colors
    RowGroup(
        rows = list.map<ChangeLine, @Composable () -> Unit> { line ->
            {
                val k = ChangeKind.of(line.kind)
                val many = line.n > 1
                val who = if (many) stringResource(S.string.chg_n_leads, count(line.n)) else line.lead
                val shown = many && line.id in open
                Column {
                    ListLine(
                        title = listOfNotNull(who, stringResource(activityLabel(line.action))).joinToString(" · "),
                        sub = listOfNotNull(line.user, LeadTime.dayTime(line.at, zone)).joinToString(" · "),
                        onClick = {
                            if (many) {
                                open = if (shown) open - line.id else open + line.id
                            } else {
                                onOpen(line.leadId)
                            }
                        }
                    ) {
                        if (canUndoMerge && line.canUndoMerge(list, now)) {
                            AtButton(
                                stringResource(S.string.chg_unmerge),
                                { onUnmerge(line) },
                                kind = ButtonKind.Outline,
                                compact = true
                            )
                        } else if (line.canRestore) {
                            AtButton(
                                stringResource(S.string.lead_restore),
                                { onRestore(line) },
                                kind = ButtonKind.Outline,
                                compact = true
                            )
                        } else {
                            Pill(kindLabel(k), kindTone(k))
                        }
                    }
                    if (shown) {
                        val names = line.leads.orEmpty()
                        FlowRow(
                            Modifier.padding(start = 16.dp, end = 16.dp, bottom = 12.dp),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            names.forEach { l -> FilterPill(l.name ?: "—", selected = false, onClick = { onOpen(l.id) }) }
                        }
                        if (line.n > names.size) {
                            Text(
                                stringResource(S.string.chg_more_leads, count(line.n - names.size)),
                                Modifier.padding(start = 16.dp, end = 16.dp, bottom = 12.dp),
                                style = At.type.caption,
                                color = c.textMuted
                            )
                        }
                    }
                }
            }
        }
    )
}
