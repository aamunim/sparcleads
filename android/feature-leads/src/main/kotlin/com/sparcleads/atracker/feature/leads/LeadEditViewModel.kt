package com.sparcleads.atracker.feature.leads

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.sparcleads.atracker.core.data.DraftStore
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.model.CustomFields
import com.sparcleads.atracker.core.model.DuplicateLead
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.model.FormRules
import com.sparcleads.atracker.core.model.Lead
import com.sparcleads.atracker.core.model.LeadDraft
import com.sparcleads.atracker.core.model.LeadDrafts
import com.sparcleads.atracker.core.model.LeadForm
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.Structure
import com.sparcleads.atracker.shared.BdMobile
import java.util.UUID
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject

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
    val otherDrafts: List<LeadDraft> = emptyList(),
    /** The institution's lead fields (D229), in order. */
    val fields: List<FieldDef> = emptyList(),
    /** The Add / Edit lead layout (D230): hidden and required fields, custom field order. */
    val rules: FormRules = FormRules(),
    /** Branches, departments and classes (D289), for the branch and department chips; null until loaded. */
    val structure: Structure? = null
) {
    val problems: List<LeadForm.Problem> get() =
        form.problems(coursesExist = lookups.courses.any { it.isActive } && rules.required("course"))

    /** Custom fields this form shows, in the layout's order (D230), whose conditions hold now (D255). */
    val formFields: List<FieldDef> get() = rules.visible(fields, form.custom, form.rating, form.courseIds)

    /** [formFields] in the layout's sections (D255). */
    val formGroups get() = rules.grouped(formFields)

    /** Built-in fields the layout requires that are still empty (D230). */
    val layoutMissing: List<String> get() = rules.missing(form, structure)

    /** Custom fields with a problem, by key (D229). */
    val customProblems: Map<String, String> get() = formFields
        .mapNotNull { f -> CustomFields.problem(f, form.custom[f.key])?.let { f.key to it } }.toMap()

    /** The `custom` object to save, or null when nothing changed. */
    fun customToSave(): JsonObject? {
        if (fields.none { !it.archived && it.editable }) return null
        val base = original?.custom ?: JsonObject(emptyMap())
        val next = CustomFields.merge(fields, rules.cleared(form.custom, form.rating, form.courseIds), base)
        return next.takeIf { it != base }
    }
    val sourceLocked: Boolean get() = original?.sourceId != null
}

/** What the Add / edit lead form needs (D224); the view model, or a fixed one in screenshot tests. */
interface LeadEditor {
    val state: StateFlow<LeadEditState>
    fun edit(change: (LeadForm) -> LeadForm)
    fun flushDraft(): Boolean
    fun discardDraft(): LeadDraft?
    fun dropOtherDraft(id: String)
    fun pasteNumbers(text: String): Int
    fun saveAnyway()
    fun addNumberTo(duplicate: DuplicateLead, onOpen: (String) -> Unit)
    fun save(next: Boolean, onSaved: (String) -> Unit, onNext: () -> Unit)
    fun reload()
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
) : ViewModel(),
    LeadEditor {
    private val _state = MutableStateFlow(LeadEditState(form = LeadForm(phone = presetPhone.orEmpty()), loading = leadId != null))
    override val state: StateFlow<LeadEditState> = _state.asStateFlow()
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
        viewModelScope.launch {
            repo.structure().onSuccess { _state.value = _state.value.copy(structure = it) }
        }
        viewModelScope.launch {
            repo.fieldsList("lead").onSuccess { _state.value = _state.value.copy(fields = it) }
        }
        viewModelScope.launch {
            repo.formRules(if (leadId == null) "add_lead" else "edit_lead").onSuccess { _state.value = _state.value.copy(rules = it) }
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
                        form = LeadForm.from(lead, d.courses).copy(custom = CustomFields.toRaw(lead.custom)),
                        original = lead,
                        originalCourses = d.courses,
                        loading = false,
                        conflictBy = null
                    )
                }
                .onFailure { e -> _state.value = _state.value.copy(loading = false, error = e.message) }
        }
    }

    override fun edit(change: (LeadForm) -> LeadForm) {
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
    override fun flushDraft(): Boolean {
        val d = drafts ?: return false
        if (!draftsOn || discarded) return false
        draftJob?.cancel()
        val form = _state.value.form
        runCatching { d.store.save(d.userId, d.institutionId, draftId, form) }
        return LeadDrafts.keepable(form)
    }

    /** The Discard button: no draft is left behind; [undo] puts it back (the caller shows Undo). */
    override fun discardDraft(): LeadDraft? {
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
    override fun dropOtherDraft(id: String) {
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

    /**
     * "Paste" on the import card (D224): the Bangladesh mobiles in [text] fill the empty number
     * slots (own, guardian, other) in that order. Answers how many slots were filled.
     */
    override fun pasteNumbers(text: String): Int {
        val found = PASTE_NUMBER.findAll(BdMobile.toAsciiDigits(text)).mapNotNull {
            BdMobile.normalize(it.value)
        }.distinct().toMutableList()
        if (found.isEmpty()) return 0
        var n = 0
        edit { f ->
            var g = f
            if (g.phone.isBlank() && found.isNotEmpty()) g = g.copy(phone = found.removeAt(0)).also { n++ }
            if (g.guardianPhone.isBlank() && found.isNotEmpty()) g = g.copy(guardianPhone = found.removeAt(0)).also { n++ }
            if (g.altPhone.isBlank() && found.isNotEmpty()) g = g.copy(altPhone = found.removeAt(0)).also { n++ }
            g
        }
        return n
    }

    /** A number picked on Import numbers fills this form: its number, name and intro (D224). */
    fun applyPick(pick: LeadDraft) {
        edit { f ->
            f.copy(
                phone = f.phone.ifBlank { pick.form.phone },
                name = f.name.ifBlank { pick.form.name },
                phoneIntro = f.phoneIntro.ifBlank { pick.form.phoneIntro }
            )
        }
    }

    override fun saveAnyway() {
        _state.value = _state.value.copy(saveAnyway = true)
    }

    /** "➕ Add number": the number goes to that lead, which then opens. */
    override fun addNumberTo(duplicate: DuplicateLead, onOpen: (String) -> Unit) {
        val phone = BdMobile.normalize(_state.value.form.phone) ?: return
        viewModelScope.launch {
            repo.addPhone(duplicate.id, phone)
                .onSuccess { onOpen(duplicate.id) }
                .onFailure { e -> _state.value = _state.value.copy(error = e.message) }
        }
    }

    /** Saves; [next] keeps source and courses and clears the rest ("Save & next"). */
    override fun save(next: Boolean, onSaved: (String) -> Unit, onNext: () -> Unit) {
        val s = _state.value
        if (s.saving) return
        if (s.problems.isNotEmpty() || s.customProblems.isNotEmpty() || s.layoutMissing.isNotEmpty()) {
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
                repo.create(s.form.toRow(forEdit = false), s.form.courseIds.toList(), requestId, s.customToSave())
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
                repo.update(leadId, changes, original.version, courses, s.customToSave())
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
    override fun reload() {
        leadId?.let { load(it) }
    }

    companion object {
        private val PASTE_NUMBER = Regex("(?:\\+?88)?01[3-9](?:[ -]?[0-9]){8}")

        fun factory(repo: LeadRepository, leadId: String?, presetPhone: String?, drafts: DraftHook? = null, continueDraft: String? = null) =
            viewModelFactory { initializer { LeadEditViewModel(repo, leadId, presetPhone, drafts, continueDraft) } }
    }
}
