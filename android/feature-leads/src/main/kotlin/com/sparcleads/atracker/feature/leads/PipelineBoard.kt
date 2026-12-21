package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.sparcleads.atracker.core.data.LeadQuery
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.LeadRow
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.NextCallGroup
import com.sparcleads.atracker.core.model.Stage
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Avatar
import com.sparcleads.atracker.core.ui.CircleIconButton
import com.sparcleads.atracker.core.ui.Pill
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

// ---------------------------------------------------------------------------
// Pipeline board (§2.7), redesigned in D284
// ---------------------------------------------------------------------------

/** One stage of the board: its first page of leads, how many there are, and how many are late or due today. */
data class BoardColumn(
    val stage: Stage,
    val rows: List<LeadRow> = emptyList(),
    val total: Int? = null,
    val error: Boolean = false,
    val late: Int? = null,
    val today: Int? = null
)

/** One column per open stage, each read through `leads_list` with the list's search and chips (D71). */
class BoardViewModel(private val repo: LeadRepository, private val me: String?) : ViewModel() {
    private val _columns = MutableStateFlow<List<BoardColumn>>(emptyList())
    val columns: StateFlow<List<BoardColumn>> = _columns.asStateFlow()

    fun load(lookups: Lookups, query: LeadQuery) {
        val stages = lookups.stages.filter { it.isOpen && it.isActive }.sortedBy { it.sortOrder }
        _columns.value = stages.map { BoardColumn(it) }
        stages.forEach { stage ->
            val q = query.copy(stageIds = listOf(stage.id), includeClosed = false)
            viewModelScope.launch {
                repo.page(q, me, offset = 0)
                    .onSuccess { page -> update(stage.id) { it.copy(rows = page.rows, total = page.total) } }
                    .onFailure { update(stage.id) { it.copy(error = true) } }
            }
            // the column's late and today counts (D284): the same query with the next-call chip, one row each
            viewModelScope.launch {
                val n = repo.page(q.copy(filters = q.filters.copy(nextCall = "overdue")), me, offset = 0, limit = 1).getOrNull()?.total
                update(stage.id) { it.copy(late = n) }
            }
            viewModelScope.launch {
                val n = repo.page(q.copy(filters = q.filters.copy(nextCall = "today")), me, offset = 0, limit = 1).getOrNull()?.total
                update(stage.id) { it.copy(today = n) }
            }
        }
    }

    private fun update(stageId: String, change: (BoardColumn) -> BoardColumn) {
        _columns.value = _columns.value.map { if (it.stage.id == stageId) change(it) else it }
    }

    companion object {
        fun factory(repo: LeadRepository, me: String?) = viewModelFactory { initializer { BoardViewModel(repo, me) } }
    }
}

