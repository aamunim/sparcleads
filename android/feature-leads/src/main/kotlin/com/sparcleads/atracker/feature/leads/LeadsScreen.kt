package com.sparcleads.atracker.feature.leads

import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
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
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.sparcleads.atracker.core.data.ListDesignPrefs
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ActivityFilter
import com.sparcleads.atracker.core.model.LeadFilters
import com.sparcleads.atracker.core.model.LeadGroup
import com.sparcleads.atracker.core.model.LeadRow
import com.sparcleads.atracker.core.model.LeadSort
import com.sparcleads.atracker.core.model.NextCallGroup
import com.sparcleads.atracker.core.model.SavedFilter
import com.sparcleads.atracker.core.model.ScoreBand
import com.sparcleads.atracker.core.model.papersBadgeShown
import com.sparcleads.atracker.core.model.staleDaysFor
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtFab
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSearchField
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Avatar
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.CircleIconButton
import com.sparcleads.atracker.core.ui.DotLine
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.Tone
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/** What the list screen asks the view model to do; a screenshot test passes no-ops. */
class LeadsActions(
    val search: (String) -> Unit = {},
    val sort: (LeadSort) -> Unit = {},
    val group: (LeadGroup?) -> Unit = {},
    val toggleMine: () -> Unit = {},
    val toggleStarred: () -> Unit = {},
    val toggleClosed: () -> Unit = {},
    val toggleAiHot: () -> Unit = {},
    val refresh: () -> Unit = {},
    val star: (LeadRow) -> Unit = {},
    val loadMore: () -> Unit = {},
    val clearSearch: () -> Boolean = { false },
    val setFilters: (LeadFilters) -> Unit = {},
    val openFilters: () -> Unit = {},
    val saveFilter: (ViewEdit) -> Unit = {},
    val applyView: (SavedFilter) -> Unit = {},
    val deleteSavedFilter: (SavedFilter) -> Unit = {},
    val peek: (String) -> Unit = {},
    val closePeek: () -> Unit = {},
    val peekNote: (String) -> Unit = {},
    val togglePin: () -> Unit = {},
    val toggleHot: () -> Unit = {},
    val toggleTodayCalls: () -> Unit = {},
    /** How many leads the filter sheet's picks would show; null when unknown. */
    val countFor: suspend (LeadFilters) -> Int? = { null },
    val toggleCounter: (LeadFilters) -> Unit = {}
)

@Composable
fun LeadsScreen(
    vm: LeadsViewModel,
    zone: ZoneId,
    canAdd: Boolean,
    onOpen: (String) -> Unit,
    onAdd: () -> Unit,
    onBack: () -> Unit,
    board: (@Composable (onLongPress: (LeadRow) -> Unit) -> Unit)? = null,
    onDuplicates: (() -> Unit)? = null,
    onHandovers: (() -> Unit)? = null,
    onCall: ((String) -> Unit)? = null,
    showBack: Boolean = true,
    bulk: (@Composable (ids: List<String>, clear: () -> Unit) -> Unit)? = null,
    rowActions: LeadActionHandlers? = null
) {
    val state by vm.state.collectAsStateWithLifecycle()
    LeadsContent(
        state = state,
        actions = LeadsActions(
            search = vm::search,
            sort = vm::sort,
            group = vm::group,
            toggleMine = vm::toggleMine,
            toggleStarred = vm::toggleStarred,
            toggleClosed = vm::toggleClosed,
            toggleAiHot = vm::toggleAiHot,
            refresh = vm::refresh,
            star = vm::star,
            loadMore = vm::loadMore,
            clearSearch = vm::clearSearch,
            setFilters = vm::setFilters,
            openFilters = vm::openFilters,
            saveFilter = vm::saveFilter,
            applyView = vm::applyView,
            deleteSavedFilter = vm::deleteSavedFilter,
            peek = vm::openPeek,
            closePeek = vm::closePeek,
            peekNote = vm::peekNote,
            togglePin = vm::togglePin,
            toggleHot = vm::toggleHot,
            toggleTodayCalls = vm::toggleTodayCalls,
            countFor = vm::countFor,
            toggleCounter = vm::toggleCounter
        ),
        zone = zone,
        canAdd = canAdd,
        onOpen = onOpen,
        onAdd = onAdd,
        onBack = onBack,
        board = board,
        onDuplicates = onDuplicates,
        onHandovers = onHandovers,
        onCall = onCall,
        showBack = showBack,
        bulk = bulk,
        rowActions = rowActions
    )
}

