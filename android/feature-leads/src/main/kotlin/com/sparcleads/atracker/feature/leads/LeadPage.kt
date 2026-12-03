package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.CallLock
import com.sparcleads.atracker.core.model.DupLead
import com.sparcleads.atracker.core.model.Lead
import com.sparcleads.atracker.core.model.LeadCalls
import com.sparcleads.atracker.core.model.LeadDetail
import com.sparcleads.atracker.core.model.LeadPipeline
import com.sparcleads.atracker.core.model.LeadVisits
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.RecentContact
import com.sparcleads.atracker.core.model.SameNumberLead
import com.sparcleads.atracker.core.model.Stage
import java.time.ZoneId
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

data class LeadPageState(
    val detail: LeadDetail? = null,
    val starred: Boolean = false,
    val loading: Boolean = true,
    val notFound: Boolean = false,
    val error: String? = null,
    val pipeline: LeadPipeline = LeadPipeline(),
    /** A pipeline or next-call action is running. */
    val busy: Boolean = false,
    /** A short result line ("Moved to Interested."), as a string resource and its argument. */
    val toast: Pair<Int, String>? = null,
    val calls: LeadCalls = LeadCalls(),
    /** The timeline line of the last delete, for Undo (10 s). */
    val undoId: Long? = null,
    /** After a talk with a Not Now lead: offer to reopen (§2.38.3 item 4). */
    val reopenOffer: Boolean = false,
    /** Someone else holds the call lock (§2.40). */
    val lockedBy: CallLock? = null,
    /** Someone else was just in touch (§2.39). */
    val recent: RecentContact? = null,
    /** The checks passed: the screen opens the dial pad once and clears this. */
    val dialNow: Boolean = false,
    /** Other leads with the same number (§2.11.1 lead-page warning). */
    val sameNumber: List<SameNumberLead> = emptyList(),
    /** Campus visits of this lead (§2.43). */
    val visits: LeadVisits = LeadVisits()
)

/** The lead page (§2.8): the lead, its courses and the timeline; opening it marks it "recent". */
class LeadPageViewModel(private val repo: LeadRepository, private var id: String, starred: Boolean) : ViewModel() {
    private val _state = MutableStateFlow(LeadPageState(starred = starred))
    val state: StateFlow<LeadPageState> = _state.asStateFlow()

    init {
        refresh()
        viewModelScope.launch { repo.touch(id) }
    }

    fun refresh() {
        viewModelScope.launch {
            _state.value = _state.value.copy(loading = true, error = null)
            repo.get(id)
                .onSuccess { d ->
                    // a merged lead opens the lead it went into
                    if (d.redirect != null) {
                        id = d.redirect!!
                        refresh()
                    } else {
                        _state.value = _state.value.copy(detail = d, loading = false)
                    }
                }
                .onFailure { _state.value = _state.value.copy(loading = false, notFound = true) }
            repo.pipeline(id).onSuccess { p -> _state.value = _state.value.copy(pipeline = p) }
            repo.calls(id).onSuccess { c -> _state.value = _state.value.copy(calls = c) }
            repo.sameNumber(id).onSuccess { list -> _state.value = _state.value.copy(sameNumber = list) }
            repo.visits(id).onSuccess { v -> _state.value = _state.value.copy(visits = v) }
        }
    }

    /** Runs a pipeline or next-call action, then reloads the lead; errors show the server's words. */
    private fun act(toast: Pair<Int, String>?, onDone: () -> Unit = {}, block: suspend () -> Result<*>) {
        if (_state.value.busy) return
        _state.value = _state.value.copy(busy = true, error = null, toast = null)
        viewModelScope.launch {
            block()
                .onSuccess {
                    _state.value = _state.value.copy(busy = false, toast = toast)
                    onDone()
                    refresh()
                }
                .onFailure { e -> _state.value = _state.value.copy(busy = false, error = e.message) }
        }
    }

    fun move(stage: Stage, note: String?, dueAt: String?, onDone: () -> Unit) {
        val current = stage.id == _state.value.detail?.lead?.stageId
        act((if (current) S.string.pipe_updated else S.string.pipe_moved) to stage.name, onDone) {
            repo.moveStage(id, stage.id, note?.ifBlank { null }, dueAt)
        }
    }

    fun markLost(choice: LostChoice, onDone: () -> Unit) = act(S.string.lost_done to "", onDone) {
        repo.markLost(
            id,
            choice.reasonId,
            choice.note.ifBlank { null },
            choice.reviveAt,
            choice.subReasonId,
            choice.competitorId,
            choice.competitorText
        )
    }

