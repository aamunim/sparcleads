package com.sparcleads.atracker.feature.leads

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.sparcleads.atracker.core.data.LeadQuery
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.model.LeadCardsConfig
import com.sparcleads.atracker.core.model.LeadRow
import com.sparcleads.atracker.core.model.LeadSort
import com.sparcleads.atracker.core.model.Lookups
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

data class LeadsState(
    val query: LeadQuery = LeadQuery(),
    val rows: List<LeadRow> = emptyList(),
    val total: Int = 0,
    val lookups: Lookups = Lookups(),
    val loading: Boolean = true,
    val error: Boolean = false,
    /** This person may see the AI chance (module on and in "who sees"). */
    val aiChance: Boolean = false,
    /** Settings → Lead cards (D235): days without contact before "⏳ No contact for N days"; 0 = off. */
    val staleDays: Int = 7
) {
    val endReached: Boolean get() = rows.size >= total
    val filtered: Boolean get() = query.search.isNotBlank() || query.mine || query.starred || query.includeClosed || query.aiHot
}

/** The Leads tab (§2.4): search after 300 ms, sorts, My list, starred, pages of 30. */
class LeadsViewModel(private val repo: LeadRepository, private val me: String?) : ViewModel() {
    private val _state = MutableStateFlow(LeadsState())
    val state: StateFlow<LeadsState> = _state.asStateFlow()
    private var load: Job? = null

    init {
        viewModelScope.launch { repo.lookups().onSuccess { l -> _state.value = _state.value.copy(lookups = l) } }
        viewModelScope.launch { repo.aiChanceCanView().onSuccess { v -> _state.value = _state.value.copy(aiChance = v) } }
        viewModelScope.launch {
            repo.settings().onSuccess { all ->
                all["lead_cards"]?.let { (v, _) -> _state.value = _state.value.copy(staleDays = LeadCardsConfig.from(v).staleDays) }
            }
        }
        refresh()
    }

    fun search(text: String) = change(_state.value.query.copy(search = text), debounce = true)
    fun sort(sort: LeadSort) = change(_state.value.query.copy(sort = sort))
    fun toggleMine() = change(_state.value.query.copy(mine = !_state.value.query.mine))
    fun toggleStarred() = change(_state.value.query.copy(starred = !_state.value.query.starred))
    fun toggleClosed() = change(_state.value.query.copy(includeClosed = !_state.value.query.includeClosed))
    fun toggleAiHot() = change(_state.value.query.copy(aiHot = !_state.value.query.aiHot))

    /** Back first clears the search (§2.4.5); returns false when there was nothing to clear. */
    fun clearSearch(): Boolean {
        if (_state.value.query.search.isEmpty()) return false
        change(_state.value.query.copy(search = ""))
        return true
    }

    private fun change(query: LeadQuery, debounce: Boolean = false) {
        _state.value = _state.value.copy(query = query)
        load?.cancel()
        load = viewModelScope.launch {
            if (debounce) delay(300)
            fetch(replace = true)
        }
    }

    fun refresh() {
        load?.cancel()
        load = viewModelScope.launch { fetch(replace = true) }
    }

    fun loadMore() {
        val s = _state.value
        if (s.loading || s.endReached) return
        load = viewModelScope.launch { fetch(replace = false) }
    }

    private suspend fun fetch(replace: Boolean) {
        val s = _state.value
        _state.value = s.copy(loading = true, error = false)
        repo.page(s.query, me, offset = if (replace) 0 else s.rows.size)
            .onSuccess { page ->
                _state.value = _state.value.copy(
                    rows = if (replace) page.rows else _state.value.rows + page.rows,
                    total = page.total,
                    loading = false
                )
            }
            .onFailure { _state.value = _state.value.copy(loading = false, error = true) }
    }

    /** Optimistic ⭐; undone when the server says no (§2.18). */
    fun star(row: LeadRow) {
        val on = !row.starred
        setStar(row.id, on)
        viewModelScope.launch { repo.star(row.id, on).onFailure { setStar(row.id, !on) } }
    }

    private fun setStar(id: String, on: Boolean) {
        _state.value = _state.value.copy(rows = _state.value.rows.map { if (it.id == id) it.copy(starred = on) else it })
    }

    companion object {
        fun factory(repo: LeadRepository, me: String?) = viewModelFactory { initializer { LeadsViewModel(repo, me) } }
    }
}
