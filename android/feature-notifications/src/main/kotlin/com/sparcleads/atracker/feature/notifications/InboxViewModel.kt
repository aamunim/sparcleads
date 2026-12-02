package com.sparcleads.atracker.feature.notifications

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.sparcleads.atracker.core.data.NotificationRepository
import com.sparcleads.atracker.core.model.Notice
import com.sparcleads.atracker.core.model.UnreadCounts
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

data class InboxState(
    val notices: List<Notice> = emptyList(),
    val counts: UnreadCounts = UnreadCounts(),
    val loading: Boolean = true,
    val error: Boolean = false,
    val endReached: Boolean = false,
    val testResult: String? = null
)

/** The inbox (§1.15 §3.4): pages of 50, current institution only, optimistic mark-read. */
class InboxViewModel(private val repo: NotificationRepository) : ViewModel() {
    private val _state = MutableStateFlow(InboxState())
    val state: StateFlow<InboxState> = _state.asStateFlow()

    init {
        refresh()
    }

    fun refresh() {
        viewModelScope.launch {
            _state.value = _state.value.copy(loading = true, error = false)
            val page = repo.page()
            val counts = repo.unreadCounts().getOrNull()
            _state.value = page.fold(
                { InboxState(notices = it, counts = counts ?: UnreadCounts(), loading = false, endReached = it.size < PAGE) },
                { _state.value.copy(loading = false, error = true) }
            )
        }
    }

    fun loadMore() {
        val s = _state.value
        if (s.loading || s.endReached || s.notices.isEmpty()) return
        viewModelScope.launch {
            _state.value = s.copy(loading = true)
            repo.page(before = s.notices.last().createdAt)
                .onSuccess { more ->
                    _state.value = _state.value.copy(notices = s.notices + more, loading = false, endReached = more.size < PAGE)
                }
                .onFailure { _state.value = _state.value.copy(loading = false, error = true) }
        }
    }

    /** Marks one notice read at once on screen, then on the server. */
    fun open(notice: Notice) {
        if (notice.readAt != null) return
        val s = _state.value
        _state.value = s.copy(
            notices = s.notices.map { if (it.id == notice.id) it.copy(readAt = "now") else it },
            counts = s.counts.copy(current = (s.counts.current - 1).coerceAtLeast(0))
        )
        viewModelScope.launch { repo.markRead(listOf(notice.id)) }
    }

    fun markAllRead() {
        val s = _state.value
        _state.value = s.copy(
            notices = s.notices.map { if (it.readAt == null) it.copy(readAt = "now") else it },
            counts = s.counts.copy(current = 0)
        )
        viewModelScope.launch { repo.markRead(null) }
    }

    fun sendTest(onPhones: (Int) -> Unit) {
        viewModelScope.launch {
            repo.sendTestPush().onSuccess { r ->
                onPhones(r["phones"]?.toString()?.toIntOrNull() ?: 0)
                refresh()
            }
        }
    }

    companion object {
        private const val PAGE = 50

        fun factory(repo: NotificationRepository) = viewModelFactory { initializer { InboxViewModel(repo) } }
    }
}
