package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExtendedFloatingActionButton
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.LeadRow
import com.sparcleads.atracker.core.model.LeadSort
import com.sparcleads.atracker.core.model.NextCallGroup
import com.sparcleads.atracker.core.model.ScoreBand
import java.time.Instant
import java.time.ZoneId

@Composable
fun LeadsScreen(
    vm: LeadsViewModel,
    zone: ZoneId,
    canAdd: Boolean,
    onOpen: (String) -> Unit,
    onAdd: () -> Unit,
    onBack: () -> Unit,
    board: (@Composable () -> Unit)? = null,
    onDuplicates: (() -> Unit)? = null,
    onHandovers: (() -> Unit)? = null,
    bulk: (@Composable (ids: List<String>, clear: () -> Unit) -> Unit)? = null
) {
    val state by vm.state.collectAsStateWithLifecycle()
    // marked leads (§2.4.11): cleared when the search, filters or sort change
    var marked by remember { mutableStateOf(setOf<String>()) }
    LaunchedEffect(state.query) { marked = emptySet() }
    var sortOpen by remember { mutableStateOf(false) }
    var boardMode by rememberSaveable { mutableStateOf(false) }
    val listState = rememberLazyListState()
    BackHandler {
        if (marked.isNotEmpty()) {
            marked = emptySet()
        } else if (!vm.clearSearch()) {
            onBack()
        }
    }

    // load the next page when the last rows come into view
    val nearEnd by remember { derivedStateOf { listState.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: 0 } }
    LaunchedEffect(nearEnd, state.rows.size) { if (nearEnd >= state.rows.size - 5) vm.loadMore() }

    if (sortOpen) {
        AlertDialog(
            onDismissRequest = { sortOpen = false },
            title = { Text(stringResource(S.string.leads_sort_title)) },
            text = {
                Column {
                    LeadSort.entries.forEach { s ->
                        TextButton(onClick = {
                            vm.sort(s)
                            sortOpen = false
                        }) {
                            val label = stringResource(sortLabel(s))
                            Text(if (s == state.query.sort) "✓ $label" else label)
                        }
                    }
                }
            },
            confirmButton = { TextButton(onClick = { sortOpen = false }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }

    Surface(Modifier.fillMaxSize()) {
        Box(Modifier.safeDrawingPadding()) {
            Column(Modifier.fillMaxSize().widthIn(max = 640.dp).align(Alignment.TopCenter)) {
                if (marked.isNotEmpty()) {
                    Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        TextButton(onClick = { marked = emptySet() }) { Text("✕") }
                        Text(
                            stringResource(S.string.bulk_selected, marked.size),
                            style = MaterialTheme.typography.titleMedium,
                            modifier = Modifier.weight(1f)
                        )
                        TextButton(onClick = { marked = state.rows.take(2000).map { it.id }.toSet() }) {
                            Text(stringResource(S.string.bulk_all, minOf(state.rows.size, 2000)))
                        }
                    }
                } else {
                    Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        TextButton(onClick = onBack) { Text("←") }
                        Text(
                            stringResource(S.string.leads_title),
                            style = MaterialTheme.typography.titleLarge,
                            modifier = Modifier.weight(1f)
                        )
                        onHandovers?.let { TextButton(onClick = it) { Text("📋") } }
                        onDuplicates?.let { TextButton(onClick = it) { Text("🔗") } }
                        if (board != null) {
                            TextButton(onClick = { boardMode = !boardMode }) {
                                Text(stringResource(if (boardMode) S.string.leads_list_view else S.string.leads_board))
                            }
                        }
                        if (!state.loading || state.rows.isNotEmpty()) {
                            Text(stringResource(S.string.leads_total, state.total), style = MaterialTheme.typography.bodySmall)
                        }
                    }
                }
                OutlinedTextField(
                    value = state.query.search,
                    onValueChange = vm::search,
                    singleLine = true,
                    placeholder = { Text(stringResource(S.string.leads_search_hint)) },
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp)
                )
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 4.dp),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    TextButton(onClick = { sortOpen = true }) {
                        Text(stringResource(S.string.leads_sort, stringResource(sortLabel(state.query.sort))))
                    }
                    FilterChip(state.query.mine, onClick = vm::toggleMine, label = { Text(stringResource(S.string.leads_my_list)) })
                    FilterChip(state.query.starred, onClick = vm::toggleStarred, label = { Text(stringResource(S.string.leads_starred)) })
                    FilterChip(state.query.includeClosed, onClick = vm::toggleClosed, label = {
                        Text(stringResource(S.string.leads_closed_too))
                    })
                }
                HorizontalDivider()
                when {
                    boardMode && board != null -> board()
                    state.error && state.rows.isEmpty() -> Column(Modifier.padding(16.dp)) {
                        Text(stringResource(S.string.leads_load_error))
                        TextButton(onClick = vm::refresh) { Text(stringResource(S.string.common_retry)) }
                    }
                    !state.loading && state.rows.isEmpty() -> Column(Modifier.padding(24.dp)) {
                        Text(
                            stringResource(if (state.filtered) S.string.leads_no_match else S.string.leads_empty_title),
                            style = MaterialTheme.typography.titleMedium
                        )
                        Text(stringResource(if (state.filtered) S.string.leads_no_match_body else S.string.leads_empty_body))
                    }
                    else -> Column(Modifier.weight(1f)) {
                        LeadList(state.rows, state, zone, listState, marked, onOpen = { id ->
                            if (marked.isNotEmpty()) marked = if (id in marked) marked - id else marked + id else onOpen(id)
                        }, onMark = { id ->
                            if (bulk != null) marked = if (id in marked) marked - id else marked + id
                        }, onStar = vm::star)
                    }
                }
                if (marked.isNotEmpty() && bulk != null) bulk(marked.toList()) { marked = emptySet() }
            }
            if (canAdd && marked.isEmpty()) {
                ExtendedFloatingActionButton(
                    onClick = onAdd,
                    modifier = Modifier.align(Alignment.BottomEnd).padding(16.dp)
                ) { Text("＋ " + stringResource(S.string.leads_add)) }
            }
        }
    }
}

