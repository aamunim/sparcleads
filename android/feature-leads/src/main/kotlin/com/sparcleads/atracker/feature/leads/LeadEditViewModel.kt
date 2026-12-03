package com.sparcleads.atracker.feature.leads

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.sparcleads.atracker.core.data.DraftStore
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.model.DuplicateLead
import com.sparcleads.atracker.core.model.Lead
import com.sparcleads.atracker.core.model.LeadDraft
import com.sparcleads.atracker.core.model.LeadDrafts
import com.sparcleads.atracker.core.model.LeadForm
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.shared.BdMobile
import java.util.UUID
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

/** Where a new lead's draft goes: this user's drafts in this institution (§2.55). */
class DraftHook(val store: DraftStore, val userId: String, val institutionId: String)

data class LeadEditState(
    val form: LeadForm = LeadForm(),
    val lookups: Lookups = Lookups(),
    val loading: Boolean = false,
    val saving: Boolean = false,
    val showProblems: Boolean = false,
    val duplicates: List<DuplicateLead> = emptyList(),
    val saveAnyway: Boolean = false,
    val addedCount: Int = 0,
    val error: String? = null,
    /** Someone else saved first (§2.10 additions): their name, or "" when unknown. */
    val conflictBy: String? = null,
    val original: Lead? = null,
    val originalCourses: List<String> = emptyList(),
    /** Other unsaved leads on this phone, for the "You have an unsaved lead" banner (§2.55). */
    val otherDrafts: List<LeadDraft> = emptyList()
) {
    val problems: List<LeadForm.Problem> get() = form.problems(coursesExist = lookups.courses.any { it.isActive })
    val sourceLocked: Boolean get() = original?.sourceId != null
}

/**
 * Add or edit a lead (§2.10). The duplicate check runs 500 ms after the number stops changing;
 * a retried save never makes two leads (request id); an edit sends the version it loaded.
 */
