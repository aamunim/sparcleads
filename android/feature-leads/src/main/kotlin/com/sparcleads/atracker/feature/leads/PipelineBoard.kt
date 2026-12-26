package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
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
import androidx.compose.foundation.layout.offset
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
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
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
import com.sparcleads.atracker.core.model.LookupItem
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.NextCallGroup
import com.sparcleads.atracker.core.model.Stage
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Avatar
import com.sparcleads.atracker.core.ui.CircleIconButton
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.Pill
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import kotlin.math.roundToInt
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
    val today: Int? = null,
    /** How many have stayed in this stage [STUCK_DAYS] days or more (D297). */
    val stuck: Int? = null
)

/** After this many days in one stage a card counts as stuck (D297). */
const val STUCK_DAYS = 14

/** Whole days since [stageSince] (D297); null when unknown. */
internal fun daysInStage(stageSince: String?, now: Instant): Int? =
    LeadTime.parse(stageSince)?.let { Duration.between(it, now).toDays().coerceAtLeast(0).toInt() }

/** The columns of the board: the open stages in their order, then Admitted and Not Now when [closed] is on (§2.7, D393). */
internal fun boardStages(lookups: Lookups, courseId: String?, closed: Boolean): List<Stage> {
    // one course: only the stages of its pipeline (D305)
    val used = lookups.stages.filter { it.isActive && (courseId == null || it.usedBy(courseId)) }.sortedBy { it.sortOrder }
    val ends = if (closed) used.filter { it.kind == "won" } + used.filter { it.kind == "lost" } else emptyList()
    return used.filter { it.isOpen } + ends
}

/** One column per open stage, each read through `leads_list` with the list's search and chips (D71). */
class BoardViewModel(private val repo: LeadRepository, private val me: String?) : ViewModel() {
    private val _columns = MutableStateFlow<List<BoardColumn>>(emptyList())
    val columns: StateFlow<List<BoardColumn>> = _columns.asStateFlow()