@Composable
fun BoardView(
    vm: BoardViewModel,
    lookups: Lookups,
    query: LeadQuery,
    zone: ZoneId,
    onOpen: (String) -> Unit,
    onLongPress: ((LeadRow) -> Unit)? = null,
    onCall: ((String) -> Unit)? = null,
    refreshKey: Int = 0
) {
    val columns by vm.columns.collectAsStateWithLifecycle()
    LaunchedEffect(lookups, query, refreshKey) { vm.load(lookups, query) }
    val lanes = rememberLazyListState()
    val scope = rememberCoroutineScope()
    val current by remember { derivedStateOf { lanes.firstVisibleItemIndex } }
    val now = remember(columns) { Instant.now() }
    Column(Modifier.fillMaxSize()) {
        BoardHeader(columns, current, onPick = { i -> scope.launch { lanes.animateScrollToItem(i) } })
        LazyRow(
            Modifier.weight(1f).fillMaxWidth(),
            state = lanes,
            contentPadding = PaddingValues(horizontal = AtSpace.screen, vertical = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            itemsIndexed(columns, key = { _, col -> col.stage.id }) { _, col ->
                BoardLane(col, zone, now, onOpen, onLongPress, onCall, Modifier.width(276.dp).fillMaxHeight())
            }
        }
        if (onLongPress != null && columns.isNotEmpty()) {
            Text(
                stringResource(S.string.board_hint),
                style = At.type.caption,
                color = At.colors.textMuted,
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth().padding(start = AtSpace.screen, end = AtSpace.screen, bottom = 8.dp)
            )
        }
    }
}

/** The top of the board (D284): how many leads in how many stages, a bar of their share, and a tab per stage. */
@Composable
internal fun BoardHeader(columns: List<BoardColumn>, current: Int, onPick: (Int) -> Unit) {
    val c = At.colors
    val total = columns.sumOf { it.total ?: 0 }
    Column(
        Modifier.fillMaxWidth().padding(start = AtSpace.screen, end = AtSpace.screen, top = 10.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Text(stringResource(S.string.board_summary, total, columns.size), style = At.type.bodySmall, color = c.textMuted)
        Row(Modifier.fillMaxWidth().height(8.dp).clip(AtShape.chip).background(c.surfaceMuted)) {
            if (total > 0) {
                columns.forEach { col ->
                    val n = col.total ?: 0
                    if (n > 0) Box(Modifier.weight(n.toFloat()).fillMaxHeight().background(laneColor(col.stage)))
                }
            }
        }
        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            columns.forEachIndexed { i, col ->
                val on = i == current
                val color = laneColor(col.stage)
                Row(
                    Modifier
                        .heightIn(min = 40.dp)
                        .clip(AtShape.chip)
                        .background(if (on) color else c.surface)
                        .let { if (on) it else it.border(1.dp, c.outline, AtShape.chip) }
                        .clickable(role = Role.Tab) { onPick(i) }
                        .semantics {
                            role = Role.Tab
                            selected = on
                        }
                        .padding(horizontal = 14.dp, vertical = 9.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    if (!on) Box(Modifier.size(8.dp).clip(CircleShape).background(color))
                    Text(
                        col.stage.displayName(),
                        style = At.type.label.copy(fontSize = 14.sp),
                        color = if (on) Color.White else c.textBody,
                        maxLines = 1
                    )
                    Text(
                        col.total?.toString() ?: "…",
                        style = At.type.label.copy(fontSize = 13.sp),
                        color = if (on) Color.White.copy(alpha = 0.85f) else c.textMuted
                    )
                }
            }
        }
    }
}

/** The stage's own colour, a little darker so white text reads on it; the app colour when it has none. */
@Composable
private fun laneColor(stage: Stage): Color = stageColor(stage.color)?.darken() ?: At.colors.primary

/** One stage of the board (D284): name and count, late and today counts, then compact cards. */
@Composable
internal fun BoardLane(
    col: BoardColumn,
    zone: ZoneId,
    now: Instant,
    onOpen: (String) -> Unit,
    onLongPress: ((LeadRow) -> Unit)?,
    onCall: ((String) -> Unit)?,
    modifier: Modifier = Modifier
) {
    val c = At.colors
    Column(
        modifier.clip(AtShape.card).background(if (c.isDark) c.surfaceMuted else BoardLaneBg).padding(10.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Column(Modifier.padding(horizontal = 4.dp, vertical = 2.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(Modifier.size(10.dp).clip(CircleShape).background(stageColor(col.stage.color) ?: c.primary))
                Text(
                    col.stage.displayName(),
                    style = At.type.name,
                    color = c.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )
                Text(col.total?.toString() ?: "…", style = At.type.name, color = c.textMuted)
            }
            val late = col.late ?: 0
            val today = col.today ?: 0
            if (late > 0 || today > 0) {
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    if (late > 0) Pill(stringResource(S.string.board_late, late), c.danger, icon = AtIcons.Clock)
                    if (today > 0) Pill(stringResource(S.string.board_today, today), c.warn, icon = AtIcons.Phone)
                }
            }
        }
        when {
            col.error -> Text(stringResource(S.string.board_load_error), style = At.type.bodySmall, color = c.danger.fg)
            col.total == 0 -> Text(stringResource(S.string.board_empty), style = At.type.bodySmall, color = c.textMuted)
            col.total == null -> CircularProgressIndicator(Modifier.padding(8.dp).size(24.dp), strokeWidth = 2.dp)
        }
        LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            items(col.rows, key = { it.id }) { row -> BoardCard(row, zone, now, onOpen, onLongPress, onCall) }
            val more = (col.total ?: 0) - col.rows.size
            if (more > 0) {
                item {
                    Text(
                        stringResource(S.string.board_more, more),
                        style = At.type.label,
                        color = c.textBody,
                        modifier = Modifier.fillMaxWidth().padding(8.dp),
                        textAlign = TextAlign.Center
                    )
                }
            }
        }
    }
}

/** A compact board card (D284): avatar, name, when the next call is, when they last talked, and Call. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun BoardCard(
    row: LeadRow,
    zone: ZoneId,
    now: Instant,
    onOpen: (String) -> Unit,
    onLongPress: ((LeadRow) -> Unit)?,
    onCall: ((String) -> Unit)?
) {
    val c = At.colors
    Row(
        Modifier
            .fillMaxWidth()
            .clip(AtShape.tile)
            .background(c.surface)
            .combinedClickable(onClick = { onOpen(row.id) }, onLongClick = onLongPress?.let { f -> { f(row) } })
            .padding(start = 10.dp, end = 8.dp, top = 10.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        val tone = when (row.rating) {
            "hot" -> c.danger
            "warm" -> c.warn
            else -> c.info
        }
        Avatar(row.name, tone = tone, size = 38.dp, ring = row.rating == "hot")
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(
                    row.name,
                    style = At.type.name,
                    color = c.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false)
                )
                if (row.rating == "hot") Icon(AtIcons.Flame, null, Modifier.size(14.dp), tint = c.danger.fg)
            }
            val group = LeadTime.group(row.nextFollowUpAt, now, zone)
            val due = if (group == NextCallGroup.NOT_SET) {
                stringResource(S.string.board_no_call) to c.danger
            } else {
                dueChip(row, group, now, zone, closed = false)
            }
            val talked = LeadTime.parse(row.lastContactedAt)?.let { at ->
                val days = Duration.between(at, now).toDays()
                if (days < 1) stringResource(S.string.board_talked_today) else stringResource(S.string.board_talked_days, days.toInt())
            } ?: stringResource(S.string.lc_never)
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                due?.let { (text, t) -> Text(text, style = At.type.bodySmall, color = t.fg, maxLines = 1) }
                Text(
                    (if (due != null) "· " else "") + talked,
                    style = At.type.bodySmall,
                    color = c.textMuted,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
        if (onCall != null && row.phone != null && row.closedAt == null) {
            CircleIconButton(
                AtIcons.Phone,
                stringResource(S.string.call_button),
                { onCall(row.id) },
                container = c.ok.bg,
                tint = c.ok.fg,
                size = 40.dp
            )
        }
    }
}

private val BoardLaneBg = Color(0xFFE9EDF4)