class LeadEditViewModel(
    private val repo: LeadRepository,
    private val leadId: String?,
    presetPhone: String?,
    private val drafts: DraftHook? = null,
    continueDraft: String? = null
) : ViewModel() {
    private val _state = MutableStateFlow(LeadEditState(form = LeadForm(phone = presetPhone.orEmpty()), loading = leadId != null))
    val state: StateFlow<LeadEditState> = _state.asStateFlow()
    private var dupJob: Job? = null
    private var draftJob: Job? = null
    private var requestId = UUID.randomUUID().toString()

    // a new lead is autosaved as a draft (§2.55); an edit is not
    private val draftsOn = leadId == null && drafts != null
    private var draftId = continueDraft ?: UUID.randomUUID().toString()
    private var discarded = false

    init {
        if (draftsOn && drafts != null) {
            val all = drafts.store.list(drafts.userId, drafts.institutionId)
            val mine = continueDraft?.let { id -> all.firstOrNull { it.id == id } }
            if (mine != null) {
                _state.value = _state.value.copy(form = mine.form)
                if (mine.form.phone.isNotBlank()) checkDuplicates()
            } else if (presetPhone.isNullOrBlank()) {
                _state.value = _state.value.copy(otherDrafts = all)
            }
        }
        viewModelScope.launch {
            repo.lookups().onSuccess { l ->
                val f = _state.value.form
                // a new lead takes the only course when there is exactly one (§2.10.2 item 5)
                val only = l.courses.filter { it.isActive }.singleOrNull()?.id
                _state.value = _state.value.copy(
                    lookups = l,
                    form = if (leadId == null && f.courseIds.isEmpty() && only != null) f.copy(courseIds = setOf(only)) else f
                )
            }
        }
        if (leadId != null) load(leadId)
        if (!presetPhone.isNullOrBlank()) checkDuplicates()
    }

    private fun load(id: String) {
        viewModelScope.launch {
            repo.get(id)
                .onSuccess { d ->
                    val lead = d.lead ?: return@onSuccess
                    _state.value = _state.value.copy(
                        form = LeadForm.from(lead, d.courses),
                        original = lead,
                        originalCourses = d.courses,
                        loading = false,
                        conflictBy = null
                    )
                }
                .onFailure { e -> _state.value = _state.value.copy(loading = false, error = e.message) }
        }
    }

    fun edit(change: (LeadForm) -> LeadForm) {
        val before = _state.value.form
        val after = change(before)
        _state.value = _state.value.copy(form = after, error = null)
        if (draftsOn && after != before) {
            draftJob?.cancel()
            draftJob = viewModelScope.launch {
                delay(1000)
                flushDraft()
            }
        }
        if (after.phone != before.phone || after.whatsappNumber != before.whatsappNumber ||
            after.whatsappUsername != before.whatsappUsername
        ) {
            checkDuplicates()
        }
    }

    private fun checkDuplicates() {
        dupJob?.cancel()
        dupJob = viewModelScope.launch {
            delay(500)
            val f = _state.value.form
            val phone = BdMobile.normalize(f.phone)
            val wa = if (f.whatsappOnPhone) null else f.whatsappNumber.ifBlank { null }
            val user = if (f.whatsappOnPhone) null else LeadForm.cleanUsername(f.whatsappUsername).ifBlank { null }
            if (phone == null && wa == null && user == null) {
                _state.value = _state.value.copy(duplicates = emptyList(), saveAnyway = false)
                return@launch
            }
            repo.findByContact(phone, wa, user, leadId).onSuccess { list ->
                _state.value = _state.value.copy(duplicates = list, saveAnyway = false)
            }
        }
    }

    /**
     * Writes the draft now (leaving the screen, the app going to the background). Answers whether
     * a draft is kept, for the "Saved as draft" message.
     */
    fun flushDraft(): Boolean {
        val d = drafts ?: return false
        if (!draftsOn || discarded) return false
        draftJob?.cancel()
        val form = _state.value.form
        runCatching { d.store.save(d.userId, d.institutionId, draftId, form) }
        return LeadDrafts.keepable(form)
    }

    /** The Discard button: no draft is left behind; [undo] puts it back (the caller shows Undo). */
    fun discardDraft(): LeadDraft? {
        val d = drafts ?: return null
        discarded = true
        draftJob?.cancel()
        val old = d.store.list(d.userId, d.institutionId).firstOrNull { it.id == draftId }
        d.store.remove(d.userId, d.institutionId, draftId)
        return old
    }

    fun undoDiscard(draft: LeadDraft) {
        drafts?.let { it.store.put(it.userId, it.institutionId, draft) }
    }

    /** "Discard" on the banner of another draft. */
    fun dropOtherDraft(id: String) {
        val d = drafts ?: return
        d.store.remove(d.userId, d.institutionId, id)
        _state.value = _state.value.copy(otherDrafts = _state.value.otherDrafts.filter { it.id != id })
    }

    private fun draftSaved() {
        val d = drafts ?: return
        draftJob?.cancel()
        d.store.remove(d.userId, d.institutionId, draftId)
        draftId = UUID.randomUUID().toString()
    }

    fun saveAnyway() {
        _state.value = _state.value.copy(saveAnyway = true)
    }

    /** "➕ Add number": the number goes to that lead, which then opens. */
    fun addNumberTo(duplicate: DuplicateLead, onOpen: (String) -> Unit) {
        val phone = BdMobile.normalize(_state.value.form.phone) ?: return
        viewModelScope.launch {
            repo.addPhone(duplicate.id, phone)
                .onSuccess { onOpen(duplicate.id) }
                .onFailure { e -> _state.value = _state.value.copy(error = e.message) }
        }
    }

    /** Saves; [next] keeps source and courses and clears the rest ("Save & next"). */
    fun save(next: Boolean, onSaved: (String) -> Unit, onNext: () -> Unit) {
        val s = _state.value
        if (s.saving) return
        if (s.problems.isNotEmpty()) {
            _state.value = s.copy(showProblems = true)
            return
        }
        if (s.duplicates.isNotEmpty() && !s.saveAnyway && leadId == null) {
            _state.value = s.copy(showProblems = true)
            return
        }
        _state.value = s.copy(saving = true, error = null)
        viewModelScope.launch {
            val original = s.original
            if (leadId == null || original == null) {
                repo.create(s.form.toRow(forEdit = false), s.form.courseIds.toList(), requestId)
                    .onSuccess { id ->
                        requestId = UUID.randomUUID().toString()
                        if (draftsOn) draftSaved()
                        if (next) {
                            _state.value = _state.value.copy(
                                form = s.form.next(),
                                saving = false,
                                showProblems = false,
                                duplicates = emptyList(),
                                saveAnyway = false,
                                addedCount = s.addedCount + 1
                            )
                            onNext()
                        } else {
                            discarded = true
                            _state.value = _state.value.copy(saving = false)
                            onSaved(id)
                        }
                    }
                    .onFailure { e -> _state.value = _state.value.copy(saving = false, error = e.message) }
            } else {
                val changes = s.form.toRow(forEdit = true).filterKeys { it != "source_id" || !s.sourceLocked }
                val courses = s.form.courseIds.toList().takeIf { it.toSet() != s.originalCourses.toSet() }
                repo.update(leadId, changes, original.version, courses)
                    .onSuccess { r ->
                        if (r.conflict) {
                            _state.value = _state.value.copy(saving = false, conflictBy = r.by.orEmpty())
                        } else {
                            _state.value = _state.value.copy(saving = false)
                            onSaved(leadId)
                        }
                    }
                    .onFailure { e -> _state.value = _state.value.copy(saving = false, error = e.message) }
            }
        }
    }

    /** After a conflict: load their version and edit again. */
    fun reload() {
        leadId?.let { load(it) }
    }

    companion object {
        fun factory(repo: LeadRepository, leadId: String?, presetPhone: String?, drafts: DraftHook? = null, continueDraft: String? = null) =
            viewModelFactory { initializer { LeadEditViewModel(repo, leadId, presetPhone, drafts, continueDraft) } }
    }
}
