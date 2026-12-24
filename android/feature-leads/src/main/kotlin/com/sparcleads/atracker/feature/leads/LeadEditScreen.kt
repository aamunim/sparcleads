package com.sparcleads.atracker.feature.leads

import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.LeadDraft
import com.sparcleads.atracker.core.model.LeadDrafts
import com.sparcleads.atracker.core.model.LeadForm.Problem
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.PillLink
import com.sparcleads.atracker.core.ui.TextButton

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun LeadEditScreen(
    vm: LeadEditor,
    isNew: Boolean,
    onSaved: (String) -> Unit,
    onOpenLead: (String) -> Unit,
    onBack: () -> Unit,
    onContinueDraft: (String) -> Unit = {},
    onDiscarded: (LeadDraft?) -> Unit = { onBack() },
    /** Opens Import numbers on the call log ("calls") or the phonebook ("contacts") tab (D224). */
    onImport: ((String) -> Unit)? = null
) {
    val state by vm.state.collectAsStateWithLifecycle()
    val form = state.form
    val shown = if (state.showProblems) state.problems.toSet() else emptySet()
    var moreOpen by rememberSaveable { mutableStateOf(false) }
    // the guardian's and the other number show once they have a number or are added
    var guardianOn by rememberSaveable { mutableStateOf(false) }
    var altOn by rememberSaveable { mutableStateOf(false) }
    val rules = state.rules
    val canGuardian = !rules.hidden("guardian")
    val canAlt = !rules.hidden("alt_phone")
    val missing = if (state.showProblems) state.layoutMissing.toSet() else emptySet()
    val showGuardian = canGuardian && (guardianOn || form.guardianPhone.isNotBlank() || form.guardianPhoneIntro.isNotBlank())
    val showAlt = canAlt && (altOn || form.altPhone.isNotBlank() || form.altPhoneIntro.isNotBlank() || "alt_phone" in missing)
    val scroll = rememberScrollState()
    val context = LocalContext.current
    val clipboard = LocalClipboardManager.current
    val c = At.colors
    // Back never asks: a new lead is kept as a draft (§2.55)
    val leave = {
        if (vm.flushDraft()) Toast.makeText(context, context.getString(S.string.draft_saved), Toast.LENGTH_SHORT).show()
        onBack()
    }
    BackHandler(onBack = leave)
    val owner = LocalLifecycleOwner.current
    DisposableEffect(owner) {
        val observer = LifecycleEventObserver { _, event -> if (event == Lifecycle.Event.ON_STOP) vm.flushDraft() }
        owner.lifecycle.addObserver(observer)
        onDispose { owner.lifecycle.removeObserver(observer) }
    }
    fun problem(vararg p: Problem): String? = p.firstOrNull { it in shown }?.let { context.getString(problemText(it)) }

    Surface(Modifier.fillMaxSize(), color = c.background) {
        Column(Modifier.safeDrawingPadding().imePadding().fillMaxSize()) {
            AtTopBar(
                stringResource(if (isNew) S.string.lead_new_title else S.string.lead_edit_title),
                onBack = leave,
                subtitle = if (state.addedCount > 0) stringResource(S.string.lead_added_count, state.addedCount) else null
            ) {
                if (isNew && LeadDrafts.keepable(form)) {
                    Pill(stringResource(S.string.lead_draft_saving), c.ok, icon = AtIcons.CircleCheck, bold = true)
                }
            }
            Column(
                Modifier.weight(1f).verticalScroll(scroll).widthIn(max = 640.dp).padding(horizontal = 16.dp, vertical = 14.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                val anyProblem = state.problems.isNotEmpty() || state.customProblems.isNotEmpty() || state.layoutMissing.isNotEmpty()
                if (state.showProblems && (anyProblem || state.duplicates.isNotEmpty() && !state.saveAnyway)) {
                    Banner(
                        stringResource(if (anyProblem) S.string.lead_fix_fields else S.string.dup_confirm),
                        c.danger,
                        icon = AtIcons.TriangleAlert
                    )
                }
                if (missing.isNotEmpty()) {
                    Text(
                        stringResource(
                            S.string.lead_layout_missing,
                            missing.joinToString(", ") { k -> LeadFieldLabels.res(k)?.let { context.getString(it) } ?: k }
                        ),
                        style = At.type.bodySmall,
                        color = c.danger.fg
                    )
                }
                state.error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
                state.conflictBy?.let { by ->
                    Banner(
                        stringResource(S.string.conflict_title, by.ifBlank { stringResource(S.string.conflict_someone) }),
                        c.warn,
                        icon = AtIcons.TriangleAlert,
                        action = stringResource(S.string.conflict_reload),
                        onAction = vm::reload
                    )
                }
                state.otherDrafts.firstOrNull()?.let { d ->
                    AtCard {
                        Text(stringResource(S.string.draft_banner, LeadDrafts.label(d)), style = At.type.body, color = c.text)
                        if (state.otherDrafts.size > 1) {
                            Text(
                                stringResource(S.string.draft_banner_more, state.otherDrafts.size - 1),
                                style = At.type.bodySmall,
                                color = c.textMuted
                            )
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            PillLink(stringResource(S.string.draft_continue), { onContinueDraft(d.id) }, filled = true)
                            PillLink(stringResource(S.string.draft_discard), { vm.dropOtherDraft(d.id) }, tone = c.danger, chevron = false)
                        }
                    }
                }
                if (isNew && onImport != null) {
                    ImportCard(
                        onCallLog = { onImport("calls") },
                        onContacts = { onImport("contacts") },
                        onPaste = {
                            val text = clipboard.getText()?.text.orEmpty()
                            val n = vm.pasteNumbers(text)
                            if (n >= 2) guardianOn = true
                            if (n >= 3) altOn = true
                            if (n == 0) Toast.makeText(context, context.getString(S.string.phn_paste_none), Toast.LENGTH_SHORT).show()
                        }
                    )
                }

                // Main details: the name and every number with its intro (D224)
                AtCard(padding = PaddingValues(16.dp)) {
                    CapText(stringResource(S.string.lead_main_details))
                    Input(
                        form.name,
                        { v -> vm.edit { it.copy(name = v) } },
                        S.string.lead_name,
                        shown,
                        Problem.NAME_MISSING,
                        Problem.NAME_TOO_LONG,
                        hint = S.string.lead_name_hint,
                        required = true
                    )
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            stringResource(S.string.lead_phone) + " *",
                            style = At.type.label,
                            color = c.text,
                            modifier = Modifier.weight(1f)
                        )
                        Text(stringResource(S.string.lead_intro_each), style = At.type.bodySmall, color = c.textFaint)
                    }
                    PhoneCard(
                        label = stringResource(S.string.lead_num_own),
                        tone = c.info,
                        phone = form.phone,
                        onPhone = { v -> vm.edit { it.copy(phone = v) } },
                        intro = form.phoneIntro,
                        onIntro = { v -> vm.edit { it.copy(phoneIntro = v) } },
                        error = problem(Problem.PHONE_INVALID, Problem.CONTACT_MISSING),
                        introHint = stringResource(S.string.lead_intro_hint)
                    ) {
                        WhatsAppChip(form.whatsappOnPhone) { vm.edit { it.copy(whatsappOnPhone = !it.whatsappOnPhone) } }
                    }
                    if (!form.whatsappOnPhone) {
                        Input(
                            form.whatsappNumber,
                            { v -> vm.edit { it.copy(whatsappNumber = v) } },
                            S.string.lead_whatsapp_number,
                            shown,
                            Problem.WHATSAPP_INVALID,
                            keyboard = KeyboardType.Phone
                        )
                        Input(
                            form.whatsappUsername,
                            { v -> vm.edit { it.copy(whatsappUsername = v) } },
                            S.string.lead_whatsapp_username,
                            shown,
                            Problem.USERNAME_INVALID
                        )
                    }
                    if (showGuardian) {
                        PhoneCard(
                            label = stringResource(S.string.lead_num_guardian),
                            tone = c.warn,
                            phone = form.guardianPhone,
                            onPhone = { v -> vm.edit { it.copy(guardianPhone = v) } },
                            intro = form.guardianPhoneIntro,
                            onIntro = { v -> vm.edit { it.copy(guardianPhoneIntro = v) } },
                            error = problem(Problem.GUARDIAN_PHONE_INVALID),
                            introHint = stringResource(S.string.lead_intro_hint_guardian)
                        ) {
                            SmallIconButton(AtIcons.X, stringResource(S.string.lead_num_remove)) {
                                guardianOn = false
                                vm.edit { it.copy(guardianPhone = "", guardianPhoneIntro = "") }
                            }
                        }
                    }
                    if (showAlt) {
                        PhoneCard(
                            label = stringResource(S.string.lead_num_other),
                            tone = c.teal,
                            phone = form.altPhone,
                            onPhone = { v -> vm.edit { it.copy(altPhone = v) } },
                            intro = form.altPhoneIntro,
                            onIntro = { v -> vm.edit { it.copy(altPhoneIntro = v) } },
                            error =
                            problem(Problem.ALT_PHONE_INVALID)
                                ?: if ("alt_phone" in missing) stringResource(S.string.cf_err_required) else null,
                            introHint = stringResource(S.string.lead_intro_hint)
                        ) {
                            SmallIconButton(AtIcons.X, stringResource(S.string.lead_num_remove)) {
                                altOn = false
                                vm.edit { it.copy(altPhone = "", altPhoneIntro = "") }
                            }
                        }
                    }
                    if (canGuardian && !showGuardian || canAlt && !showAlt) {
                        DashedButton(stringResource(S.string.lead_num_add)) {
                            if (canGuardian && !showGuardian) guardianOn = true else altOn = true
                        }
                    }
                    if (Problem.INTRO_TOO_LONG in shown) {
                        Text(stringResource(S.string.lead_err_intro), style = At.type.bodySmall, color = c.danger.fg)
                    }
                }

                if (state.duplicates.isNotEmpty()) {
                    AtCard(color = c.warn.bg, border = null) {
                        Text(stringResource(S.string.dup_title), style = At.type.name, color = c.warn.fg)
                        state.duplicates.forEach { d ->
                            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text(d.name + (d.phone?.let { " · $it" } ?: ""), style = At.type.body, color = c.text)
                                Text(listOfNotNull(d.stage, d.owner).joinToString(" · "), style = At.type.bodySmall, color = c.textMuted)
                            }
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                if (d.canOpen) PillLink(stringResource(S.string.dup_open), { onOpenLead(d.id) }, tone = c.warn)
                                if (isNew && form.phone.isNotBlank()) {
                                    PillLink(stringResource(S.string.dup_add_number), { vm.addNumberTo(d, onOpenLead) }, tone = c.warn)
                                }
                            }
                        }
                        if (isNew) {
                            if (state.saveAnyway) {
                                Text(stringResource(S.string.dup_saved_separate), style = At.type.bodySmall, color = c.textMuted)
                            } else {
                                TextButton(onClick = vm::saveAnyway) { Text(stringResource(S.string.dup_save_anyway)) }
                            }
                        }
                    }
                }

                val placeShown =
                    state.structure?.let { s ->
                        s.asksBranch && !rules.hidden("branch") || s.asksDepartment && !rules.hidden("department")
                    } ==
                        true
                if (placeShown || !rules.hidden("course") || !rules.hidden("rating") || !rules.hidden("source")) {
                    AtCard(padding = PaddingValues(16.dp)) {
                        val st = state.structure
                        if (st != null) LeadPlacePicks(st, form, rules, missing) { picked -> vm.edit { picked } }
                        val courses = state.lookups.courses.filter {
                            (it.isActive || it.id in form.courseIds) &&
                                (st == null || it.id in form.courseIds || st.offers(it.id, form.branchId, form.departmentId))
                        }
                        if (courses.isNotEmpty() && !rules.hidden("course")) {
                            CapText(stringResource(S.string.lead_courses) + if (rules.required("course")) " *" else "")
                            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                courses.forEach { course ->
                                    val on = course.id in form.courseIds
                                    val free = st?.free(course.id)
                                    FilterPill(
                                        if (free == null) {
                                            course.displayName()
                                        } else {
                                            stringResource(S.string.lead_course_free, course.displayName(), seatNum(free))
                                        },
                                        on,
                                        {
                                            vm.edit { f ->
                                                f.copy(
                                                    branchId = f.branchId ?: st?.branchOf(course.id)?.takeIf(st::worksIn),
                                                    courseIds = if (course.id in
                                                        f.courseIds
                                                    ) {
                                                        f.courseIds - course.id
                                                    } else {
                                                        f.courseIds + course.id
                                                    }
                                                )
                                            }
                                        },
                                        icon = if (on) AtIcons.Check else null
                                    )
                                }
                            }
                            if (Problem.COURSE_MISSING in shown) {
                                Text(stringResource(S.string.lead_err_course), style = At.type.bodySmall, color = c.danger.fg)
                            }
                        }
                        if (!rules.hidden("rating")) {
                            CapText(stringResource(S.string.lead_rating) + if (rules.required("rating")) " *" else "")
                            RatingTiles(form.rating) { r -> vm.edit { it.copy(rating = if (it.rating == r) null else r) } }
                            MissingLine("rating" in missing)
                        }
                        if (rules.hidden("source")) {
                            // hidden by the form layout (D230)
                        } else if (state.sourceLocked) {
                            CapText(stringResource(S.string.lead_source))
                            Text(
                                (
                                    state.lookups.source(
                                        form.sourceId
                                    )?.displayName() ?: ""
                                    ) + " · " + stringResource(S.string.lead_source_locked),
                                style = At.type.bodySmall,
                                color = c.textMuted
                            )
                        } else {
                            CapText(stringResource(S.string.lead_source) + if (rules.required("source")) " *" else "")
                            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                state.lookups.sources.filter { it.isActive }.forEach { src ->
                                    FilterPill(
                                        src.displayName(),
                                        form.sourceId == src.id,
                                        { vm.edit { it.copy(sourceId = if (it.sourceId == src.id) null else src.id) } }
                                    )
                                }
                            }
                            MissingLine("source" in missing)
                        }
                    }
                }

                val filled = listOf(
                    form.referredBy,
                    form.email,
                    form.area,
                    form.workplace,
                    form.guardianName,
                    form.guardianRelation,
                    form.notes
                ).count { it.isNotBlank() }
                val moreProblems = setOf(Problem.EMAIL_INVALID, Problem.NOTES_TOO_LONG)
                val moreVisible = moreOpen || filled > 0 && !isNew || shown.any { it in moreProblems } ||
                    missing.any { it in LeadFieldLabels.MORE }
                MoreRow(
                    stringResource(S.string.lead_more_details, filled),
                    stringResource(S.string.lead_more_sub),
                    moreVisible
                ) { moreOpen = !moreVisible }
                if (moreVisible) {
                    AtCard(padding = PaddingValues(16.dp)) {
                        if (!rules.hidden("referred_by")) {
                            Input(
                                form.referredBy,
                                { v -> vm.edit { it.copy(referredBy = v.take(120)) } },
                                S.string.lead_referred_by,
                                shown,
                                required = rules.required("referred_by"),
                                missing = "referred_by" in missing
                            )
                        }
                        if (!rules.hidden("email")) {
                            Input(
                                form.email,
                                { v -> vm.edit { it.copy(email = v.take(254)) } },
                                S.string.lead_email,
                                shown,
                                Problem.EMAIL_INVALID,
                                keyboard = KeyboardType.Email,
                                required = rules.required("email"),
                                missing = "email" in missing
                            )
                        }
                        if (!rules.hidden("area")) {
                            Input(
                                form.area,
                                { v -> vm.edit { it.copy(area = v.take(120)) } },
                                S.string.lead_area,
                                shown,
                                required = rules.required("area"),
                                missing = "area" in missing
                            )
                        }
                        if (!rules.hidden("workplace")) {
                            Input(
                                form.workplace,
                                { v -> vm.edit { it.copy(workplace = v.take(120)) } },
                                S.string.lead_workplace,
                                shown,
                                required = rules.required("workplace"),
                                missing = "workplace" in missing
                            )
                        }
                        if (canGuardian) {
                            Input(
                                form.guardianName,
                                { v -> vm.edit { it.copy(guardianName = v.take(120)) } },
                                S.string.lead_guardian_name,
                                shown,
                                required = rules.required("guardian"),
                                missing = "guardian" in missing
                            )
                            Input(form.guardianRelation, { v ->
                                vm.edit { it.copy(guardianRelation = v.take(40)) }
                            }, S.string.lead_guardian_relation, shown)
                        }
                        if (!rules.hidden("notes")) {
                            Input(
                                form.notes,
                                { v -> vm.edit { it.copy(notes = v) } },
                                S.string.lead_notes,
                                shown,
                                Problem.NOTES_TOO_LONG,
                                hint = S.string.lead_notes_hint,
                                singleLine = false,
                                required = rules.required("notes"),
                                missing = "notes" in missing
                            )
                        }
                    }
                }
                state.formGroups.forEach { (section, custom) ->
                    CustomFieldInputs(
                        custom,
                        form.custom,
                        if (state.showProblems) state.customProblems else emptyMap(),
                        section = section
                    ) { key, v -> vm.edit { f -> f.copy(custom = f.custom + (key to v)) } }
                }
                if (isNew && LeadDrafts.keepable(form)) {
                    TextButton(onClick = { onDiscarded(vm.discardDraft()) }, modifier = Modifier.align(Alignment.CenterHorizontally)) {
                        Text(stringResource(S.string.draft_discard), color = c.danger.fg)
                    }
                }
            }
            // the save bar sits on top of the keyboard (§2.10.5)
            BottomActionBar {
                if (isNew) {
                    AtButton(
                        stringResource(S.string.lead_save_next),
                        { vm.save(next = true, onSaved = onSaved, onNext = {}) },
                        Modifier.weight(1f),
                        kind = ButtonKind.Outline,
                        enabled = !state.saving
                    )
                }
                AtButton(
                    stringResource(if (isNew) S.string.lead_save else S.string.lead_save_changes),
                    { vm.save(next = false, onSaved = onSaved, onNext = {}) },
                    Modifier.weight(1.3f),
                    icon = AtIcons.Check,
                    enabled = !state.saving && !state.loading
                )
            }
        }
    }
}