    fun load(lookups: Lookups, query: LeadQuery, closed: Boolean) {
        val stages = boardStages(lookups, query.pipelineCourse, closed)
        _columns.value = stages.map { BoardColumn(it) }
        stages.forEach { stage ->
            val q = query.copy(stageIds = listOf(stage.id), includeClosed = !stage.isOpen, group = null)
            viewModelScope.launch {
                repo.page(q, me, offset = 0)
                    .onSuccess { page -> update(stage.id) { it.copy(rows = page.rows, total = page.total) } }
                    .onFailure { update(stage.id) { it.copy(error = true) } }
            }
            if (!stage.isOpen) return@forEach
            // the column's late and today counts (D284): the same query with the next-call chip, one row each
            viewModelScope.launch {
                val n = repo.page(q.copy(filters = q.filters.copy(nextCall = "overdue")), me, offset = 0, limit = 1).getOrNull()?.total
                update(stage.id) { it.copy(late = n) }
            }
            viewModelScope.launch {
                val n = repo.page(q.copy(filters = q.filters.copy(nextCall = "today")), me, offset = 0, limit = 1).getOrNull()?.total
                update(stage.id) { it.copy(today = n) }
            }
            viewModelScope.launch {
                val n = repo.page(q.copy(filters = q.filters.copy(stuckDays = STUCK_DAYS)), me, offset = 0, limit = 1).getOrNull()?.total
                update(stage.id) { it.copy(stuck = n) }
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
    /** Drop a card on another stage's tab (D297). */
    onMove: ((LeadRow, Stage) -> Unit)? = null,
    refreshKey: Int = 0,
    /** Settings → Board: Admitted and Not Now get their own columns at the end. */
    closedColumns: Boolean = true
) {
    val columns by vm.columns.collectAsStateWithLifecycle()
    // dragging a card (D297): where the finger is, in root coordinates, and each stage tab's place
    var drag by remember { mutableStateOf<BoardDrag?>(null) }
    val tabs = remember { mutableStateMapOf<String, Rect>() }
    var origin by remember { mutableStateOf(Offset.Zero) }
    val haptic = LocalHapticFeedback.current
    val slop = with(LocalDensity.current) { 12.dp.toPx() }
    val target = drag?.let { d -> tabs.entries.firstOrNull { it.value.contains(d.at) }?.key?.takeIf { it != d.row.stageId } }
    val dragger = if (onMove == null) {
        null
    } else {
        object : BoardDragger {
            override fun start(row: LeadRow, at: Offset) {
                haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                drag = BoardDrag(row, at, at)
            }
            override fun move(by: Offset) {
                drag = drag?.let { it.copy(at = it.at + by) }
            }
            override fun end() {
                val d = drag ?: return
                drag = null
                val to = tabs.entries.firstOrNull { it.value.contains(d.at) }?.key
                when {
                    // held without moving: the action sheet, as before
                    (d.at - d.from).getDistance() < slop -> onLongPress?.invoke(d.row)
                    to != null && to != d.row.stageId -> columns.firstOrNull { it.stage.id == to }?.let { onMove(d.row, it.stage) }
                }
            }
            override fun cancel() {
                drag = null
            }
        }
    }
    val courses = lookups.courses.filter { it.isActive }.sortedBy { it.sortOrder }
    var courseId by rememberSaveable { mutableStateOf<String?>(null) }
    val course = courseId?.takeIf { id -> courses.any { it.id == id } }
    LaunchedEffect(lookups, query, refreshKey, course, closedColumns) {
        vm.load(lookups, query.copy(pipelineCourse = course), closedColumns)
    }
    val lanes = rememberLazyListState()
    val scope = rememberCoroutineScope()
    val current by remember { derivedStateOf { lanes.firstVisibleItemIndex } }
    val now = remember(columns) { Instant.now() }
    Box(Modifier.fillMaxSize().onGloballyPositioned { origin = it.positionInRoot() }) {
        Column(Modifier.fillMaxSize()) {
            if (courses.size > 1) BoardCourses(courses, course) { courseId = it }
            BoardHeader(
                columns,
                current,
                onPick = { i -> scope.launch { lanes.animateScrollToItem(i) } },
                dropTarget = target,
                dragging = drag != null,
                // a lead is admitted or closed on its own page, not by dropping it
                onTabPlaced = { id, r -> if (columns.any { it.stage.id == id && it.stage.isOpen }) tabs[id] = r else tabs.remove(id) }
            )
            LazyRow(
                Modifier.weight(1f).fillMaxWidth(),
                state = lanes,
                contentPadding = PaddingValues(horizontal = AtSpace.screen, vertical = 8.dp),
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                itemsIndexed(columns, key = { _, col -> col.stage.id }) { _, col ->
                    BoardLane(
                        col,
                        zone,
                        now,
                        onOpen,
                        onLongPress,
                        onCall,
                        Modifier.width(276.dp).fillMaxHeight(),
                        dragger.takeIf {
                            col.stage.isOpen
                        }
                    )
                }
            }
            if (onLongPress != null && columns.isNotEmpty()) {
                Text(
                    stringResource(
                        when {
                            drag != null -> S.string.board_drop_hint
                            dragger != null -> S.string.board_hint_drag
                            else -> S.string.board_hint
                        }
                    ),
                    style = At.type.caption,
                    color = At.colors.textMuted,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth().padding(start = AtSpace.screen, end = AtSpace.screen, bottom = 8.dp)
                )
            }
        }
        // the card under the finger while dragging
        drag?.let { d ->
            val p = d.at - origin
            Text(
                d.row.name,
                style = At.type.name,
                color = At.colors.text,
                maxLines = 1,
                modifier = Modifier
                    .offset { IntOffset(p.x.roundToInt() - 40, p.y.roundToInt() - 60) }
                    .clip(AtShape.tile)
                    .background(At.colors.surface)
                    .border(2.dp, At.colors.primary, AtShape.tile)
                    .padding(horizontal = 14.dp, vertical = 10.dp)
            )
        }
    }
}

/** Whose pipeline the board shows (D308): every course, or one with only its own stages and leads. */
@Composable
internal fun BoardCourses(courses: List<LookupItem>, picked: String?, onPick: (String?) -> Unit) {
    Row(
        Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(start = AtSpace.screen, end = AtSpace.screen, top = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        FilterPill(stringResource(S.string.board_all_courses), picked == null, { onPick(null) })
        courses.forEach { FilterPill(it.displayName(), picked == it.id, { onPick(it.id) }) }
    }
}

/** A card being dragged to another stage (D297). */
internal data class BoardDrag(val row: LeadRow, val from: Offset, val at: Offset)

/** What a card tells the board while it is dragged (D297). */
internal interface BoardDragger {
    fun start(row: LeadRow, at: Offset)
    fun move(by: Offset)
    fun end()
    fun cancel()
}

/** The top of the board (D284): how many leads in how many stages, a bar of their share, and a tab per stage. */
@Composable
internal fun BoardHeader(
    columns: List<BoardColumn>,
    current: Int,
    onPick: (Int) -> Unit,
    dropTarget: String? = null,
    dragging: Boolean = false,
    onTabPlaced: (String, Rect) -> Unit = { _, _ -> }
) {
    val c = At.colors
    val open = columns.filter { it.stage.isOpen }
    val total = open.sumOf { it.total ?: 0 }
    Column(
        Modifier.fillMaxWidth().padding(start = AtSpace.screen, end = AtSpace.screen, top = 10.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Text(stringResource(S.string.board_summary, total, open.size), style = At.type.bodySmall, color = c.textMuted)
        Row(Modifier.fillMaxWidth().height(8.dp).clip(AtShape.chip).background(c.surfaceMuted)) {
            if (total > 0) {
                open.forEach { col ->
                    val n = col.total ?: 0
                    if (n > 0) Box(Modifier.weight(n.toFloat()).fillMaxHeight().background(laneColor(col.stage)))
                }
            }
        }
        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            columns.forEachIndexed { i, col ->
                // while a card is dragged, the tab under it lights up as the place to drop (D297)
                val on = if (dragging) col.stage.id == dropTarget else i == current
                val color = laneColor(col.stage)
                val drop = dragging && col.stage.isOpen
                Row(
                    Modifier
                        .onGloballyPositioned { onTabPlaced(col.stage.id, it.boundsInRoot()) }
                        .heightIn(min = 40.dp)
                        .clip(AtShape.chip)
                        .background(if (on) color else c.surface)
                        .let { if (on) it else it.border(if (drop) 2.dp else 1.dp, if (drop) color else c.outline, AtShape.chip) }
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
    modifier: Modifier = Modifier,
    dragger: BoardDragger? = null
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
            val stuck = col.stuck ?: 0
            if (late > 0 || today > 0 || stuck > 0) {
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.horizontalScroll(rememberScrollState())) {
                    if (late > 0) Pill(stringResource(S.string.board_late, late), c.danger, icon = AtIcons.Clock)
                    if (today > 0) Pill(stringResource(S.string.board_today, today), c.warn, icon = AtIcons.Phone)
                    if (stuck > 0) Pill(stringResource(S.string.board_stuck, stuck, STUCK_DAYS), c.neutral, icon = AtIcons.Timer)
                }
            }
        }
        when {
            col.error -> Text(stringResource(S.string.board_load_error), style = At.type.bodySmall, color = c.danger.fg)
            col.total == 0 -> Text(stringResource(S.string.board_empty), style = At.type.bodySmall, color = c.textMuted)
            col.total == null -> CircularProgressIndicator(Modifier.padding(8.dp).size(24.dp), strokeWidth = 2.dp)
        }
        LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            items(col.rows, key = { it.id }) { row ->
                BoardCard(row, zone, now, onOpen, onLongPress, onCall, dragger, col.stage.staleDays, closed = !col.stage.isOpen)
            }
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
    onCall: ((String) -> Unit)?,
    dragger: BoardDragger? = null,
    staleDays: Int? = null,
    closed: Boolean = false
) {
    val c = At.colors
    var place by remember { mutableStateOf(Offset.Zero) }
    Row(
        Modifier
            .fillMaxWidth()
            .clip(AtShape.tile)
            .background(c.surface)
            .let { m ->
                if (dragger == null) {
                    m.combinedClickable(onClick = { onOpen(row.id) }, onLongClick = onLongPress?.let { f -> { f(row) } })
                } else {
                    // hold, then drag onto a stage tab (D297); hold and let go opens the action sheet
                    m.combinedClickable(onClick = { onOpen(row.id) })
                        .onGloballyPositioned { place = it.positionInRoot() }
                        .pointerInput(row.id) {
                            detectDragGesturesAfterLongPress(
                                onDragStart = { dragger.start(row, place + it) },
                                onDrag = { ch, by ->
                                    ch.consume()
                                    dragger.move(by)
                                },
                                onDragEnd = { dragger.end() },
                                onDragCancel = { dragger.cancel() }
                            )
                        }
                }
            }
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
            val due = if (closed) {
                null
            } else if (group == NextCallGroup.NOT_SET) {
                stringResource(S.string.board_no_call) to c.danger
            } else {
                dueChip(row, group, now, zone, closed = false)
            }
            val talked = LeadTime.parse(row.lastContactedAt)?.let { at ->
                val days = Duration.between(at, now).toDays()
                if (days < 1) stringResource(S.string.board_talked_today) else stringResource(S.string.board_talked_days, days.toInt())
            } ?: stringResource(S.string.lc_never)
            due?.let { (text, t) -> Text(text, style = At.type.bodySmall, color = t.fg, maxLines = 1, overflow = TextOverflow.Ellipsis) }
            // days in this stage (D297), warm once it counts as stuck
            val days = daysInStage(row.stageSince, now)
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(talked, style = At.type.caption, color = c.textMuted, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (days != null) {
                    Text(
                        "· " + stringResource(S.string.board_stage_days, days),
                        style = At.type.caption,
                        color = if (!closed && days >= (staleDays ?: STUCK_DAYS)) c.warn.fg else c.textMuted,
                        maxLines = 1
                    )
                }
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