    suspend fun competitors(): List<com.sparcleads.atracker.core.model.Competitor> =
        repo.competitors().getOrDefault(emptyList()).filter { it.isActive }

    fun reopen(stageId: String?, note: String?, onDone: () -> Unit) =
        act(S.string.reopen_done to "", onDone) { repo.reopen(id, stageId, note?.ifBlank { null }) }

    fun setCourse(courseId: String) = act(S.string.pipe_course_changed to "") { repo.setPipelineCourse(id, courseId) }

    fun scheduleNextCall(dueAt: String, note: String?, onDone: () -> Unit) =
        act(null, onDone) { repo.scheduleFollowUp(id, dueAt, note?.ifBlank { null }) }

    fun removeNextCall() = act(null) { repo.cancelFollowUp(id) }

    /** Plan or move the campus visit; [label] is the time as shown, for the result line. */
    fun planVisit(at: String, label: String, note: String?, onDone: () -> Unit) =
        act(S.string.visit_planned_toast to label, onDone) { repo.planVisit(id, at, note?.ifBlank { null }) }

    fun cancelVisit() = act(S.string.visit_cancelled_toast to "") { repo.cancelVisit(id) }

    /** ↩️ Back to the Lead Bank (§2.14.5); [onDone] runs when the lead was sent (it is hidden then). */
    fun backToBank(reason: String, restDays: Int, onDone: () -> Unit) {
        if (_state.value.busy) return
        _state.value = _state.value.copy(busy = true, error = null, toast = null)
        viewModelScope.launch {
            repo.bankReturn(listOf(id), reason, restDays)
                .onSuccess { r ->
                    _state.value = _state.value.copy(busy = false)
                    if (r.sent > 0) onDone() else refresh()
                }
                .onFailure { e -> _state.value = _state.value.copy(busy = false, error = e.message) }
        }
    }

    /** Visited or didn't come (§2.43.3): the result line says if the stage moved or a next call was set. */
    fun finishVisit(result: String, note: String?, onDone: () -> Unit) {
        if (_state.value.busy) return
        _state.value = _state.value.copy(busy = true, error = null, toast = null)
        viewModelScope.launch {
            repo.finishVisit(id, result, note?.ifBlank { null })
                .onSuccess { r ->
                    val toast = when {
                        result == "visited" && r.movedTo != null -> S.string.visit_done_moved_toast to r.movedTo!!
                        result == "visited" -> S.string.visit_done_toast to ""
                        r.followUpAt != null -> S.string.visit_missed_next_toast to ""
                        else -> S.string.visit_missed_toast to ""
                    }
                    _state.value = _state.value.copy(busy = false, toast = toast)
                    onDone()
                    refresh()
                }
                .onFailure { e -> _state.value = _state.value.copy(busy = false, error = e.message) }
        }
    }

    /**
     * Saves the Call result sheet (§2.38.3): the call, then the next call (a time, "no more", or
     * unchanged), then the rating; a talk with a Not Now lead offers to reopen it.
     */
    fun saveCall(call: CallDraft, onDone: () -> Unit) {
        val d = _state.value.detail ?: return
        val lead = d.lead ?: return
        act(S.string.call_saved to "", onDone) {
            repo.logCall(id, call.outcome, call.note.ifBlank { null }, call.durationSec, call.direction, call.channel, call.media)
                .mapCatching {
                    when {
                        call.noMoreCalls -> repo.cancelFollowUp(id).getOrThrow()
                        call.nextAt != null -> repo.scheduleFollowUp(id, call.nextAt, call.note.ifBlank { null }).getOrThrow()
                    }
                    if (call.rating != lead.rating) {
                        val fresh = repo.get(id).getOrThrow().lead ?: lead
                        repo.update(id, mapOf("rating" to call.rating), fresh.version, null).getOrThrow()
                    }
                    val talked = call.outcome == "connected" || (call.channel == "whatsapp" && call.direction == "incoming")
                    if (talked && call.wasLost) _state.value = _state.value.copy(reopenOffer = true)
                }
        }
    }

    /**
     * Before dialling (§2.38.2): the call lock (2.5 s at most), then the double-call warning (2 s at
     * most). With no answer in time the call goes ahead, as the spec says.
     */
    fun startCall(force: Boolean = false) {
        _state.value = _state.value.copy(lockedBy = null, recent = null)
        viewModelScope.launch {
            val lock = withTimeoutOrNull(2_500) { repo.startCallLock(id, force).getOrNull() }
            if (lock != null && !lock.ok) {
                _state.value = _state.value.copy(lockedBy = lock)
                return@launch
            }
            val recent = withTimeoutOrNull(2_000) { repo.recentContact(id).getOrNull() }
            if (recent != null) {
                _state.value = _state.value.copy(recent = recent)
            } else {
                _state.value = _state.value.copy(dialNow = true)
            }
        }
    }