/** The Leads tab (mockup #3): header with search and filter chips, then one card per lead. */
@Composable
fun LeadsContent(
    state: LeadsState,
    actions: LeadsActions,
    zone: ZoneId,
    canAdd: Boolean,
    onOpen: (String) -> Unit,
    onAdd: () -> Unit,
    onBack: () -> Unit,
    board: (@Composable (onLongPress: (LeadRow) -> Unit) -> Unit)? = null,
    onDuplicates: (() -> Unit)? = null,
    onHandovers: (() -> Unit)? = null,
    onCall: ((String) -> Unit)? = null,
    showBack: Boolean = true,
    bulk: (@Composable (ids: List<String>, clear: () -> Unit) -> Unit)? = null,
    rowActions: LeadActionHandlers? = null
) {
    val c = At.colors
    // marked leads (§2.4.11): cleared when the search, filters or sort change
    var marked by remember { mutableStateOf(setOf<String>()) }
    LaunchedEffect(state.query) { marked = emptySet() }
    // the long-press action sheet (D279): opens when nothing is marked; while marking, a long press marks
    var actionRow by remember { mutableStateOf<LeadRow?>(null) }
    var actionMode by remember { mutableStateOf("main") }
    var sortOpen by remember { mutableStateOf(false) }
    var groupOpen by remember { mutableStateOf(false) }
    var boardMode by rememberSaveable { mutableStateOf(false) }
    var filterOpen by rememberSaveable { mutableStateOf(false) }
    if (filterOpen) {
        LeadFilterBody(
            start = state.query.filters,
            order = state.filterOrder,
            lookups = state.lookups,
            lists = state.filterLists,
            aiChance = state.aiChance,
            saved = state.savedFilters,
            me = state.me,
            canShare = state.canShareFilters,
            error = state.filterError,
            nextCallCounts = state.nextCallCounts,
            countFor = actions.countFor,
            onApply = {
                actions.setFilters(it)
                filterOpen = false
            },
            sort = state.query.sort,
            group = state.query.group,
            roles = state.viewRoles,
            onApplyView = {
                actions.applyView(it)
                filterOpen = false
            },
            onSave = actions.saveFilter,
            onDeleteSaved = actions.deleteSavedFilter,
            onBack = { filterOpen = false }
        )
        return
    }
    val listState = rememberLazyListState()
    BackHandler {
        if (marked.isNotEmpty()) {
            marked = emptySet()
        } else if (!actions.clearSearch()) {
            onBack()
        }
    }

    // load the next page when the last rows come into view
    val nearEnd by remember { derivedStateOf { listState.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: 0 } }
    LaunchedEffect(nearEnd, state.rows.size) { if (nearEnd >= state.rows.size - 5) actions.loadMore() }

    if (sortOpen) {
        SortSheet(state.query.sort, state.aiChance, onPick = {
            actions.sort(it)
            sortOpen = false
        }, onDismiss = { sortOpen = false })
    }
    if (groupOpen) {
        AtSheet(title = stringResource(S.string.leads_group), onDismiss = { groupOpen = false }) {
            GroupOptions(state.query.group) {
                actions.group(it)
                groupOpen = false
            }
        }
    }

    Box(Modifier.fillMaxSize().background(c.background)) {
        Column(Modifier.fillMaxSize().widthIn(max = 640.dp).align(Alignment.TopCenter)) {
            Column(
                Modifier
                    .fillMaxWidth()
                    .background(c.surface)
                    .statusBarsPadding()
                    .padding(bottom = 12.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                if (marked.isNotEmpty()) {
                    AtTopBar(
                        stringResource(S.string.bulk_selected, marked.size),
                        onBack = { marked = emptySet() },
                        backLabel = stringResource(S.string.leads_clear_marks)
                    ) {
                        AtButton(
                            stringResource(S.string.bulk_all, minOf(state.rows.size, 2000)),
                            { marked = state.rows.take(2000).map { it.id }.toSet() },
                            kind = ButtonKind.Tonal,
                            compact = true
                        )
                    }
                } else {
                    AtTopBar(
                        stringResource(S.string.leads_title),
                        onBack = if (showBack) onBack else null,
                        count = if (!state.loading || state.rows.isNotEmpty()) groupedNumber(state.total) else null
                    ) {
                        onHandovers?.let { CircleIconButton(AtIcons.Handshake, stringResource(S.string.leads_handovers_a11y), it) }
                        onDuplicates?.let { CircleIconButton(AtIcons.GitMerge, stringResource(S.string.leads_dups_a11y), it) }
                        if (board != null) {
                            CircleIconButton(
                                if (boardMode) AtIcons.List else AtIcons.Kanban,
                                stringResource(if (boardMode) S.string.leads_list_a11y else S.string.leads_board_a11y),
                                { boardMode = !boardMode },
                                container = if (boardMode) c.info.bg else c.surfaceMuted,
                                tint = if (boardMode) c.primary else c.text
                            )
                        }
                    }
                }
                Row(
                    Modifier.padding(horizontal = AtSpace.screen),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    AtSearchField(state.query.search, actions.search, stringResource(S.string.leads_search_hint), Modifier.weight(1f))
                    // 📌 keep in place (D278): the sort, chips and filters stay for the next time
                    val pinContext = LocalContext.current
                    val keptText = stringResource(S.string.leads_pin_kept)
                    val freeText = stringResource(S.string.leads_pin_freed)
                    CircleIconButton(
                        AtIcons.Pin,
                        stringResource(if (state.pinned) S.string.leads_pin_on else S.string.leads_pin),
                        {
                            Toast.makeText(pinContext, if (state.pinned) freeText else keptText, Toast.LENGTH_SHORT).show()
                            actions.togglePin()
                        },
                        container = if (state.pinned) c.primary else c.surfaceMuted,
                        tint = if (state.pinned) c.onPrimary else c.textMuted
                    )
                }
                // late, today, never called, hot: one tap shows those leads (D282)
                if (marked.isEmpty() && !boardMode) {
                    LeadCounterRow(
                        state.counters,
                        state.query.filters,
                        actions.toggleCounter,
                        Modifier.padding(horizontal = AtSpace.screen)
                    )
                }
                Row(
                    Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = AtSpace.screen),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    // sort, filters and 📌 keep in place first; then the quick chips (D278)
                    FilterPill(
                        stringResource(S.string.leads_sort_chip, stringResource(sortLabel(state.query.sort))),
                        state.query.sort != LeadSort.NEXT_CALL,
                        { sortOpen = true },
                        icon = sortIcon(state.query.sort)
                    )
                    val n = state.query.filters.count
                    FilterPill(
                        if (n > 0) stringResource(S.string.lfs_chip_n, n) else stringResource(S.string.lfs_chip),
                        n > 0,
                        {
                            actions.openFilters()
                            filterOpen = true
                        },
                        icon = AtIcons.SlidersHorizontal
                    )
                    // the board is grouped by stage already
                    if (!boardMode) {
                        val g = state.query.group
                        FilterPill(
                            if (g == null) {
                                stringResource(S.string.leads_group)
                            } else {
                                stringResource(S.string.leads_group_chip, stringResource(groupByLabel(g)))
                            },
                            g != null,
                            { groupOpen = true },
                            icon = AtIcons.Layers
                        )
                    }
                }
                val views = state.savedFilters.filter { it.chip }
                if (views.isNotEmpty()) {
                    ViewChips(
                        views,
                        state.query.filters,
                        state.query.sort.key,
                        state.query.group?.key,
                        actions.applyView
                    )
                }
                Row(
                    Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = AtSpace.screen),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    val f = state.query.filters
                    FilterPill(stringResource(S.string.leads_my_list), state.query.mine, actions.toggleMine, icon = AtIcons.User)
                    FilterPill(stringResource(S.string.leads_starred), state.query.starred, actions.toggleStarred, icon = AtIcons.Star)
                    // 🔥 Hot and Today's calls are the counters above now (D282)
                    // ⚡ quick activity chips (§6.4)
                    ActivityFilter.QUICK.forEach { (key, q) ->
                        FilterPill(stringResource(quickLabel(key)), f.activity == q, {
                            actions.setFilters(f.copy(activity = if (f.activity == q) null else q))
                        })
                    }
                    if (state.aiChance) FilterPill(stringResource(S.string.chance_ai_hot), state.query.aiHot, actions.toggleAiHot)
                    FilterPill(stringResource(S.string.leads_closed_too), state.query.includeClosed, actions.toggleClosed)
                }
                // the strip that says what an activity filter is looking for
                val act = state.query.filters.activity
                if (act != null) {
                    Row(
                        Modifier
                            .padding(horizontal = AtSpace.screen)
                            .fillMaxWidth()
                            .clip(AtShape.card)
                            .background(c.info.bg)
                            .padding(start = 12.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            "⚡ " + activityWords(act, state),
                            style = At.type.bodySmall,
                            color = c.info.fg,
                            modifier = Modifier.weight(1f),
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )
                        IconButton(onClick = { actions.setFilters(state.query.filters.copy(activity = null)) }) {
                            Icon(AtIcons.X, stringResource(S.string.lfs_a_clear_a11y), tint = c.info.fg)
                        }
                    }
                }
            }
            HorizontalDivider(color = c.outline)
            when {
                boardMode && board != null -> board {
                    if (rowActions != null) {
                        actionMode = "main"
                        actionRow = it
                    }
                }
                state.error && state.rows.isEmpty() -> EmptyState(
                    stringResource(S.string.leads_load_error),
                    icon = AtIcons.WifiOff,
                    action = stringResource(S.string.common_retry),
                    onAction = actions.refresh
                )
                !state.loading && state.rows.isEmpty() -> EmptyState(
                    stringResource(if (state.filtered) S.string.leads_no_match else S.string.leads_empty_title),
                    body = stringResource(if (state.filtered) S.string.leads_no_match_body else S.string.leads_empty_body),
                    icon = if (state.filtered) AtIcons.Search else AtIcons.Users,
                    action = if (!state.filtered && canAdd) stringResource(S.string.leads_add) else null,
                    onAction = onAdd
                )
                else -> Column(Modifier.weight(1f)) {
                    LeadList(
                        state.rows, state, zone, listState, marked, onOpen = { id ->
                            if (marked.isNotEmpty()) marked = if (id in marked) marked - id else marked + id else onOpen(id)
                        }, onMark = { id ->
                            val row = state.rows.firstOrNull { it.id == id }
                            if (marked.isEmpty() && rowActions != null && row != null) {
                                actionMode = "main"
                                actionRow = row
                            } else if (bulk != null) {
                                marked = if (id in marked) marked - id else marked + id
                            }
                        }, onStar = actions.star, onCall = onCall, onPeek = actions.peek, onSms = rowActions?.onSms,
                        onNext = if (rowActions !=
                            null
                        ) {
                            { row ->
                                actionMode = "next"
                                actionRow = row
                            }
                        } else {
                            null
                        }
                    )
                }
            }
            if (marked.isNotEmpty() && bulk != null) bulk(marked.toList()) { marked = emptySet() }
        }
        actionRow?.let { row ->
            val h = rowActions
            if (h != null) {
                LeadActionSheet(
                    row,
                    state.lookups,
                    zone,
                    if (bulk != null && !boardMode) h.withSelectMany { marked = setOf(it) } else h,
                    startMode = actionMode,
                    onDismiss = { actionRow = null }
                )
            }
        }
        // the peek sheet behind a card's last call or note (D277)
        state.peek?.let { p ->
            state.rows.firstOrNull { it.id == p.leadId }?.let { row ->
                LeadPeekSheet(row, state, p, zone, actions.closePeek, actions.peekNote, onCall, onOpen)
            }
        }
        if (canAdd && marked.isEmpty() && !(boardMode && board != null)) {
            AtFab(onAdd, stringResource(S.string.leads_add), Modifier.align(Alignment.BottomEnd).padding(AtSpace.screen))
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
    onStar: (LeadRow) -> Unit,
    onCall: ((String) -> Unit)?,
    onPeek: (String) -> Unit = {},
    onSms: ((LeadRow) -> Unit)? = null,
    onNext: ((LeadRow) -> Unit)? = null
) {
    val now = remember(rows) { Instant.now() }
    val classic = ListDesignPrefs.design(LocalContext.current).collectAsStateWithLifecycle().value == ListDesignPrefs.CLASSIC
    // group headings only when sorted by next call (§2.4 item 13)
    val by = state.query.group
    val grouped = by == null && state.query.sort == LeadSort.NEXT_CALL && state.query.search.isBlank()
    LazyColumn(
        state = listState,
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(start = AtSpace.screen, end = AtSpace.screen, top = 12.dp, bottom = 96.dp),
        verticalArrangement = Arrangement.spacedBy(if (classic) 4.dp else 10.dp)
    ) {
        var lastGroup: NextCallGroup? = null
        // the picked grouping (D308); rows of an earlier load carry no count yet
        var lastKey: String? = null
        rows.forEachIndexed { i, row ->
            if (by != null && row.groupN != null && (i == 0 || row.groupKey != lastKey)) {
                lastKey = row.groupKey
                item(key = "by-$i") {
                    CapText(groupHeading(row, by, state.lookups), Modifier.padding(start = 4.dp, top = 4.dp), color = At.colors.textMuted)
                }
            }
            val group = LeadTime.group(row.nextFollowUpAt, now, zone)
            if (grouped && group != lastGroup) {
                lastGroup = group
                item(key = "g-${group.name}") {
                    CapText(
                        stringResource(groupLabel(group)),
                        Modifier.padding(start = 4.dp, top = 4.dp),
                        color = if (group == NextCallGroup.OVERDUE) At.colors.danger.fg else At.colors.textMuted
                    )
                }
            }
            item(key = row.id) {
                if (classic) {
                    ClassicLeadRow(row, state, zone, now, group, row.id in marked, onOpen, onMark, onCall)
                } else {
                    LeadCard(row, state, zone, now, group, row.id in marked, onOpen, onMark, onStar, onCall, onPeek, onSms, onNext)
                }
            }
        }
        if (state.loading) {
            item {
                Box(Modifier.fillMaxWidth().padding(16.dp), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(color = At.colors.primary)
                }
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class, ExperimentalLayoutApi::class)
@Composable
internal fun LeadCard(
    row: LeadRow,
    state: LeadsState,
    zone: ZoneId,
    now: Instant,
    group: NextCallGroup,
    isMarked: Boolean,
    onOpen: (String) -> Unit,
    onMark: (String) -> Unit,
    onStar: (LeadRow) -> Unit,
    onCall: ((String) -> Unit)?,
    onPeek: (String) -> Unit = {},
    onSms: ((LeadRow) -> Unit)? = null,
    onNext: ((LeadRow) -> Unit)? = null
) {
    val c = At.colors
    val stage = state.lookups.stage(row.stageId)
    val closed = row.closedAt != null
    val tone = when (row.rating) {
        "hot" -> c.danger
        "warm" -> c.warn
        else -> c.info
    }
    val shape = AtShape.card
    // the facts picked in Settings → Lead cards → Card design (D307); more than two get the card's full width
    val meta = cardFactTexts(row, state, now, zone).ifEmpty { listOfNotNull(row.contact) }
    val wide = meta.size > 2
    // the new card (D282): who and the big call button on top, then one row of chips, then the last call or note
    Column(
        Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(if (isMarked) c.info.bg else c.surface)
            .border(if (isMarked) 2.dp else 1.dp, if (isMarked) c.primary else c.outline, shape)
            .combinedClickable(onClick = { onOpen(row.id) }, onLongClick = { onMark(row.id) })
            .alpha(if (closed) 0.6f else 1f)
            .padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            if (isMarked) {
                Box(Modifier.size(46.dp).clip(CircleShape).background(c.primary), contentAlignment = Alignment.Center) {
                    Icon(AtIcons.Check, null, Modifier.size(22.dp), tint = c.onPrimary)
                }
            } else {
                Avatar(
                    row.name,
                    tone = if (closed) c.neutral else tone,
                    size = 46.dp,
                    ring = !closed && (row.rating == "hot" || row.rating == "warm")
                )
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(
                        row.name,
                        style = At.type.name.copy(fontSize = 16.sp),
                        color = c.text,
                        // three buttons leave less room, so a long name goes on to a second line
                        maxLines = if (state.cardDesign.actions.size > 2) 2 else 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, false)
                    )
                    if (!closed && row.rating == "hot") Icon(AtIcons.Flame, null, Modifier.size(16.dp), tint = c.warn.strong)
                    val starLabel = stringResource(if (row.starred) S.string.lcard_unstar_a11y else S.string.lcard_star_a11y, row.name)
                    Icon(
                        AtIcons.Star,
                        starLabel,
                        Modifier.size(28.dp).clip(CircleShape).clickable { onStar(row) }.padding(5.dp),
                        tint = if (row.starred) c.warn.strong else c.textFaint.copy(alpha = 0.6f)
                    )
                }
                if (meta.isNotEmpty() && !wide) CardFactsLine(meta, 1)
            }
            if (!closed) CardButtons(row, state.cardDesign.actions, onCall, onSms, onPeek, onNext)
        }
        if (wide) CardFactsLine(meta, 3)
        val chips = buildList {
            stage?.let { st ->
                val col = stageColor(st.color)
                add(Triple(st.displayName(), if (col != null) stageTone(col, c.isDark) else c.sky, null))
            }
            dueChip(row, group, now, zone, closed)?.let { (text, t) -> add(Triple(text, t, AtIcons.Clock)) }
            matchLabel(row.match)?.let { add(Triple(stringResource(it), c.info, null)) }
            row.papers?.takeIf {
                papersBadgeShown(stage, row.admittedAt != null, state.papersFrom, state.lookups.stages)
            }?.let { p -> add(Triple("📄 ${p.received}/${p.required}", if (p.received >= p.required) c.ok else c.warn, null)) }
            if (!closed && row.aiChance != null) {
                // the AI chance replaces the rule-based score when there is one
                add(Triple("🔮 ${row.aiChance}%", chanceTone(row.aiLevel), null))
            } else if (!closed) {
                ScoreBand.of(row.score)?.let { band ->
                    add(Triple(stringResource(scoreBandLabel(band)) + (row.score?.let { " · $it%" } ?: ""), c.ai, null))
                }
            }
            state.cardDesign.badges.filter { it.shows(row, state.factsOf(row, zone), stageDays(row, now)) }.forEach {
                add(Triple(it.text, badgeTone(it.color), null))
            }
            if (closed) add(Triple(stringResource(S.string.lead_closed), c.neutral, null))
        }
        if (chips.isNotEmpty()) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                chips.forEach { (t, tn, ic) -> Pill(t, tn, icon = ic) }
            }
        }
        state.callLocks[row.id]?.let { k ->
            DotLine(stringResource(S.string.lcard_on_call, k.byName ?: "—", k.minutes), c.danger.fg)
        }
        val last = LeadTime.parse(row.lastContactedAt)
        val stale = staleDaysFor(last, now, stage?.staleDays ?: state.staleDays, open = !closed)
        if (stale != null) DotLine(stringResource(S.string.lcard_stale, stale), c.warn.fg)
        row.activity?.let { h ->
            val af = state.query.filters.activity
            val kind = af?.kind
            val what = if (kind == "call" && h.info != null && h.info in ActivityFilter.OUTCOMES) {
                stringResource(activityOutcomeLabel(h.info!!))
            } else if (kind == "wa_open" && af?.outcome != null) {
                stringResource(activityOutcomeLabel(af.outcome!!))
            } else {
                stringResource(activityKindLabel(kind ?: "call"))
            }
            // today: the time only; earlier: the day only, so the line stays short
            val atTime = LeadTime.parse(h.at)?.atZone(zone)
            val whenText = when {
                atTime == null -> ""
                atTime.toLocalDate() == now.atZone(zone).toLocalDate() ->
                    atTime.format(java.time.format.DateTimeFormatter.ofPattern("h:mm a", java.util.Locale.ENGLISH))
                else -> LeadTime.day(h.at, zone).orEmpty()
            }
            val line = stringResource(S.string.lcard_act_line, what, h.n, whenText) + (h.by?.let { " · $it" } ?: "")
            DotLine(line, c.primary)
        }
        row.wa?.takeIf { it.opens > 0 }?.let { w ->
            DotLine(
                if (w.sent >
                    0
                ) {
                    stringResource(S.string.lcard_wa_today_sent, w.opens, w.sent)
                } else {
                    stringResource(S.string.lcard_wa_today, w.opens)
                },
                c.whatsapp.fg
            )
        }
        val touch = row.lastTouch
        when {
            // the last call or note stays on the card; a tap opens the peek sheet (D277)
            touch != null -> LastTouchStrip(touch, row.name, zone) { onPeek(row.id) }
            stale != null -> {}
            last != null -> DotLine(
                stringResource(S.string.lcard_last_contact, LeadTime.dayTime(row.lastContactedAt, zone).orEmpty()),
                c.ok.fg
            )
            !closed -> DotLine(stringResource(S.string.lcard_not_called), c.textFaint)
        }
    }
}