@Composable
private fun Input(
    value: String,
    onChange: (String) -> Unit,
    label: Int,
    shown: Set<Problem>,
    vararg problems: Problem,
    hint: Int? = null,
    keyboard: KeyboardType = KeyboardType.Text,
    singleLine: Boolean = true,
    required: Boolean = false,
    missing: Boolean = false
) {
    val problem = problems.firstOrNull { it in shown }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(stringResource(label) + if (required) " *" else "", style = At.type.label, color = At.colors.text)
        OutlinedTextField(
            value = value,
            onValueChange = onChange,
            placeholder = hint?.let { h -> { Text(stringResource(h)) } },
            isError = problem != null || missing,
            supportingText = when {
                problem != null -> {
                    { Text(stringResource(problemText(problem))) }
                }
                missing -> {
                    { Text(stringResource(S.string.cf_err_required)) }
                }
                else -> null
            },
            singleLine = singleLine,
            minLines = if (singleLine) 1 else 3,
            keyboardOptions = KeyboardOptions(keyboardType = keyboard),
            modifier = Modifier.fillMaxWidth()
        )
    }
}

/** "This is needed." under a built-in field the form layout requires (D230). */
@Composable
internal fun MissingLine(on: Boolean) {
    if (on) Text(stringResource(S.string.cf_err_required), style = At.type.bodySmall, color = At.colors.danger.fg)
}

/** Names of the built-in lead fields a form layout can hide or require (D230). */
object LeadFieldLabels {
    /** Fields inside "More details". */
    val MORE = setOf("referred_by", "email", "area", "workplace", "guardian", "notes")

    fun res(key: String): Int? = when (key) {
        "name" -> S.string.lead_name
        "phone" -> S.string.lead_phone
        "branch" -> S.string.lead_branch
        "department" -> S.string.lead_department
        "course" -> S.string.lead_courses
        "source" -> S.string.lead_source
        "rating" -> S.string.lead_rating
        "referred_by" -> S.string.lead_referred_by
        "alt_phone" -> S.string.lead_num_other
        "email" -> S.string.lead_email
        "area" -> S.string.lead_area
        "workplace" -> S.string.lead_workplace
        "guardian" -> S.string.lead_guardian_name
        "notes" -> S.string.lead_notes
        else -> null
    }
}

private fun seatNum(v: Int) = if (java.util.Locale.getDefault().language ==
    "bn"
) {
    com.sparcleads.atracker.core.model.MessageDates.bnDigits(v.toString())
} else {
    v.toString()
}
