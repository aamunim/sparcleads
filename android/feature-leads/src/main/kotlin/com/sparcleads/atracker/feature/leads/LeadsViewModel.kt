package com.sparcleads.atracker.feature.leads

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.sparcleads.atracker.core.data.LeadQuery
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.model.BoardConfig
import com.sparcleads.atracker.core.model.CardFacts
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.model.FilterField
import com.sparcleads.atracker.core.model.FilterLists
import com.sparcleads.atracker.core.model.LeadCardDesign
import com.sparcleads.atracker.core.model.LeadCardsConfig
import com.sparcleads.atracker.core.model.LeadFilters
import com.sparcleads.atracker.core.model.LeadFiltersConfig
import com.sparcleads.atracker.core.model.LeadGroup
import com.sparcleads.atracker.core.model.LeadRow
import com.sparcleads.atracker.core.model.LeadSort
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.SavedFilter
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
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
    val staleDays: Int = 7,
    /** Settings → Board: columns for Admitted and Not Now too (D393). */
    val boardClosed: Boolean = true,
    /** Settings → Lead cards: where the 📄 papers badge starts (auto / all / stage id). */
    val papersFrom: String = LeadCardsConfig.AUTO,
    /** The filter sheet (D236): its order and on/off from Settings → Lead filters, its pick lists, saved filters. */
    val filterOrder: List<FilterField> = LeadFiltersConfig.DEFAULT,
    val filterLists: FilterLists = FilterLists(),
    val savedFilters: List<SavedFilter> = emptyList(),
    val canShareFilters: Boolean = false,
    val viewRoles: List<com.sparcleads.atracker.core.model.ViewRole> = emptyList(),
    /** Settings → Lead cards → Card design (D307), and what it needs beyond the rows, by lead id. */
    val cardDesign: LeadCardDesign = LeadCardDesign(),
    val cardFacts: Map<String, CardFacts> = emptyMap(),
    val cardFields: List<FieldDef> = emptyList(),
    val me: String? = null,
    val filterError: String? = null,
    /** Next-call counts for the filter chips (D274). */
    val nextCallCounts: com.sparcleads.atracker.core.model.NextCallCounts? = null,
    /** Leads on the list someone else is calling now, by lead id (D274). */
    val callLocks: Map<String, com.sparcleads.atracker.core.model.ActiveCallLock> = emptyMap(),
    /** The peek sheet of one lead (D277). */
    val peek: LeadPeek? = null,
    /** 📌 Keep in place (D278): the sort, chips and filters are kept on this phone. */
    val pinned: Boolean = false,
    /** The four counters at the top of the list (D282); null while loading. */
    val counters: LeadCounters? = null
) {
    val endReached: Boolean get() = rows.size >= total
    val filtered: Boolean get() = query.search.isNotBlank() || query.mine || query.starred || query.includeClosed || query.aiHot ||
        !query.filters.isEmpty
}

/** The counters at the top of the Leads list (D282): late calls, today's calls, never called, hot. */
data class LeadCounters(val late: Int?, val today: Int?, val never: Int?, val hot: Int?) {
    companion object {
        /** The filter each counter applies. */
        val LATE = LeadFilters(nextCall = "overdue")
        val TODAY = LeadFilters(nextCall = "today")
        val NEVER = LeadFilters(lastContacted = "never")
        val HOT = LeadFilters(ratings = listOf("hot"))
    }
}

/** The peek sheet of a lead card (D277); [touches] is null while loading. */
data class LeadPeek(
    val leadId: String,
    val touches: List<com.sparcleads.atracker.core.model.LastTouch>? = null,
    val error: Boolean = false,
    val saving: Boolean = false,
    /** Counts saved notes, so the sheet can clear its field. */
    val noteSaved: Int = 0,
    /** Set when a note could not be saved; empty means "not allowed for this lead". */
    val noteError: String? = null
)