/**
 * The next-call chip of the new card (D282): "20 min late" or "Late · 12 Dec" in red, "Today 3:00 PM"
 * in amber, otherwise the day in grey.
 */
@Composable
internal fun dueChip(row: LeadRow, group: NextCallGroup, now: Instant, zone: ZoneId, closed: Boolean): Pair<String, Tone>? {
    if (closed) return null
    val c = At.colors
    val atI = LeadTime.parse(row.nextFollowUpAt) ?: return null
    val at = atI.atZone(zone)
    val locale = LocalConfiguration.current.locales[0]
    return when (group) {
        NextCallGroup.OVERDUE -> {
            val mins = java.time.Duration.between(atI, now).toMinutes()
            when {
                at.toLocalDate() != now.atZone(zone).toLocalDate() ->
                    stringResource(S.string.lcard_due_late, at.format(DateTimeFormatter.ofPattern("d MMM", locale)))
                mins < 60 -> stringResource(S.string.lcard_due_late_min, mins.coerceAtLeast(1).toInt())
                else -> stringResource(S.string.lcard_due_late_h, (mins / 60).toInt())
            } to c.danger
        }
        NextCallGroup.TODAY -> stringResource(S.string.lcard_due_today, at.format(DateTimeFormatter.ofPattern("h:mm a", locale))) to c.warn
        NextCallGroup.TOMORROW -> stringResource(S.string.lcard_tomorrow) to c.neutral
        NextCallGroup.THIS_WEEK -> at.format(DateTimeFormatter.ofPattern("EEE", locale)) to c.neutral
        else -> at.format(DateTimeFormatter.ofPattern("d MMM", locale)) to c.neutral
    }
}