    /** "Call anyway" after the double-call warning; written to the timeline when the setting says so. */
    fun callAnyway() {
        val r = _state.value.recent ?: return
        _state.value = _state.value.copy(recent = null, dialNow = true)
        if (r.logAnyway) viewModelScope.launch { repo.logDoubleCall(id, r.userName.orEmpty(), r.minutesAgo, r.kind) }
    }

    /** Cancel at either warning: the lock taken for this call is released. */
    fun cancelCall() {
        _state.value = _state.value.copy(lockedBy = null, recent = null)
        viewModelScope.launch { repo.endCallLock(id) }
    }

    fun dialed() {
        _state.value = _state.value.copy(dialNow = false)
    }

    /** The result sheet opened: others may call this lead again. */
    fun releaseLock() {
        viewModelScope.launch { repo.endCallLock(id) }
    }

    fun dismissReopenOffer() {
        _state.value = _state.value.copy(reopenOffer = false)
    }

    fun deleteCall(callId: String, noteOnly: Boolean) {
        viewModelScope.launch {
            repo.deleteCall(callId, noteOnly)
                .onSuccess { activity ->
                    _state.value = _state.value.copy(undoId = activity, toast = S.string.calls_deleted to "")
                    refresh()
                    kotlinx.coroutines.delay(10_000)
                    if (_state.value.undoId == activity) _state.value = _state.value.copy(undoId = null)
                }
                .onFailure { e -> _state.value = _state.value.copy(error = e.message) }
        }
    }

    fun undo() {
        val a = _state.value.undoId ?: return
        _state.value = _state.value.copy(undoId = null)
        act(null) { repo.restore(a) }
    }

    fun toggleStar() {
        val on = !_state.value.starred
        _state.value = _state.value.copy(starred = on)
        viewModelScope.launch { repo.star(id, on).onFailure { _state.value = _state.value.copy(starred = !on) } }
    }

    fun deleteOrRestore() {
        val deleted = _state.value.detail?.lead?.deletedAt != null
        viewModelScope.launch {
            repo.delete(listOf(id), restore = deleted)
                .onSuccess { refresh() }
                .onFailure { e -> _state.value = _state.value.copy(error = e.message) }
        }
    }

    companion object {
        fun factory(repo: LeadRepository, id: String, starred: Boolean) =
            viewModelFactory { initializer { LeadPageViewModel(repo, id, starred) } }
    }
}

