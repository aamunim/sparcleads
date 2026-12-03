package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.sparcleads.atracker.core.data.LeadQuery
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.DueCalls
import com.sparcleads.atracker.core.model.LeadRow
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.Stage
import com.sparcleads.atracker.core.ui.BackButton
import com.sparcleads.atracker.core.ui.Card
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.TextButton
import java.time.ZoneId
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

// ---------------------------------------------------------------------------
// Pipeline board (§2.7)
// ---------------------------------------------------------------------------

data class BoardColumn(val stage: Stage, val rows: List<LeadRow> = emptyList(), val total: Int? = null, val error: Boolean = false)

/** One column per open stage, each read through `leads_list` with the list's search and chips (D71). */
class BoardViewModel(private val repo: LeadRepository, private val me: String?) : ViewModel() {
    private val _columns = MutableStateFlow<List<BoardColumn>>(emptyList())
    val columns: StateFlow<List<BoardColumn>> = _columns.asStateFlow()

    fun load(lookups: Lookups, query: LeadQuery) {
        val stages = lookups.stages.filter { it.isOpen && it.isActive }.sortedBy { it.sortOrder }
        _columns.value = stages.map { BoardColumn(it) }
        stages.forEach { stage ->
            viewModelScope.launch {
                repo.page(query.copy(stageIds = listOf(stage.id), includeClosed = false), me, offset = 0)
                    .onSuccess { page -> update(stage.id) { it.copy(rows = page.rows, total = page.total) } }
                    .onFailure { update(stage.id) { it.copy(error = true) } }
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
fun BoardView(vm: BoardViewModel, lookups: Lookups, query: LeadQuery, zone: ZoneId, onOpen: (String) -> Unit) {
    val columns by vm.columns.collectAsStateWithLifecycle()
    LaunchedEffect(lookups, query) { vm.load(lookups, query) }
    LazyRow(Modifier.fillMaxSize(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        items(columns, key = { it.stage.id }) { col ->
            Card(Modifier.width(300.dp).fillMaxHeight().padding(vertical = 8.dp)) {
                Column(Modifier.padding(8.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            col.stage.displayName() + if (col.stage.askDate) " 📅" else "",
                            color = stageColor(col.stage.color) ?: MaterialTheme.colorScheme.primary,
                            fontWeight = FontWeight.SemiBold,
                            modifier = Modifier.weight(1f)
                        )
                        Text(col.total?.toString() ?: "…", style = MaterialTheme.typography.labelMedium)
                    }
                    when {
                        col.error -> Text(stringResource(S.string.board_load_error), color = MaterialTheme.colorScheme.error)
                        col.total == 0 -> Text(stringResource(S.string.board_empty), style = MaterialTheme.typography.bodySmall)
                        col.total == null -> CircularProgressIndicator(Modifier.padding(8.dp))
                    }
                    LazyColumn {
                        items(col.rows, key = { it.id }) { row ->
                            Column(Modifier.fillMaxWidth().clickable { onOpen(row.id) }.padding(vertical = 6.dp)) {
                                Text(
                                    row.name + (
                                        row.rating?.let {
                                            " · " + stringResource(ratingText(it))
                                        } ?: ""
                                        ),
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                                Text(
                                    listOfNotNull(
                                        row.contact,
                                        LeadTime.dayTime(row.nextFollowUpAt, zone)?.let {
                                            "📞 $it"
                                        }
                                    ).joinToString(" · "),
                                    style = MaterialTheme.typography.bodySmall,
                                    maxLines = 1
                                )
                            }
                            HorizontalDivider()
                        }
                    }
                }
            }
        }
    }
}

// ---------------------------------------------------------------------------
// Home → Next calls (§2.42.5)
// ---------------------------------------------------------------------------

data class CallsState(val calls: DueCalls = DueCalls(), val all: Boolean = false, val loading: Boolean = true, val error: Boolean = false)

class DueCallsViewModel(private val repo: LeadRepository) : ViewModel() {
    private val _state = MutableStateFlow(CallsState())
    val state: StateFlow<CallsState> = _state.asStateFlow()

    fun refresh() {
        viewModelScope.launch {
            _state.value = _state.value.copy(loading = true, error = false)
            repo.dueCalls(_state.value.all)
                .onSuccess { c -> _state.value = _state.value.copy(calls = c, loading = false) }
                .onFailure { _state.value = _state.value.copy(loading = false, error = true) }
        }
    }

    fun setAll(all: Boolean) {
        _state.value = _state.value.copy(all = all)
        refresh()
    }

    companion object {
        fun factory(repo: LeadRepository) = viewModelFactory { initializer { DueCallsViewModel(repo) } }
    }
}

@Composable
fun DueCallsScreen(
    vm: DueCallsViewModel,
    lookups: Lookups,
    zone: ZoneId,
    canSeeOthers: Boolean,
    onOpen: (String) -> Unit,
    onBack: () -> Unit
) {
    val state by vm.state.collectAsStateWithLifecycle()
    BackHandler(onBack = onBack)
    // reload each time the screen shows again (e.g. back from a lead)
    LaunchedEffect(Unit) { vm.refresh() }
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                BackButton(onBack)
                Column(Modifier.weight(1f)) {
                    Text(stringResource(S.string.calls_title), style = MaterialTheme.typography.titleLarge)
                    Text(
                        stringResource(S.string.calls_counts, state.calls.today, state.calls.late),
                        style = MaterialTheme.typography.bodySmall
                    )
                }
            }
            if (canSeeOthers) {
                Row(Modifier.padding(horizontal = 12.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    FilterChip(!state.all, onClick = { vm.setAll(false) }, label = { Text(stringResource(S.string.calls_mine)) })
                    FilterChip(state.all, onClick = { vm.setAll(true) }, label = { Text(stringResource(S.string.calls_all)) })
                }
            }
            HorizontalDivider()
            when {
                state.loading && state.calls.rows.isEmpty() -> CircularProgressIndicator(Modifier.padding(24.dp))
                state.error -> Column(Modifier.padding(16.dp)) {
                    Text(stringResource(S.string.leads_load_error))
                    TextButton(onClick = vm::refresh) { Text(stringResource(S.string.common_retry)) }
                }
                state.calls.rows.isEmpty() -> Text(stringResource(S.string.calls_empty), Modifier.padding(24.dp))
                else -> LazyColumn {
                    items(state.calls.rows, key = { it.id }) { c ->
                        Row(
                            Modifier.fillMaxWidth().clickable {
                                onOpen(c.leadId)
                            }.padding(16.dp, 10.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Column(Modifier.weight(1f)) {
                                Text(
                                    c.name + (c.rating?.let { " · " + stringResource(ratingText(it)) } ?: ""),
                                    fontWeight = FontWeight.SemiBold,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                                Text(
                                    listOfNotNull(lookups.stage(c.stageId)?.displayName(), c.note).joinToString(" · "),
                                    style = MaterialTheme.typography.bodySmall,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                            val chip = when {
                                c.purpose == "missed_call" -> stringResource(S.string.calls_missed)
                                c.purpose == "revive" -> stringResource(S.string.calls_revive)
                                c.late -> stringResource(S.string.calls_late)
                                else -> LeadTime.dayTime(c.dueAt, zone)?.substringAfter(", ").orEmpty()
                            }
                            Text(
                                chip,
                                color = if (c.late ||
                                    c.purpose == "missed_call"
                                ) {
                                    MaterialTheme.colorScheme.error
                                } else {
                                    MaterialTheme.colorScheme.primary
                                },
                                style = MaterialTheme.typography.labelMedium
                            )
                        }
                        HorizontalDivider()
                    }
                }
            }
        }
    }
}