/** Classic list design (D227): one dense line per lead, no avatar or chips, so more fit on a screen. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ClassicLeadRow(
    row: LeadRow,
    state: LeadsState,
    zone: ZoneId,
    now: Instant,
    group: NextCallGroup,
    isMarked: Boolean,
    onOpen: (String) -> Unit,
    onMark: (String) -> Unit,
    onCall: ((String) -> Unit)?
) {
    val c = At.colors
    val stage = state.lookups.stage(row.stageId)
    val closed = row.closedAt != null
    val shape = AtShape.tile
    Row(
        Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(if (isMarked) c.info.bg else c.surface)
            .border(if (isMarked) 2.dp else 1.dp, if (isMarked) c.primary else c.outline, shape)
            .combinedClickable(onClick = { onOpen(row.id) }, onLongClick = { onMark(row.id) })
            .alpha(if (closed) 0.6f else 1f)
            .padding(start = 12.dp, end = 6.dp, top = 8.dp, bottom = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        if (isMarked) Icon(AtIcons.Check, null, Modifier.size(18.dp), tint = c.primary)
        Column(Modifier.weight(1f)) {
            Text(row.name, style = At.type.name, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                val col = stage?.let { stageColor(it.color) }
                Box(Modifier.size(8.dp).clip(CircleShape).background(col ?: c.textFaint))
                Text(
                    listOfNotNull(stage?.displayName(), row.phone).joinToString(" · "),
                    style = At.type.bodySmall,
                    color = c.textMuted,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
        if (row.starred) Icon(AtIcons.Star, null, Modifier.size(16.dp), tint = c.warn.strong)
        staleDaysFor(LeadTime.parse(row.lastContactedAt), now, stage?.staleDays ?: state.staleDays, open = !closed)?.let { d ->
            Text(stringResource(S.string.lcard_stale_short, d), style = At.type.bodySmall, color = c.warn.fg, maxLines = 1)
        }
        nextCallPill(row, group, zone, closed)?.let { (text, t) -> Pill(text, t) }
        if (!closed && row.phone != null && onCall != null) {
            CircleIconButton(AtIcons.Phone, stringResource(S.string.lcard_call_a11y, row.name), {
                onCall(row.id)
            }, container = c.ok.bg, tint = c.ok.fg, size = 36.dp)
        }
    }
}

/** The next-call pill on a card: red when late, amber with the time today, grey otherwise. */
@Composable
private fun nextCallPill(row: LeadRow, group: NextCallGroup, zone: ZoneId, closed: Boolean): Pair<String, Tone>? {
    if (closed) return null
    val c = At.colors
    val at = LeadTime.parse(row.nextFollowUpAt)?.atZone(zone) ?: return null
    val locale = LocalConfiguration.current.locales[0]
    return when (group) {
        NextCallGroup.OVERDUE -> at.format(DateTimeFormatter.ofPattern("d MMM", locale)) to c.danger
        NextCallGroup.TODAY -> at.format(DateTimeFormatter.ofPattern("h:mm a", locale)) to c.warn
        NextCallGroup.TOMORROW -> stringResource(S.string.lcard_tomorrow) to c.neutral
        NextCallGroup.THIS_WEEK -> at.format(DateTimeFormatter.ofPattern("EEE", locale)) to c.neutral
        else -> at.format(DateTimeFormatter.ofPattern("d MMM", locale)) to c.neutral
    }
}

