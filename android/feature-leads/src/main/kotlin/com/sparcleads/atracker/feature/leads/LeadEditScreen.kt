package com.sparcleads.atracker.feature.leads

import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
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
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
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
import com.sparcleads.atracker.core.ui.BackButton
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.Card
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.TextButton

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun LeadEditScreen(
    vm: LeadEditViewModel,
    isNew: Boolean,
    onSaved: (String) -> Unit,
    onOpenLead: (String) -> Unit,
    onBack: () -> Unit,
    onContinueDraft: (String) -> Unit = {},
    onDiscarded: (LeadDraft?) -> Unit = { onBack() }
) {
    val state by vm.state.collectAsStateWithLifecycle()
    val form = state.form
    val shown = if (state.showProblems) state.problems.toSet() else emptySet()
    var moreOpen by rememberSaveable { mutableStateOf(false) }
    val scroll = rememberScrollState()
    val context = LocalContext.current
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

    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().imePadding().fillMaxSize()) {
            Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                BackButton(leave)
                Text(
                    stringResource(if (isNew) S.string.lead_new_title else S.string.lead_edit_title),
                    style = MaterialTheme.typography.titleLarge,
                    modifier = Modifier.weight(1f)
                )
                if (state.addedCount >
                    0
                ) {
                    Text(stringResource(S.string.lead_added_count, state.addedCount), style = MaterialTheme.typography.bodySmall)
                }
            }
            Column(
                Modifier.weight(1f).verticalScroll(scroll).widthIn(max = 640.dp).padding(horizontal = 16.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                if (state.showProblems && (state.problems.isNotEmpty() || state.duplicates.isNotEmpty() && !state.saveAnyway)) {
                    Text(
                        stringResource(if (state.problems.isNotEmpty()) S.string.lead_fix_fields else S.string.dup_confirm),
                        color = MaterialTheme.colorScheme.error
                    )
                }
                state.error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
                state.conflictBy?.let { by ->
                    Card {
                        Column(Modifier.padding(12.dp)) {
                            Text(stringResource(S.string.conflict_title, by.ifBlank { stringResource(S.string.conflict_someone) }))
                            TextButton(onClick = vm::reload) { Text(stringResource(S.string.conflict_reload)) }
                        }
                    }
                }
                state.otherDrafts.firstOrNull()?.let { d ->
                    Card {
                        Column(Modifier.padding(12.dp)) {
                            Text(stringResource(S.string.draft_banner, LeadDrafts.label(d)))
                            if (state.otherDrafts.size > 1) {
                                Text(
                                    stringResource(S.string.draft_banner_more, state.otherDrafts.size - 1),
                                    style = MaterialTheme.typography.bodySmall
                                )
                            }
                            Row {
                                TextButton(onClick = { onContinueDraft(d.id) }) { Text(stringResource(S.string.draft_continue)) }
                                TextButton(onClick = { vm.dropOtherDraft(d.id) }) { Text(stringResource(S.string.draft_discard)) }
                            }
                        }
                    }
                }
                if (isNew) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            stringResource(S.string.lead_form_subtitle),
                            style = MaterialTheme.typography.bodySmall,
                            modifier = Modifier.weight(1f)
                        )
                        if (LeadDrafts.keepable(form)) {
                            TextButton(onClick = { onDiscarded(vm.discardDraft()) }) { Text(stringResource(S.string.draft_discard)) }
                        }
                    }
                }

                Input(
                    form.name,
                    { v ->
                        vm.edit { it.copy(name = v) }
                    },
                    S.string.lead_name,
                    shown,
                    Problem.NAME_MISSING,
                    Problem.NAME_TOO_LONG,
                    hint = S.string.lead_name_hint
                )
                Input(
                    form.phone,
                    { v -> vm.edit { it.copy(phone = v.take(20)) } },
                    S.string.lead_phone,
                    shown,
                    Problem.PHONE_INVALID,
                    Problem.CONTACT_MISSING,
                    keyboard = KeyboardType.Phone
                )

                if (state.duplicates.isNotEmpty()) {
                    Card {
                        Column(Modifier.padding(12.dp)) {
                            Text(stringResource(S.string.dup_title), style = MaterialTheme.typography.titleSmall)
                            state.duplicates.forEach { d ->
                                Text(d.name + (d.phone?.let { " · $it" } ?: ""))
                                Text(listOfNotNull(d.stage, d.owner).joinToString(" · "), style = MaterialTheme.typography.bodySmall)
                                Row {
                                    if (d.canOpen) TextButton(onClick = { onOpenLead(d.id) }) { Text(stringResource(S.string.dup_open)) }
                                    if (isNew && form.phone.isNotBlank()) {
                                        TextButton(onClick = {
                                            vm.addNumberTo(d, onOpenLead)
                                        }) { Text(stringResource(S.string.dup_add_number)) }
                                    }
                                }
                            }
                            if (isNew) {
                                if (state.saveAnyway) {
                                    Text(stringResource(S.string.dup_saved_separate), style = MaterialTheme.typography.bodySmall)
                                } else {
                                    TextButton(onClick = vm::saveAnyway) { Text(stringResource(S.string.dup_save_anyway)) }
                                }
                            }
                        }
                    }
                }

                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(S.string.lead_whatsapp_on_phone), modifier = Modifier.weight(1f))
                    Switch(form.whatsappOnPhone, onCheckedChange = { on -> vm.edit { it.copy(whatsappOnPhone = on) } })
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

                val courses = state.lookups.courses.filter { it.isActive || it.id in form.courseIds }
                if (courses.isNotEmpty()) {
                    Text(stringResource(S.string.lead_courses) + " *", style = MaterialTheme.typography.titleSmall)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        courses.forEach { c ->
                            FilterChip(
                                selected = c.id in form.courseIds,
                                onClick = {
                                    vm.edit { f -> f.copy(courseIds = if (c.id in f.courseIds) f.courseIds - c.id else f.courseIds + c.id) }
                                },
                                label = { Text(c.displayName()) }
                            )
                        }
                    }
                    Text(
                        stringResource(if (Problem.COURSE_MISSING in shown) S.string.lead_err_course else S.string.lead_courses_hint),
                        style = MaterialTheme.typography.bodySmall,
                        color = if (Problem.COURSE_MISSING in shown) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.outline
                    )
                }

                Text(stringResource(S.string.lead_quick_details), style = MaterialTheme.typography.titleSmall)
                Text(stringResource(S.string.lead_rating), style = MaterialTheme.typography.labelMedium)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf("hot", "warm", "cold").forEach { r ->
                        FilterChip(
                            selected = form.rating == r,
                            onClick = { vm.edit { it.copy(rating = if (it.rating == r) null else r) } },
                            label = { Text(ratingIcon(r) + " " + stringResource(ratingText(r))) }
                        )
                    }
                }
                Text(stringResource(S.string.lead_source), style = MaterialTheme.typography.labelMedium)
                if (state.sourceLocked) {
                    Text(
                        (state.lookups.source(form.sourceId)?.displayName() ?: "") + " · " + stringResource(S.string.lead_source_locked),
                        style = MaterialTheme.typography.bodySmall
                    )
                } else {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        state.lookups.sources.filter { it.isActive }.forEach { src ->
                            FilterChip(
                                selected = form.sourceId == src.id,
                                onClick = { vm.edit { it.copy(sourceId = if (it.sourceId == src.id) null else src.id) } },
                                label = { Text(src.displayName()) }
                            )
                        }
                    }
                }
                Input(form.referredBy, { v -> vm.edit { it.copy(referredBy = v.take(120)) } }, S.string.lead_referred_by, shown)

                val filled = listOf(
                    form.altPhone,
                    form.email,
                    form.area,
                    form.workplace,
                    form.guardianName,
                    form.guardianPhone,
                    form.guardianRelation,
                    form.notes
                ).count { it.isNotBlank() }
                val moreProblems =
                    setOf(Problem.ALT_PHONE_INVALID, Problem.GUARDIAN_PHONE_INVALID, Problem.EMAIL_INVALID, Problem.NOTES_TOO_LONG)
                val moreVisible = moreOpen || filled > 0 && !isNew || shown.any { it in moreProblems }
                TextButton(onClick = { moreOpen = !moreVisible }) {
                    Text((if (moreVisible) "▾ " else "▸ ") + stringResource(S.string.lead_more_details, filled))
                }
                if (moreVisible) {
                    Input(
                        form.altPhone,
                        { v -> vm.edit { it.copy(altPhone = v.take(20)) } },
                        S.string.lead_alt_phone,
                        shown,
                        Problem.ALT_PHONE_INVALID,
                        keyboard = KeyboardType.Phone
                    )
                    Input(
                        form.email,
                        { v -> vm.edit { it.copy(email = v.take(254)) } },
                        S.string.lead_email,
                        shown,
                        Problem.EMAIL_INVALID,
                        keyboard = KeyboardType.Email
                    )
                    Input(form.area, { v -> vm.edit { it.copy(area = v.take(120)) } }, S.string.lead_area, shown)
                    Input(form.workplace, { v -> vm.edit { it.copy(workplace = v.take(120)) } }, S.string.lead_workplace, shown)
                    Input(form.guardianName, { v -> vm.edit { it.copy(guardianName = v.take(120)) } }, S.string.lead_guardian_name, shown)
                    Input(
                        form.guardianPhone,
                        { v -> vm.edit { it.copy(guardianPhone = v.take(20)) } },
                        S.string.lead_guardian_phone,
                        shown,
                        Problem.GUARDIAN_PHONE_INVALID,
                        keyboard = KeyboardType.Phone
                    )
                    Input(form.guardianRelation, { v ->
                        vm.edit { it.copy(guardianRelation = v.take(40)) }
                    }, S.string.lead_guardian_relation, shown)
                    Input(
                        form.notes,
                        { v -> vm.edit { it.copy(notes = v) } },
                        S.string.lead_notes,
                        shown,
                        Problem.NOTES_TOO_LONG,
                        hint = S.string.lead_notes_hint,
                        singleLine = false
                    )
                }
            }
            // the save bar sits on top of the keyboard (§2.10.5)
            Row(Modifier.fillMaxWidth().padding(12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End)) {
                if (isNew) {
                    OutlinedButton(enabled = !state.saving, onClick = { vm.save(next = true, onSaved = onSaved, onNext = {}) }) {
                        Text(stringResource(S.string.lead_save_next))
                    }
                }
                Button(enabled = !state.saving && !state.loading, onClick = { vm.save(next = false, onSaved = onSaved, onNext = {}) }) {
                    Text(stringResource(if (isNew) S.string.lead_save else S.string.lead_save_changes))
                }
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
    singleLine: Boolean = true
) {
    val problem = problems.firstOrNull { it in shown }
    OutlinedTextField(
        value = value,
        onValueChange = onChange,
        label = { Text(stringResource(label)) },
        placeholder = hint?.let { h -> { Text(stringResource(h)) } },
        isError = problem != null,
        supportingText = problem?.let { p -> { Text(stringResource(problemText(p))) } },
        singleLine = singleLine,
        minLines = if (singleLine) 1 else 3,
        keyboardOptions = KeyboardOptions(keyboardType = keyboard),
        modifier = Modifier.fillMaxWidth()
    )
}