/** The Leads tab (§2.4): search after 300 ms, sorts, My list, starred, pages of 30. */
class LeadsViewModel(
    private val repo: LeadRepository,
    private val me: String?,
    kept: LeadQuery? = null,
    /** Saves the pinned list settings on the phone; null clears them. */
    private val keep: (LeadQuery?) -> Unit = {}
) : ViewModel() {
    private val _state = MutableStateFlow(LeadsState(me = me, query = kept ?: LeadQuery(), pinned = kept != null))
    val state: StateFlow<LeadsState> = _state.asStateFlow()
    private var load: Job? = null
    private var counterJob: Job? = null

    init {
        loadCounters()
        loadViews()
        viewModelScope.launch { repo.lookups().onSuccess { l -> _state.value = _state.value.copy(lookups = l) } }
        viewModelScope.launch { repo.aiChanceCanView().onSuccess { v -> _state.value = _state.value.copy(aiChance = v) } }
        refresh()
    }

    fun search(text: String) = change(_state.value.query.copy(search = text), debounce = true)
    fun sort(sort: LeadSort) = change(_state.value.query.copy(sort = sort))
    fun group(group: LeadGroup?) = change(_state.value.query.copy(group = group))
    fun toggleMine() = change(_state.value.query.copy(mine = !_state.value.query.mine))
    fun toggleStarred() = change(_state.value.query.copy(starred = !_state.value.query.starred))
    fun toggleClosed() = change(_state.value.query.copy(includeClosed = !_state.value.query.includeClosed))
    fun toggleAiHot() = change(_state.value.query.copy(aiHot = !_state.value.query.aiHot))

    fun setFilters(filters: LeadFilters) = change(_state.value.query.copy(filters = filters))

    /** Loads the pick lists and saved filters when the sheet opens; kept for the next time. */
    fun openFilters() {
        viewModelScope.launch {
            if (_state.value.filterLists == FilterLists()) {
                repo.filterLists().onSuccess { l -> _state.value = _state.value.copy(filterLists = l) }
            }
        }
        loadViews()
        viewModelScope.launch { repo.nextCallCounts().onSuccess { n -> _state.value = _state.value.copy(nextCallCounts = n) } }
        viewModelScope.launch {
            repo.leadFilterSettings().onSuccess { i ->
                _state.value = _state.value.copy(filterOrder = LeadFiltersConfig.from(i.value).fields)
            }
        }
    }

    private fun loadViews() {
        viewModelScope.launch {
            repo.listViews().onSuccess { r ->
                _state.value = _state.value.copy(savedFilters = r.views, canShareFilters = r.canShare, viewRoles = r.roles)
            }
        }
    }

    /** A view's filters and sort; tapping the view that is showing goes back to the plain list. */
    fun applyView(view: SavedFilter) {
        val q = _state.value.query
        if (view.matches(q.filters, q.sort.key, q.group?.key)) {
            change(q.copy(filters = LeadFilters(), sort = LeadSort.NEXT_CALL, group = null))
            return
        }
        val sort = LeadSort.entries.firstOrNull { it.key == view.sort && (!it.ai || _state.value.aiChance) }
        change(q.copy(filters = LeadFilters.from(view.filters), sort = sort ?: q.sort, group = LeadGroup.of(view.groupBy) ?: q.group))
    }

    fun saveFilter(edit: ViewEdit) {
        _state.value = _state.value.copy(filterError = null)
        viewModelScope.launch {
            repo.savedFilterSave(edit.id, edit.name.trim(), edit.filters.toJson(), edit.shared, edit.roles, edit.sort, edit.group)
                .onSuccess { loadViews() }
                .onFailure { _state.value = _state.value.copy(filterError = it.message) }
        }
    }

    fun deleteSavedFilter(f: SavedFilter) {
        _state.value = _state.value.copy(filterError = null)
        viewModelScope.launch {
            repo.savedFilterDelete(f.id)
                .onSuccess { _state.value = _state.value.copy(savedFilters = _state.value.savedFilters.filter { it.id != f.id }) }
                .onFailure { _state.value = _state.value.copy(filterError = it.message) }
        }
    }

    /** Back first clears the search (§2.4.5); returns false when there was nothing to clear. */
    fun clearSearch(): Boolean {
        if (_state.value.query.search.isEmpty()) return false
        change(_state.value.query.copy(search = ""))
        return true
    }

    /** 📌 Keep in place: on keeps the current sort, chips and filters for the next time; off forgets them. */
    fun togglePin() {
        val on = !_state.value.pinned
        _state.value = _state.value.copy(pinned = on)
        keep(if (on) _state.value.query.copy(search = "") else null)
    }

    /** The quick 🔥 Hot chip: the Hot rating in the filters. */
    fun toggleHot() {
        val f = _state.value.query.filters
        setFilters(f.copy(ratings = LeadFilters.toggle(f.ratings, "hot")))
    }

    /** The quick "Today's calls" chip. */
    fun toggleTodayCalls() {
        val f = _state.value.query.filters
        setFilters(f.copy(nextCall = if (f.nextCall == "today") null else "today"))
    }

    /** The four counters (D282), counted on the list as it is without search or filters, side by side. */
    fun loadCounters() {
        counterJob?.cancel()
        counterJob = viewModelScope.launch {
            val base = _state.value.query.copy(search = "", aiHot = false)
            suspend fun n(f: LeadFilters) = repo.page(base.copy(filters = f), me, offset = 0, limit = 1).getOrNull()?.total
            val late = async { n(LeadCounters.LATE) }
            val today = async { n(LeadCounters.TODAY) }
            val never = async { n(LeadCounters.NEVER) }
            val hot = async { n(LeadCounters.HOT) }
            _state.value = _state.value.copy(counters = LeadCounters(late.await(), today.await(), never.await(), hot.await()))
        }
    }

    /** A counter tapped: show only its leads, or tapped again, all of them (D282). */
    fun toggleCounter(f: LeadFilters) {
        val cur = _state.value.query.filters
        setFilters(if (cur == f) LeadFilters() else f)
    }

    /** How many leads the filter sheet's picks would show, for its button; null when it cannot tell. */
    suspend fun countFor(filters: LeadFilters): Int? =
        repo.page(_state.value.query.copy(filters = filters), me, offset = 0, limit = 1).getOrNull()?.total

    private fun change(query: LeadQuery, debounce: Boolean = false) {
        val old = _state.value.query
        _state.value = _state.value.copy(query = query)
        // the counters follow My list, Starred and Closed too, not the search or the filters
        if (old.mine != query.mine || old.starred != query.starred || old.includeClosed != query.includeClosed) loadCounters()
        if (_state.value.pinned) keep(query.copy(search = ""))
        load?.cancel()
        load = viewModelScope.launch {
            if (debounce) delay(300)
            fetch(replace = true)
        }
    }

    fun refresh() {
        loadCounters()
        loadSettings()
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
                loadCardFacts(page.rows)
                loadLocks()
            }
            .onFailure { _state.value = _state.value.copy(loading = false, error = true) }
    }

    /** With every refresh, so a changed card design shows the next time the list loads (D307). */
    private fun loadSettings() {
        viewModelScope.launch {
            repo.settings().onSuccess { all ->
                all["lead_cards"]?.let { (v, _) ->
                    val cards = LeadCardsConfig.from(v)
                    _state.value = _state.value.copy(staleDays = cards.staleDays, papersFrom = cards.papersFrom)
                }
                all["board"]?.let { (v, _) -> _state.value = _state.value.copy(boardClosed = BoardConfig.from(v).closedColumns) }
                all["lead_filters"]?.let { (v, _) -> _state.value = _state.value.copy(filterOrder = LeadFiltersConfig.from(v).fields) }
                all["lead_card_design"]?.let { (v, _) ->
                    val design = LeadCardDesign.from(v)
                    if (design.usesFields) {
                        repo.fieldsList().onSuccess { l -> _state.value = _state.value.copy(cardFields = l) }
                    }
                    val changed = design != _state.value.cardDesign
                    _state.value = _state.value.copy(cardDesign = design)
                    if (changed) loadCardFacts(_state.value.rows)
                }
            }
        }
    }

    private suspend fun loadCardFacts(rows: List<LeadRow>) {
        if (rows.isEmpty() || !_state.value.cardDesign.needsFacts) return
        // 300 at most per call
        rows.map { it.id }.chunked(300).forEach { ids ->
            repo.leadCardFacts(ids).onSuccess { l ->
                _state.value = _state.value.copy(cardFacts = _state.value.cardFacts + l.associateBy { it.leadId })
            }
        }
    }

    private suspend fun loadLocks() {
        val ids = _state.value.rows.filter { it.closedAt == null }.map { it.id }
        if (ids.isEmpty()) return
        repo.activeCallLocks(ids).onSuccess { l -> _state.value = _state.value.copy(callLocks = l.associateBy { it.leadId }) }
    }

    /** Optimistic ⭐; undone when the server says no (§2.18). */

    /** Opens the peek sheet: the newest calls and notes of the lead. */
    fun openPeek(id: String) {
        _state.value = _state.value.copy(peek = LeadPeek(id))
        viewModelScope.launch {
            val r = repo.touches(id)
            val p = _state.value.peek?.takeIf { it.leadId == id } ?: return@launch
            _state.value = _state.value.copy(
                peek = r.fold({ p.copy(touches = it, error = false) }, { p.copy(error = true) })
            )
        }
    }

    fun closePeek() {
        _state.value = _state.value.copy(peek = null)
    }

    /** Adds a note from the peek sheet, then shows it on the card and in the sheet. */
    fun peekNote(text: String) {
        val p = _state.value.peek ?: return
        if (text.isBlank() || p.saving) return
        _state.value = _state.value.copy(peek = p.copy(saving = true, noteError = null))
        viewModelScope.launch {
            repo.bulkNote(listOf(p.leadId), text.trim()).fold({ res ->
                if (res.done < 1) {
                    _state.value = _state.value.copy(peek = _state.value.peek?.copy(saving = false, noteError = ""))
                    return@launch
                }
                val touches = repo.touches(p.leadId).getOrNull()
                val s = _state.value
                val open = s.peek
                _state.value = s.copy(
                    peek = open?.copy(saving = false, noteSaved = open.noteSaved + 1, touches = touches ?: open.touches),
                    rows = s.rows.map { if (it.id == p.leadId && touches != null) it.copy(lastTouch = touches.firstOrNull()) else it }
                )
            }, { e ->
                _state.value = _state.value.copy(peek = _state.value.peek?.copy(saving = false, noteError = e.message.orEmpty()))
            })
        }
    }

    fun star(row: LeadRow) {
        val on = !row.starred
        setStar(row.id, on)
        viewModelScope.launch { repo.star(row.id, on).onFailure { setStar(row.id, !on) } }
    }

    private fun setStar(id: String, on: Boolean) {
        _state.value = _state.value.copy(rows = _state.value.rows.map { if (it.id == id) it.copy(starred = on) else it })
    }

    companion object {
        fun factory(repo: LeadRepository, me: String?, kept: LeadQuery? = null, keep: (LeadQuery?) -> Unit = {}) =
            viewModelFactory { initializer { LeadsViewModel(repo, me, kept, keep) } }
    }
}
