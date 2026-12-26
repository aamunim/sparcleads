package com.sparcleads.atracker.feature.leads

import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.data.VoiceStore
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.CallLock
import com.sparcleads.atracker.core.model.DupLead
import com.sparcleads.atracker.core.model.Lead
import com.sparcleads.atracker.core.model.LeadCalls
import com.sparcleads.atracker.core.model.LeadDetail
import com.sparcleads.atracker.core.model.LeadPipeline
import com.sparcleads.atracker.core.model.LeadVisits
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.OnceKey
import com.sparcleads.atracker.core.model.RecentContact
import com.sparcleads.atracker.core.model.SameNumberLead
import com.sparcleads.atracker.core.model.Stage
import com.sparcleads.atracker.core.model.StageCheck
import com.sparcleads.atracker.core.ui.ActionCircle
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Avatar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.Card
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.ExpandHeader
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.Tone
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

data class LeadPageState(
    val detail: LeadDetail? = null,
    val starred: Boolean = false,
    val loading: Boolean = true,
    val notFound: Boolean = false,
    val error: String? = null,
    val pipeline: LeadPipeline = LeadPipeline(),
    /** The Papers card (§3.7); null until loaded. */
    val papers: com.sparcleads.atracker.core.model.LeadPapers? = null,
    /** The fee card (§3.9–3.10); null until loaded. */
    val fee: com.sparcleads.atracker.core.model.LeadFee? = null,
    /** The confirmation steps card (§3.6); null until loaded. */
    val workflow: com.sparcleads.atracker.core.model.WorkflowCard? = null,
    /** The lead's live waitlist entry (§3.1), if any. */
    val waitlist: com.sparcleads.atracker.core.model.WaitlistEntry? = null,
    /** Guardians and siblings (§3.1); null until loaded. */
    val guardians: com.sparcleads.atracker.core.model.LeadGuardians? = null,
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
    val visits: LeadVisits = LeadVisits(),
    /** The institution's lead fields (D229). */
    val fields: List<com.sparcleads.atracker.core.model.FieldDef> = emptyList(),
    /** Settings → Forms rules of the Admission, Guardian and Payment sheets (D257). */
    val recordForms: Map<String, com.sparcleads.atracker.core.model.FormRules> = emptyMap(),
    /** Own fields of students, guardians and payments, by record type (D258). */
    val recordFields: Map<String, List<com.sparcleads.atracker.core.model.FieldDef>> = emptyMap(),
    /** The student's own values (D258); null until loaded. */
    val student: com.sparcleads.atracker.core.model.StudentFields? = null,
    /** Own values of the payments, by payment id (D258). */
    val paymentValues: Map<String, kotlinx.serialization.json.JsonObject> = emptyMap()
) {
    fun recordDefs(entity: String) = recordFields[entity].orEmpty()

    fun rules(formKey: String) = recordForms[formKey] ?: com.sparcleads.atracker.core.model.FormRules()
}

/** The lead page (§2.8): the lead, its courses and the timeline; opening it marks it "recent". */
class LeadPageViewModel(private val repo: LeadRepository, private var id: String, starred: Boolean) : ViewModel() {
    /** For the cards that load their own data (lotteries, tests, portal applications). */
    internal val repository: LeadRepository get() = repo
    private val _state = MutableStateFlow(LeadPageState(starred = starred))
    val state: StateFlow<LeadPageState> = _state.asStateFlow()