@Composable
fun LeadPageScreen(
    vm: LeadPageViewModel,
    lookups: Lookups,
    zone: ZoneId,
    onEdit: () -> Unit,
    onBack: () -> Unit,
    onMerge: ((List<DupLead>) -> Unit)? = null,
    onGiveTo: ((name: String) -> Unit)? = null,
    canBank: Boolean = false,
    autoDial: Boolean = false,
    handovers: @Composable (leadId: String) -> Unit = {},
    contact: @Composable (lead: Lead) -> Unit = {}
) {
    val state by vm.state.collectAsStateWithLifecycle()
    BackHandler(onBack = onBack)
    // "📞 Call" on the hand-over screen opens the lead and starts the call checks once
    var dialAsked by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(autoDial) {
        if (autoDial && !dialAsked) {
            dialAsked = true
            vm.startCall()
        }
    }
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                TextButton(onClick = onBack) { Text("←") }
                Text(state.detail?.lead?.name.orEmpty(), style = MaterialTheme.typography.titleLarge, modifier = Modifier.weight(1f))
                if (state.detail?.lead != null) {
                    TextButton(onClick = vm::toggleStar) {
                        Text(stringResource(if (state.starred) S.string.lead_unstar else S.string.lead_star))
                    }
                }
            }
            val d = state.detail
            val lead = d?.lead
            when {
                state.loading && d == null -> CircularProgressIndicator(Modifier.padding(24.dp))
                state.notFound || lead == null -> Text(stringResource(S.string.lead_not_found), Modifier.padding(24.dp))
                else -> Column(
                    Modifier.verticalScroll(rememberScrollState()).widthIn(max = 640.dp).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    if (lead.deletedAt != null) Text(stringResource(S.string.lead_deleted_banner), color = MaterialTheme.colorScheme.error)
                    state.error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        if (d.canEdit && lead.deletedAt == null) TextButton(onClick = onEdit) { Text(stringResource(S.string.lead_edit)) }
                        if (onGiveTo != null && lead.deletedAt == null) {
                            TextButton(onClick = { onGiveTo(lead.name) }) { Text(stringResource(S.string.ho_give_to)) }
                        }
                        if (canBank && lead.deletedAt == null && lookups.stage(lead.stageId)?.kind != "won" && lead.phone != null) {
                            var banking by remember { mutableStateOf(false) }
                            if (banking) {
                                BackToBankDialog(state.busy, onSend = { reason, days ->
                                    vm.backToBank(reason, days) {
                                        banking = false
                                        onBack()
                                    }
                                }, onDismiss = { banking = false })
                            }
                            TextButton(onClick = { banking = true }) { Text(stringResource(S.string.bank_back)) }
                        }
                        if (d.canDelete) {
                            TextButton(onClick = vm::deleteOrRestore) {
                                Text(stringResource(if (lead.deletedAt != null) S.string.lead_restore else S.string.lead_delete))
                            }
                        }
                    }
                    contact(lead)
                    state.toast?.let { (res, arg) -> Text(stringResource(res, arg), color = MaterialTheme.colorScheme.primary) }
                    if (state.sameNumber.isNotEmpty()) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(
                                stringResource(S.string.dups_warning, state.sameNumber.joinToString(", ") { it.name }),
                                color = MaterialTheme.colorScheme.error,
                                modifier = Modifier.weight(1f)
                            )
                            if (onMerge != null) {
                                TextButton(onClick = {
                                    onMerge(
                                        listOf(DupLead(lead.id, lead.name, lead.phone, createdAt = lead.createdAt)) +
                                            state.sameNumber.map { DupLead(it.id, it.name, it.phone) }
                                    )
                                }) { Text(stringResource(S.string.dups_merge, state.sameNumber.size + 1)) }
                            }
                        }
                    }
                    handovers(lead.id)
                    PipelineCard(vm, state, lookups, zone)
                    VisitCard(vm, state, lookups, zone)
                    NextCallCard(vm, state, lookups, zone)
                    CallsCard(vm, state, lookups, zone)
                    HorizontalDivider()
                    Field(S.string.lead_stage, lookups.stage(lead.stageId)?.displayName())
                    Field(
                        S.string.lead_courses,
                        d.courses.mapNotNull { c ->
                            lookups.courses.firstOrNull { it.id == c }?.displayName()
                        }.joinToString(", ")
                    )
                    Field(S.string.lead_rating, lead.rating?.let { ratingIcon(it) + " " + stringResource(ratingText(it)) })
                    ScoreRow(lead)
                    Field(S.string.lead_source, lookups.source(lead.sourceId)?.displayName())
                    Field(S.string.lead_owner, if (lead.assignedTo == null) stringResource(S.string.lead_unassigned) else null)
                    HorizontalDivider()
                    Text(stringResource(S.string.lead_contact), style = MaterialTheme.typography.titleSmall)
                    Field(S.string.lead_phone, lead.phone)
                    Field(S.string.lead_alt_phone, (listOfNotNull(lead.altPhone) + lead.extraPhones).joinToString(", "))
                    Field(S.string.lead_whatsapp_number, lead.whatsappNumber)
                    Field(S.string.lead_whatsapp_username, lead.whatsappUsername?.let { "@$it" })
                    Field(S.string.lead_email, lead.email)
                    Field(S.string.lead_area, lead.area)
                    Field(S.string.lead_workplace, lead.workplace)
                    Field(S.string.lead_guardian_name, listOfNotNull(lead.guardianName, lead.guardianRelation).joinToString(" · "))
                    Field(S.string.lead_guardian_phone, lead.guardianPhone)
                    Field(S.string.lead_notes, lead.notes)
                    HorizontalDivider()
                    Text(stringResource(S.string.lead_timeline), style = MaterialTheme.typography.titleSmall)
                    d.activity.forEach { a ->
                        Column(Modifier.padding(vertical = 4.dp)) {
                            Text(stringResource(activityLabel(a.action)))
                            Text(
                                stringResource(S.string.act_by, a.by ?: "—", LeadTime.dayTime(a.at, zone) ?: a.at),
                                style = MaterialTheme.typography.bodySmall
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun Field(label: Int, value: String?) {
    if (value.isNullOrBlank()) return
    Column {
        Text(stringResource(label), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.outline)
        Text(value)
    }
}

internal fun ratingText(rating: String) = when (rating) {
    "hot" -> S.string.rating_hot
    "warm" -> S.string.rating_warm
    "cold" -> S.string.rating_cold
    else -> S.string.rating_none
}
