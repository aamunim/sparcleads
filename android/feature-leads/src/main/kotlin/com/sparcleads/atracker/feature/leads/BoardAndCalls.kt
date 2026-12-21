package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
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
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Avatar
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.Pill
import java.time.ZoneId
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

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
            AtTopBar(
                stringResource(S.string.calls_title),
                onBack = onBack,
                subtitle = stringResource(S.string.calls_counts, state.calls.today, state.calls.late)
            )
            if (canSeeOthers) {
                Row(Modifier.padding(horizontal = AtSpace.screen), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    FilterChip(!state.all, onClick = { vm.setAll(false) }, label = { Text(stringResource(S.string.calls_mine)) })
                    FilterChip(state.all, onClick = { vm.setAll(true) }, label = { Text(stringResource(S.string.calls_all)) })
                }
            }
            val col = At.colors
            when {
                state.loading && state.calls.rows.isEmpty() -> Box(
                    Modifier.fillMaxWidth().padding(24.dp),
                    contentAlignment = Alignment.Center
                ) {
                    CircularProgressIndicator()
                }
                state.error -> EmptyState(
                    stringResource(S.string.leads_load_error),
                    icon = AtIcons.WifiOff,
                    action = stringResource(S.string.common_retry),
                    onAction = vm::refresh
                )
                state.calls.rows.isEmpty() -> EmptyState(stringResource(S.string.calls_empty), icon = AtIcons.Phone)
                else -> LazyColumn(
                    contentPadding = PaddingValues(AtSpace.screen),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    items(state.calls.rows, key = { it.id }) { c ->
                        val tone = when (c.rating) {
                            "hot" -> col.danger
                            "warm" -> col.warn
                            else -> col.info
                        }
                        Row(
                            Modifier.fillMaxWidth().clip(AtShape.tile).background(col.surface).border(1.dp, col.outline, AtShape.tile)
                                .clickable { onOpen(c.leadId) }.padding(horizontal = 14.dp, vertical = 12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp)
                        ) {
                            Avatar(c.name, tone = tone, ring = c.rating == "hot" || c.rating == "warm")
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text(c.name, style = At.type.name, color = col.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                Text(
                                    listOfNotNull(lookups.stage(c.stageId)?.displayName(), c.note).joinToString(" · "),
                                    style = At.type.bodySmall,
                                    color = col.textMuted,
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
                            Pill(chip, if (c.late || c.purpose == "missed_call") col.danger else col.neutral)
                        }
                    }
                }
            }
        }
    }
}