    init {
        refresh()
        viewModelScope.launch { repo.touch(id) }
        viewModelScope.launch {
            val rules = com.sparcleads.atracker.core.model.RECORD_FORMS.associateWith { k ->
                repo.formRules(k).getOrDefault(com.sparcleads.atracker.core.model.FormRules())
            }
            val defs = listOf("student", "guardian", "payment").associateWith { e -> repo.fieldsList(e).getOrDefault(emptyList()) }
            _state.value = _state.value.copy(recordForms = rules, recordFields = defs)
        }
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
            repo.leadPapers(id).onSuccess { p -> _state.value = _state.value.copy(papers = p) }
            repo.leadFee(id).onSuccess { f -> _state.value = _state.value.copy(fee = f) }
            repo.workflowCard(id).onSuccess { w -> _state.value = _state.value.copy(workflow = w) }
            repo.leadWaitlist(id).onSuccess { w -> _state.value = _state.value.copy(waitlist = w) }
            repo.leadGuardians(id).onSuccess { g -> _state.value = _state.value.copy(guardians = g) }
            repo.fieldsList("lead").onSuccess { f -> _state.value = _state.value.copy(fields = f) }
            repo.studentFields(id).onSuccess { s -> _state.value = _state.value.copy(student = s) }
            repo.paymentFields(id).onSuccess { m -> _state.value = _state.value.copy(paymentValues = m) }
        }
    }

    /** Runs a pipeline or next-call action, then reloads the lead; errors show the server's words. */
    private val callKey = OnceKey()
    private val moneyKey = OnceKey()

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

    suspend fun stageCheck(stage: Stage): Result<StageCheck> = repo.stageCheck(id, stage.id)

    fun move(stage: Stage, note: String?, dueAt: String?, override: Boolean = false, onDone: () -> Unit) {
        val current = stage.id == _state.value.detail?.lead?.stageId
        act((if (current) S.string.pipe_updated else S.string.pipe_moved) to stage.name, onDone) {
            repo.moveStage(id, stage.id, note?.ifBlank { null }, dueAt, override)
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

    // --- admission (§3.3) ---

    suspend fun admissionForm() = repo.admissionForm(id)

    suspend fun admissionBatches(courseId: String, yearId: String?) = repo.admissionBatches(courseId, yearId).getOrDefault(emptyList())

    fun waitlistAdd(courseId: String, batchId: String?, note: String?, onDone: () -> Unit) =
        act(S.string.wl_added_toast to "", onDone) { repo.waitlistAdd(id, courseId, batchId, note?.ifBlank { null }) }

    fun saveStudentFields(custom: kotlinx.serialization.json.JsonObject, onDone: () -> Unit) =
        act(null, onDone) { repo.saveStudentFields(id, custom) }

    fun saveGuardian(guardianId: String?, row: kotlinx.serialization.json.JsonObject, onDone: () -> Unit) =
        act(null, onDone) { repo.saveGuardian(id, guardianId, row) }

    fun deleteGuardian(guardianId: String, onDone: () -> Unit) = act(null, onDone) { repo.deleteGuardian(guardianId) }

    fun waitlistClose(entryId: String, status: String, onDone: () -> Unit) =
        act(S.string.wl_closed_toast to "", onDone) { repo.waitlistClose(entryId, status, null) }

    suspend fun previewStudentRef(courseId: String, batchId: String?, sectionId: String?) =
        repo.previewStudentRef(courseId, batchId, sectionId).getOrNull()

    fun admit(choice: AdmitChoice, onDone: (com.sparcleads.atracker.core.model.AdmitResult) -> Unit) {
        if (_state.value.busy) return
        _state.value = _state.value.copy(busy = true, error = null, toast = null)
        viewModelScope.launch {
            repo.markAdmitted(
                id,
                choice.courseId,
                choice.batchId,
                choice.sectionId,
                choice.admittedAt,
                choice.studentRef,
                choice.note,
                choice.custom
            )
                .onSuccess { r ->
                    _state.value = _state.value.copy(busy = false, toast = S.string.admit_done_toast to "")
                    onDone(r)
                    refresh()
                }
                .onFailure { e -> _state.value = _state.value.copy(busy = false, error = e.message) }
        }
    }

    /** Years a lead can move to: not closed or archived (D273). */
    suspend fun openYears(): List<com.sparcleads.atracker.core.model.AcademicYear> = repo.leadYearOptions(id).getOrDefault(emptyList())

    fun setYear(yearId: String, onDone: () -> Unit) = act(S.string.yr_moved_toast to "", onDone) { repo.setLeadYear(id, yearId) }

    fun setPlacement(courseId: String, batchId: String, sectionId: String?, onDone: () -> Unit) =
        act(S.string.place_moved_toast to "", onDone) { repo.setAdmissionPlacement(id, courseId, batchId, sectionId) }

    fun cancelAdmission(reason: String, note: String?, onDone: () -> Unit) =
        act(S.string.cancel_done to "", onDone) { repo.cancelAdmission(id, reason, note) }

    // --- papers (§3.7) ---

    fun setPaper(
        paperId: String,
        row: kotlinx.serialization.json.JsonObject,
        onDone: (com.sparcleads.atracker.core.model.PaperResult) -> Unit
    ) {
        if (_state.value.busy) return
        _state.value = _state.value.copy(busy = true, error = null, toast = null)
        viewModelScope.launch {
            repo.setLeadPaper(id, paperId, row)
                .onSuccess { r ->
                    _state.value = _state.value.copy(busy = false)
                    onDone(r)
                    refresh()
                }
                .onFailure { e -> _state.value = _state.value.copy(busy = false, error = e.message) }
        }
    }

    fun paperReturned(paperId: String, returned: Boolean, onDone: () -> Unit) =
        act(null, onDone) { repo.setPaperReturned(id, paperId, returned) }

    fun paperReview(fileId: String, accept: Boolean, reason: String?, onDone: (com.sparcleads.atracker.core.model.PaperResult) -> Unit) =
        actWith(null, onDone) { repo.paperFileReview(fileId, accept, reason) }

    suspend fun paperFile(path: String): Result<ByteArray> = repo.paperFile(path)

    fun paperFolder(keptAt: String?, onDone: () -> Unit) = act(null, onDone) { repo.setPaperFolder(id, keptAt) }

    suspend fun paperPlaces(): List<String> = repo.paperPlaces().getOrDefault(emptyList())

    // --- fees (§3.9–3.10) ---

    /** Like [act], handing the result to [onDone]. */
    private fun <T> actWith(toast: Pair<Int, String>?, onDone: (T) -> Unit, block: suspend () -> Result<T>) {
        if (_state.value.busy) return
        _state.value = _state.value.copy(busy = true, error = null, toast = null)
        viewModelScope.launch {
            block()
                .onSuccess { r ->
                    _state.value = _state.value.copy(busy = false, toast = toast)
                    onDone(r)
                    refresh()
                }
                .onFailure { e -> _state.value = _state.value.copy(busy = false, error = e.message) }
        }
    }

    fun startNegotiation(courseId: String) = act(null) { repo.startNegotiation(id, courseId) }

    fun negotiationEvent(negId: String, kind: String, amount: Double?, note: String?, onDone: () -> Unit) =
        act(null, onDone) { repo.addNegotiationEvent(negId, kind, amount, note) }

    fun requestDiscount(
        negId: String,
        row: kotlinx.serialization.json.JsonObject,
        onDone: (com.sparcleads.atracker.core.model.DiscountAnswer) -> Unit
    ) = actWith(null, onDone) { repo.requestDiscount(negId, row) }

    fun requestConcession(
        negId: String,
        typeId: String,
        note: String?,
        onDone: (com.sparcleads.atracker.core.model.DiscountAnswer) -> Unit
    ) = actWith(null, onDone) { repo.requestConcession(negId, typeId, note) }

    fun cancelDiscount(discountId: String) = act(S.string.fee_discount_taken_back to "") { repo.cancelDiscount(discountId) }

    fun setFinalFee(final: Double, reason: String, onDone: () -> Unit) = actWith(null, { pending: Boolean ->
        _state.value = _state.value.copy(toast = (if (pending) S.string.appr_sent else S.string.fee_final_changed) to "")
        onDone()
    }) { repo.setFinalFee(id, final, reason) }

    fun applyCourseFeeList(onDone: () -> Unit) = act(S.string.fee_final_changed to "", onDone) { repo.applyCourseFeeList(id, null) }

    /** The money is written once, also when the answer was lost and the person presses again (D395). */
    private suspend fun <T> once(row: JsonObject, send: suspend (JsonObject) -> Result<T>): Result<T> =
        send(JsonObject(row + ("request_id" to JsonPrimitive(moneyKey.of(row))))).onSuccess { moneyKey.done() }

    fun takePayment(row: kotlinx.serialization.json.JsonObject, onDone: (com.sparcleads.atracker.core.model.PaymentDone) -> Unit) =
        actWith(null, onDone) { once(row) { repo.recordPayment(id, it) } }

    fun refund(row: kotlinx.serialization.json.JsonObject, onDone: (com.sparcleads.atracker.core.model.PaymentDone) -> Unit) =
        actWith(null, onDone) { once(row) { repo.recordRefund(id, it) } }

    fun voidPayment(paymentId: String, reason: String, onDone: () -> Unit) =
        act(S.string.fee_voided to "", onDone) { repo.voidPayment(paymentId, reason) }

    fun collegeReceipt(paymentId: String, no: String?, onDone: () -> Unit) = act(null, onDone) { repo.setCollegeReceipt(paymentId, no) }

    suspend fun receipt(paymentId: String) = repo.paymentReceipt(paymentId)

    // --- confirmation steps (§3.6) ---

    fun workflowDo(step: String, note: String?, ids: Map<String, String>, onDone: () -> Unit) =
        act(S.string.wf_done_toast to "", onDone) { repo.workflowDo(id, step, note?.ifBlank { null }, ids) }

    fun workflowUndo(step: String, reason: String, onDone: () -> Unit) =
        act(S.string.wf_undone_toast to "", onDone) { repo.workflowUndo(id, step, reason) }

    fun setExternalId(key: String, value: String?, onDone: () -> Unit) =
        act(null, onDone) { repo.setExternalId(id, key, value?.trim()?.ifEmpty { null }) }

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
            val request = callKey.of(call.sameCall(id))
            repo.logCall(id, call.outcome, call.note.ifBlank { null }, call.durationSec, call.direction, call.channel, call.media, request)
                .mapCatching { callId ->
                    VoiceStore.existing()?.callSaved(repo, id, callId)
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
                    callKey.done()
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

@OptIn(ExperimentalFoundationApi::class)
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
    /** Opened from the long-press sheet's Not Now (D279): the Not Now sheet opens once. */
    startNotNow: Boolean = false,
    handovers: @Composable (leadId: String) -> Unit = {},
    referrer: @Composable (leadId: String) -> Unit = {},
    contact: @Composable (lead: Lead, leading: @Composable () -> Unit) -> Unit = { _, leading -> leading() },
    onOpenLead: (String) -> Unit = {},
    verifyBase: String? = null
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
    val c = At.colors
    val context = LocalContext.current
    // "Log call" and "WhatsApp log" open the result sheet that lives in CallsCard
    var sheetRequest by remember { mutableStateOf<String?>(null) }
    var menuOpen by remember { mutableStateOf(false) }
    var banking by remember { mutableStateOf(false) }
    var infoOpen by rememberSaveable { mutableStateOf(false) }
    var changesOpen by rememberSaveable { mutableStateOf(false) }
    // the page's tabs and the header's stage and score taps (D283)
    var tab by rememberSaveable { mutableStateOf(LeadTab.ALL) }
    var scoreWhy by remember { mutableStateOf(false) }
    val pipeView = remember { BringIntoViewRequester() }
    var stageAsk by remember { mutableIntStateOf(0) }
    LaunchedEffect(stageAsk) {
        if (stageAsk > 0) {
            delay(80)
            pipeView.bringIntoView()
        }
    }
    fun show(vararg on: LeadTab) = tab == LeadTab.ALL || tab in on
    val d = state.detail
    val lead = d?.lead
    Column(Modifier.fillMaxSize().background(c.background)) {
        AtTopBar(
            lead?.name.orEmpty(),
            onBack = onBack,
            backLabel = stringResource(S.string.auth_back),
            statusBarPadding = true
        ) {
            if (lead != null) {
                IconAction(
                    AtIcons.Star,
                    stringResource(if (state.starred) S.string.lead_unstar else S.string.lead_star),
                    vm::toggleStar,
                    tint = if (state.starred) c.warn.strong else c.text
                )
                if (d.canEdit && lead.deletedAt == null) IconAction(AtIcons.Pencil, stringResource(S.string.lead_edit), onEdit)
                val bankable = canBank && lead.deletedAt == null && lookups.stage(lead.stageId)?.kind != "won" && lead.phone != null
                val giveable = onGiveTo != null && lead.deletedAt == null
                if (giveable || bankable || d.canDelete) {
                    Box {
                        IconAction(AtIcons.EllipsisVertical, stringResource(S.string.lp_more_a11y), { menuOpen = true })
                        DropdownMenu(expanded = menuOpen, onDismissRequest = {
                            menuOpen = false
                        }, containerColor = c.surface, shape = AtShape.tile) {
                            if (giveable) {
                                DropdownMenuItem(
                                    text = { Text(stringResource(S.string.ho_give_to)) },
                                    leadingIcon = { Icon(AtIcons.Handshake, null, Modifier.size(20.dp)) },
                                    onClick = {
                                        menuOpen = false
                                        onGiveTo?.invoke(lead.name)
                                    }
                                )
                            }
                            if (bankable) {
                                DropdownMenuItem(
                                    text = { Text(stringResource(S.string.bank_back)) },
                                    leadingIcon = { Icon(AtIcons.Landmark, null, Modifier.size(20.dp)) },
                                    onClick = {
                                        menuOpen = false
                                        banking = true
                                    }
                                )
                            }
                            if (d.canDelete) {
                                DropdownMenuItem(
                                    text = {
                                        Text(
                                            stringResource(if (lead.deletedAt != null) S.string.lead_restore else S.string.lead_delete),
                                            color = if (lead.deletedAt != null) c.text else c.danger.fg
                                        )
                                    },
                                    leadingIcon = {
                                        Icon(
                                            if (lead.deletedAt != null) AtIcons.RotateCcw else AtIcons.Trash2,
                                            null,
                                            Modifier.size(20.dp),
                                            tint = if (lead.deletedAt != null) c.text else c.danger.fg
                                        )
                                    },
                                    onClick = {
                                        menuOpen = false
                                        vm.deleteOrRestore()
                                    }
                                )
                            }
                        }
                    }
                }
            }
        }
        if (banking) {
            BackToBankDialog(state.busy, onSend = { reason, days ->
                vm.backToBank(reason, days) {
                    banking = false
                    onBack()
                }
            }, onDismiss = { banking = false })
        }
        Box(Modifier.weight(1f).fillMaxWidth()) {
            when {
                state.loading && d == null -> CircularProgressIndicator(
                    Modifier.align(Alignment.TopCenter).padding(24.dp),
                    color = c.primary
                )
                state.notFound || lead == null -> EmptyState(stringResource(S.string.lead_not_found), icon = AtIcons.Search)
                else -> Column(
                    Modifier
                        .fillMaxSize()
                        .verticalScroll(rememberScrollState())
                        .widthIn(max = 640.dp)
                        .align(Alignment.TopCenter)
                        .padding(start = AtSpace.screen, end = AtSpace.screen, bottom = 24.dp),
                    verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
                ) {
                    val stage = lookups.stage(lead.stageId)
                    val steps = lookups.openStagesFor(lead.pipelineCourseId)
                    val stepAt = steps.indexOfFirst { it.id == stage?.id }
                    val hero = HeroInfo(
                        name = lead.name,
                        number = lead.phone ?: lead.whatsappNumber,
                        meta = listOfNotNull(
                            d.courses.mapNotNull { id -> lookups.courses.firstOrNull { it.id == id }?.displayName() }.firstOrNull(),
                            lookups.source(lead.sourceId)?.displayName()
                        ).joinToString(" · ").ifEmpty { null },
                        rating = lead.rating,
                        score = lead.score,
                        stageName = stage?.displayName(),
                        stageColor = stageColor(stage?.color),
                        step = if (stage?.kind == "open" && stepAt >= 0) stepAt + 1 else null,
                        steps = steps.size,
                        chips = listOfNotNull(lead.rating?.takeIf { it != "hot" }?.let { stringResource(ratingText(it)) }) +
                            customChips(state.fields, lead.ownValues(state.fields, lead.custom, zone))
                    )
                    LeadHero(
                        hero,
                        onCopy = {
                            hero.number?.let {
                                copyText(context, it)
                                Toast.makeText(context, context.getString(S.string.lp_copied), Toast.LENGTH_SHORT).show()
                            }
                        },
                        onStage = {
                            if (tab != LeadTab.ALL) tab = LeadTab.ADMISSION
                            stageAsk++
                        },
                        onScore = if (lead.score != null) {
                            { scoreWhy = true }
                        } else {
                            null
                        }
                    )
                    if (scoreWhy) ScoreWhySheet(lead) { scoreWhy = false }
                    // WhatsApp, SMS and Share; the call button is in the bar at the bottom (D283)
                    contact(lead) {}
                    if (lead.deletedAt != null) Banner(stringResource(S.string.lead_deleted_banner), c.danger, icon = AtIcons.Trash2)
                    state.error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
                    state.toast?.let { (res, arg) -> Banner(stringResource(res, arg), c.ok, icon = AtIcons.CircleCheck) }
                    if (state.sameNumber.isNotEmpty()) {
                        Banner(
                            stringResource(S.string.dups_warning, state.sameNumber.joinToString(", ") { it.name }),
                            c.warn,
                            icon = AtIcons.Copy,
                            action = if (onMerge != null) stringResource(S.string.dups_merge, state.sameNumber.size + 1) else null,
                            onAction = onMerge?.let { merge ->
                                {
                                    merge(
                                        listOf(DupLead(lead.id, lead.name, lead.phone, createdAt = lead.createdAt)) +
                                            state.sameNumber.map { DupLead(it.id, it.name, it.phone) }
                                    )
                                }
                            }
                        )
                    }
                    NextCallCard(vm, state, lookups, zone)
                    LeadTabBar(tab, state.calls.calls.size, onPick = { tab = it })
                    if (show(LeadTab.CALLS)) handovers(lead.id)
                    if (show(LeadTab.ADMISSION)) {
                        Box(Modifier.bringIntoViewRequester(pipeView)) { PipelineCard(vm, state, lookups, zone, startNotNow) }
                    }
                    // always here, so a call's result sheet opens on any tab; the card shows on All and Calls
                    CallsCard(vm, state, lookups, zone, sheetRequest, onRequestHandled = {
                        sheetRequest = null
                    }, visible = show(LeadTab.CALLS))
                    if (show(LeadTab.CALLS) && lead.deletedAt == null) WaSummaryCard(vm.repository, lead.id, zone)
                    if (show(LeadTab.INFO)) {
                        GuardiansCard(vm, state, onOpenLead)
                        StudentFieldsCard(vm, state, zone)
                        if (lead.deletedAt == null) referrer(lead.id)
                    }
                    if (show(LeadTab.ADMISSION)) {
                        if (lead.deletedAt == null) SelectionCard(vm.repository, lead.id, lead.courseIds, zone) { vm.refresh() }
                        LeadApprovalsCard(vm.repository, lead.id, state.detail, zone) { vm.refresh() }
                    }
                    if (show(LeadTab.INFO)) {
                        if (lead.deletedAt == null) ChanceCard(vm.repository, lead.id, closed = lead.closedAt != null)
                        if (lead.deletedAt == null) ConsentCard(vm.repository, lead.phone, lead.email, d.canEdit, zone)
                        ScoreRow(lead)
                    }
                    if (show(LeadTab.ADMISSION)) {
                        VisitCard(vm, state, lookups, zone)
                        PapersCard(vm, state, lookups, zone)
                        LeadFilesCard(vm.repository, vm.viewModelScope, lead.id, zone) { vm.refresh() }
                        FeeCard(vm, state, zone, verifyBase)
                        if (lead.deletedAt == null) {
                            LeadDocumentsCard(
                                vm.repository,
                                lead.id,
                                state.pipeline.admission?.let { it.admittedAt != null && it.cancelledAt == null } == true,
                                state.detail,
                                zone,
                                verifyBase
                            )
                            PaymentLinksCard(vm.repository, lead.id, state.detail, zone, verifyBase?.removeSuffix("/v/")?.plus("/pay/")) {
                                vm.refresh()
                            }
                        }
                        WorkflowCard(vm, state, zone)
                    }
                    if (show(LeadTab.INFO) && state.fields.isNotEmpty()) {
                        CustomFieldsCard(
                            state.fields,
                            lead.ownValues(state.fields, lead.custom, zone),
                            d.canEdit && lead.deletedAt == null,
                            onFill = onEdit
                        )
                    }
                    if (show(LeadTab.INFO)) {
                        Card(Modifier.fillMaxWidth()) {
                            Column(Modifier.padding(AtSpace.inCard), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                val summary = listOfNotNull(
                                    d.courses.mapNotNull { id -> lookups.courses.firstOrNull { it.id == id }?.displayName() }.firstOrNull(),
                                    lead.area,
                                    lookups.source(lead.sourceId)?.displayName(),
                                    lead.guardianRelation?.let { r -> lead.guardianName?.let { "$r: $it" } ?: r }
                                ).joinToString(" · ")
                                ExpandHeader(stringResource(S.string.lp_info), summary.ifEmpty { null }, infoOpen, { infoOpen = !infoOpen })
                                if (infoOpen) {
                                    Field(S.string.lead_stage, lookups.stage(lead.stageId)?.displayName())
                                    Field(
                                        S.string.lead_courses,
                                        d.courses.mapNotNull { id ->
                                            lookups.courses.firstOrNull { it.id == id }?.displayName()
                                        }.joinToString(", ")
                                    )
                                    Field(S.string.lead_rating, lead.rating?.let { stringResource(ratingText(it)) })
                                    Field(S.string.lead_source, lookups.source(lead.sourceId)?.displayName())
                                    Field(
                                        S.string.lead_owner,
                                        stringResource(S.string.lead_unassigned).takeIf { lead.assignedTo == null }
                                    )
                                    Field(S.string.lead_phone, lead.phone, lead.phoneIntro)
                                    Field(
                                        S.string.lead_alt_phone,
                                        (listOfNotNull(lead.altPhone) + lead.extraPhones).joinToString(", "),
                                        lead.altPhoneIntro
                                    )
                                    Field(S.string.lead_whatsapp_number, lead.whatsappNumber)
                                    Field(S.string.lead_whatsapp_username, lead.whatsappUsername?.let { "@$it" })
                                    Field(S.string.lead_email, lead.email)
                                    Field(S.string.lead_area, lead.area)
                                    Field(S.string.lead_workplace, lead.workplace)
                                    Field(
                                        S.string.lead_guardian_name,
                                        listOfNotNull(lead.guardianName, lead.guardianRelation).joinToString(" · ")
                                    )
                                    Field(S.string.lead_guardian_phone, lead.guardianPhone, lead.guardianPhoneIntro)
                                    Field(S.string.lead_notes, lead.notes)
                                }
                            }
                        }
                    }
                    if (show(LeadTab.INFO) && d.activity.isNotEmpty()) {
                        Card(Modifier.fillMaxWidth()) {
                            Column(Modifier.padding(AtSpace.inCard), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                ExpandHeader(
                                    stringResource(S.string.lp_activity),
                                    stringResource(S.string.lp_changes_n, d.activity.size),
                                    changesOpen,
                                    { changesOpen = !changesOpen }
                                )
                                if (changesOpen) {
                                    d.activity.forEachIndexed { i, a ->
                                        if (i > 0) HorizontalDivider(color = c.divider)
                                        Column(Modifier.padding(vertical = 2.dp)) {
                                            Text(stringResource(activityLabel(a.action)), style = At.type.name, color = c.text)
                                            Text(
                                                stringResource(S.string.act_by, a.by ?: "—", LeadTime.dayTime(a.at, zone) ?: a.at),
                                                style = At.type.bodySmall,
                                                color = c.textMuted
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        if (lead != null && lead.deletedAt == null) {
            LeadCallBar(
                canCall = lead.phone != null,
                enabled = !state.busy,
                onCall = vm::startCall,
                onWhatsAppLog = { sheetRequest = "whatsapp" },
                onLogCall = { sheetRequest = "phone" }
            )
        }
    }
}

@Composable
private fun Field(label: Int, value: String?, intro: String? = null) {
    if (value.isNullOrBlank()) return
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(stringResource(label), style = At.type.caption, color = At.colors.textMuted)
        Text(value, style = At.type.body, color = At.colors.text)
        // who the person on this number is (D224)
        if (!intro.isNullOrBlank()) IntroLine(intro)
    }
}

internal fun ratingText(rating: String) = when (rating) {
    "hot" -> S.string.rating_hot
    "warm" -> S.string.rating_warm
    "cold" -> S.string.rating_cold
    else -> S.string.rating_none
}