/** A darker shade of a stage colour, for text on its own light tint. */
internal fun Color.darken(f: Float = 0.62f) = Color(red * f, green * f, blue * f, 1f)

/** A lighter shade of a stage colour, for text on its tint in dark mode (D282). */
internal fun Color.lighten(f: Float = 0.55f) = Color(red + (1 - red) * f, green + (1 - green) * f, blue + (1 - blue) * f, 1f)

/** A stage's chip colours that read in both light and dark mode (D282). */
internal fun stageTone(col: Color, dark: Boolean) =
    if (dark) Tone(col.lighten(), col.copy(alpha = 0.30f)) else Tone(col.darken(), col.copy(alpha = 0.16f))

private fun groupedNumber(n: Int): String = java.text.NumberFormat.getIntegerInstance().format(n)

/** The sort sheet (D278): one row per sort with its icon, the picked one marked. */
@Composable
private fun SortSheet(current: LeadSort, aiChance: Boolean, onPick: (LeadSort) -> Unit, onDismiss: () -> Unit) {
    AtSheet(title = stringResource(S.string.leads_sort_title), onDismiss = onDismiss) {
        SortOptions(current, aiChance, onPick)
    }
}

/** The inside of the sort sheet, also used by the screenshots. */
@Composable
internal fun SortOptions(current: LeadSort, aiChance: Boolean, onPick: (LeadSort) -> Unit) {
    val c = At.colors
    Column(Modifier.fillMaxWidth().selectableGroup()) {
        LeadSort.entries.filter { !it.ai || aiChance }.forEach { s ->
            val on = s == current
            Row(
                Modifier
                    .fillMaxWidth()
                    .clip(AtShape.tile)
                    .background(if (on) c.info.bg else c.surface)
                    .selectable(selected = on, role = Role.RadioButton, onClick = { onPick(s) })
                    .padding(horizontal = 12.dp, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Icon(sortIcon(s), null, Modifier.size(20.dp), tint = if (on) c.primary else c.textMuted)
                Text(
                    stringResource(sortLabel(s)),
                    style = At.type.body,
                    color = if (on) c.primary else c.text,
                    modifier = Modifier.weight(1f)
                )
                if (on) Icon(AtIcons.Check, null, Modifier.size(20.dp), tint = c.primary)
            }
        }
    }
}

internal fun sortIcon(sort: LeadSort) = when (sort) {
    LeadSort.NEXT_CALL -> AtIcons.Clock
    LeadSort.NEWEST -> AtIcons.Plus
    LeadSort.OLDEST -> AtIcons.History
    LeadSort.NAME -> AtIcons.Languages
    LeadSort.NOT_CONTACTED_LONGEST -> AtIcons.Timer
    LeadSort.RECENTLY_CONTACTED -> AtIcons.PhoneCall
    LeadSort.SCORE -> AtIcons.ChartColumn
    else -> AtIcons.Sparkles
}

internal fun sortLabel(sort: LeadSort) = when (sort) {
    LeadSort.NEXT_CALL -> S.string.sort_next_call
    LeadSort.NEWEST -> S.string.sort_newest
    LeadSort.OLDEST -> S.string.sort_oldest
    LeadSort.NAME -> S.string.sort_name
    LeadSort.NOT_CONTACTED_LONGEST -> S.string.sort_not_contacted_longest
    LeadSort.RECENTLY_CONTACTED -> S.string.sort_recently_contacted
    LeadSort.SCORE -> S.string.sort_score
    LeadSort.AI_CHANCE -> S.string.sort_ai_chance
    LeadSort.AI_CALL_FIRST -> S.string.sort_ai_call_first
    LeadSort.AI_RISING -> S.string.sort_ai_rising
    LeadSort.AI_FALLING -> S.string.sort_ai_falling
    LeadSort.AI_LOWEST -> S.string.sort_ai_lowest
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

private fun quickLabel(key: String) = when (key) {
    "called_today" -> S.string.lfs_a_q_called_today
    "notes_today" -> S.string.lfs_a_q_notes_today
    "no_answer_3" -> S.string.lfs_a_q_no_answer_3
    else -> S.string.lfs_a_q_moved_week
}

/** The activity filter in words, for the strip above the list, e.g. "📵 No answer · 3+ times · 30 days". */
@Composable
private fun activityWords(a: ActivityFilter, state: LeadsState): String {
    val fromName = a.from?.let { state.lookups.stage(it) }?.displayName()
    val toName = a.to?.let { state.lookups.stage(it) }?.displayName()
    val parts = buildList {
        add(
            if (a.kind == "wa_open" && a.outcome != null) {
                stringResource(activityKindLabel(a.kind)) + " · " + stringResource(activityOutcomeLabel(a.outcome!!))
            } else if (a.outcome != null && a.outcome in ActivityFilter.outcomesFor(a.kind)) {
                stringResource(activityOutcomeLabel(a.outcome!!))
            } else {
                stringResource(activityKindLabel(a.kind))
            }
        )
        if (a.kind == "stage" && (a.from != null || a.to != null)) add("${fromName ?: "…"} → ${toName ?: "…"}")
        if (a.kind == "note") a.words?.trim()?.takeIf { it.length >= 2 }?.let { add("“$it”") }
        if (a.min > 1) add(stringResource(S.string.lfs_a_times, a.min))
        add(
            if (a.whenSel == ActivityFilter.CUSTOM) {
                rangeText("${a.fromDay}..${a.toDay}") ?: stringResource(activityWhenLabel("30d"))
            } else {
                stringResource(activityWhenLabel(a.whenSel))
            }
        )
        a.by?.let { id -> state.filterLists.people.firstOrNull { it.userId == id }?.name?.let { add(it) } }
    }.joinToString(" · ")
    return if (a.not) stringResource(S.string.lfs_a_not, parts) else parts
}