@Composable
private fun LeadList(
    rows: List<LeadRow>,
    state: LeadsState,
    zone: ZoneId,
    listState: androidx.compose.foundation.lazy.LazyListState,
    marked: Set<String>,
    onOpen: (String) -> Unit,
    onMark: (String) -> Unit,
    onStar: (LeadRow) -> Unit
) {
    val now = remember(rows) { Instant.now() }
    // group headings only when sorted by next call (§2.4 item 13)
    val grouped = state.query.sort == LeadSort.NEXT_CALL && state.query.search.isBlank()
    LazyColumn(state = listState, modifier = Modifier.fillMaxSize()) {
        var lastGroup: NextCallGroup? = null
        rows.forEach { row ->
            val group = LeadTime.group(row.nextFollowUpAt, now, zone)
            if (grouped && group != lastGroup) {
                lastGroup = group
                item(key = "g-${group.name}") {
                    Text(
                        stringResource(groupLabel(group)),
                        style = MaterialTheme.typography.labelMedium,
                        color = if (group == NextCallGroup.OVERDUE) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.primary,
                        modifier = Modifier.padding(start = 16.dp, top = 12.dp, bottom = 4.dp)
                    )
                }
            }
            item(key = row.id) { LeadCard(row, state, zone, row.id in marked, onOpen, onMark, onStar) }
        }
        if (state.loading) {
            item { Box(Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() } }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun LeadCard(
    row: LeadRow,
    state: LeadsState,
    zone: ZoneId,
    isMarked: Boolean,
    onOpen: (String) -> Unit,
    onMark: (String) -> Unit,
    onStar: (LeadRow) -> Unit
) {
    val stage = state.lookups.stage(row.stageId)
    Row(
        Modifier.fillMaxWidth()
            .background(if (isMarked) MaterialTheme.colorScheme.secondaryContainer else MaterialTheme.colorScheme.surface)
            .combinedClickable(onClick = { onOpen(row.id) }, onLongClick = { onMark(row.id) })
            .padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (isMarked) Text("☑ ")
                Text(
                    row.name,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, false)
                )
                row.rating?.let { Text("  " + ratingIcon(it)) }
                // the admission chance chip on open cards (§2.17)
                if (row.closedAt == null) {
                    ScoreBand.of(row.score)?.let { band ->
                        Text(
                            "  " + stringResource(scoreBandLabel(band)),
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.secondary
                        )
                    }
                }
                if (row.closedAt != null) {
                    Text(
                        "  " + stringResource(S.string.lead_closed),
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.outline
                    )
                }
            }
            val meta = listOfNotNull(row.contact, stage?.displayName(), LeadTime.dayTime(row.nextFollowUpAt, zone)?.let { "📞 $it" })
            Text(meta.joinToString(" · "), style = MaterialTheme.typography.bodySmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
            matchLabel(row.match)?.let {
                Text(stringResource(it), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.primary)
            }
        }
        TextButton(onClick = { onStar(row) }) { Text(if (row.starred) "⭐" else "☆") }
    }
    HorizontalDivider()
}

internal fun ratingIcon(rating: String) = when (rating) {
    "hot" -> "🔥"
    "warm" -> "🌤"
    "cold" -> "❄️"
    else -> ""
}

internal fun sortLabel(sort: LeadSort) = when (sort) {
    LeadSort.NEXT_CALL -> S.string.sort_next_call
    LeadSort.NEWEST -> S.string.sort_newest
    LeadSort.OLDEST -> S.string.sort_oldest
    LeadSort.NAME -> S.string.sort_name
    LeadSort.NOT_CONTACTED_LONGEST -> S.string.sort_not_contacted_longest
    LeadSort.RECENTLY_CONTACTED -> S.string.sort_recently_contacted
    LeadSort.SCORE -> S.string.sort_score
}

internal fun groupLabel(group: NextCallGroup) = when (group) {
    NextCallGroup.OVERDUE -> S.string.group_overdue
    NextCallGroup.TODAY -> S.string.group_today
    NextCallGroup.TOMORROW -> S.string.group_tomorrow
    NextCallGroup.THIS_WEEK -> S.string.group_this_week
    NextCallGroup.LATER -> S.string.group_later
    NextCallGroup.NOT_SET -> S.string.group_not_set
}

/** "🔍 Other phone" and friends: where a search matched when it was not the name (§2.4.5). */
internal fun matchLabel(match: String?) = when (match) {
    "phone" -> S.string.lead_match_phone
    "other_phone" -> S.string.lead_match_other_phone
    "guardian" -> S.string.lead_match_guardian
    "whatsapp" -> S.string.lead_match_whatsapp
    "email" -> S.string.lead_match_email
    "area" -> S.string.lead_match_area
    "notes" -> S.string.lead_match_notes
    else -> null
}
