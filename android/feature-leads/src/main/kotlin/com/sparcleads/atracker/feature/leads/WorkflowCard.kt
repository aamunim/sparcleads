package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.WfId
import com.sparcleads.atracker.core.model.WfMissing
import com.sparcleads.atracker.core.model.WfStep
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import java.time.ZoneId

@Composable
internal fun WfStep.title() = listOfNotNull(icon, localName(label, labelBn)).joinToString(" ")

@Composable
internal fun WfMissing.text() = localName(en, bn)

@Composable
private fun WfId.title() = localName(label, labelBn)

/**
 * The steps after Mark admitted up to "Admission confirmed" (§3.6 4.3–4.5, §3.8): outside IDs such
 * as the NU Admission ID, each step with what it still needs, "Mark done" on the next one and Undo
 * on the last done one (reverse order, with a reason).
 */
@Composable
internal fun WorkflowCard(vm: LeadPageViewModel, state: LeadPageState, zone: ZoneId) {
    val w = state.workflow ?: return
    val lead = state.detail?.lead ?: return
    if (lead.deletedAt != null || !w.enabled || !w.admitted) return
    var doing by remember { mutableStateOf<WfStep?>(null) }
    var undoing by remember { mutableStateOf<WfStep?>(null) }
    var editingId by remember { mutableStateOf<WfId?>(null) }
    val c = At.colors
    val busy = state.busy
    val next = w.next
    val lastDone = w.steps.lastOrNull { it.doneAt != null }

    AtCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(AtIcons.ListChecks, null, Modifier.size(20.dp), tint = c.textMuted)
            Text(stringResource(S.string.wf_title), style = At.type.name, modifier = Modifier.weight(1f))
            when {
                w.confirmedAt != null -> Pill(stringResource(S.string.wf_confirmed), c.ok)
                next != null && next.missing.isEmpty() -> Pill(stringResource(S.string.wf_ready), c.info)
                else -> Pill(stringResource(S.string.wf_waiting), c.warn)
            }
        }
        w.confirmedAt?.let {
            Text(stringResource(S.string.wf_confirmed_on, LeadTime.day(it, zone).orEmpty()), style = At.type.bodySmall, color = c.textMuted)
        }
        if (w.externalIds.isNotEmpty()) {
            RowGroup(
                rows = w.externalIds.map<WfId, @Composable () -> Unit> { id ->
                    {
                        ListLine(
                            title = id.title(),
                            sub = id.value ?: stringResource(S.string.wf_not_set),
                            subColor = if (id.value == null) c.warn.fg else c.textMuted,
                            onClick = if (w.canAct && !busy) ({ editingId = id }) else null
                        ) {
                            if (w.canAct) {
                                IconAction(AtIcons.Pencil, stringResource(S.string.wf_edit_id), {
                                    editingId = id
                                }, enabled = !busy)
                            }
                        }
                    }
                }
            )
        }
        RowGroup(
            rows = w.steps.map<WfStep, @Composable () -> Unit> { step ->
                {
                    val done = step.doneAt != null
                    val sub = if (done) {
                        listOfNotNull(
                            stringResource(S.string.wf_done_by, LeadTime.day(step.doneAt, zone).orEmpty(), step.doneBy ?: "—"),
                            step.note
                        ).joinToString(" · ")
                    } else if (step.missing.isEmpty()) {
                        stringResource(S.string.wf_ready_to_mark)
                    } else {
                        step.missing.map { it.text() }.joinToString(" ")
                    }
                    ListLine(
                        title = step.title(),
                        sub = sub,
                        subColor = when {
                            done -> c.ok.fg
                            step.missing.isEmpty() -> c.info.fg
                            else -> c.textMuted
                        },
                        leading = {
                            Icon(
                                if (done) AtIcons.CircleCheck else AtIcons.Clock,
                                null,
                                Modifier.size(20.dp),
                                tint = if (done) c.ok.fg else c.textFaint
                            )
                        }
                    ) {
                        if (done && step.key == lastDone?.key && step.canAct) {
                            IconAction(AtIcons.Undo2, stringResource(S.string.wf_undo), { undoing = step }, enabled = !busy)
                        }
                    }
                }
            }
        )
        if (next != null && w.confirmedAt == null) {
            if (next.canAct) {
                AtButton(
                    stringResource(S.string.wf_mark, localName(next.label, next.labelBn)),
                    { doing = next },
                    Modifier.fillMaxWidth(),
                    kind = if (next.missing.isEmpty()) ButtonKind.Primary else ButtonKind.Tonal,
                    icon = AtIcons.Check,
                    enabled = !busy,
                    compact = true
                )
            } else {
                Text(stringResource(S.string.wf_only_officer), style = At.type.bodySmall, color = c.textMuted)
            }
        }
    }

    doing?.let { step ->
        DoStepSheet(
            step = step,
            ids = w.externalIds.filter { it.key in step.needsIds },
            busy = busy,
            error = state.error,
            onSave = { note, ids -> vm.workflowDo(step.key, note, ids) { doing = null } },
            onDismiss = { doing = null }
        )
    }
    undoing?.let { step ->
        ReasonSheet(
            title = stringResource(S.string.wf_undo_title, localName(step.label, step.labelBn)),
            hint = stringResource(S.string.wf_undo_hint),
            note = stringResource(S.string.wf_undo_note),
            button = stringResource(S.string.wf_undo),
            busy = busy,
            error = state.error,
            onSave = { reason -> vm.workflowUndo(step.key, reason) { undoing = null } },
            onDismiss = { undoing = null }
        )
    }
    editingId?.let { id ->
        IdSheet(
            id = id,
            busy = busy,
            error = state.error,
            onSave = { value -> vm.setExternalId(id.key, value) { editingId = null } },
            onDismiss = { editingId = null }
        )
    }
}

/** Mark a step done: the IDs it needs (typed here when missing), what else is missing, and a note. */
@Composable
private fun DoStepSheet(
    step: WfStep,
    ids: List<WfId>,
    busy: Boolean,
    error: String?,
    onSave: (String?, Map<String, String>) -> Unit,
    onDismiss: () -> Unit
) {
    var note by remember { mutableStateOf("") }
    var values by remember { mutableStateOf(ids.associate { it.key to it.value.orEmpty() }) }
    // The IDs are typed here, so their "is needed" lines are not shown again.
    val other = step.missing.filterNot { it.kind == "external_id" && it.id in values.keys }
    val idsOk = ids.all { values[it.key].orEmpty().isNotBlank() }
    AtSheet(
        title = step.title(),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy && idsOk && other.isEmpty(), onClick = {
                onSave(note.trim().ifEmpty { null }, values.mapValues { it.value.trim() }.filterValues { it.isNotEmpty() })
            }) { Text(stringResource(S.string.wf_mark_short)) }
        }
    ) {
        ids.forEach { id ->
            OutlinedTextField(
                value = values[id.key].orEmpty(),
                onValueChange = { t -> values = values + (id.key to t.take(60)) },
                label = { Text(id.title()) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
        }
        other.forEach { m -> Text("• " + m.text(), style = At.type.bodySmall, color = At.colors.warn.fg) }
        OutlinedTextField(
            value = note,
            onValueChange = { note = it.take(500) },
            label = { Text(stringResource(S.string.move_note_optional)) },
            modifier = Modifier.fillMaxWidth()
        )
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}

@Composable
private fun IdSheet(id: WfId, busy: Boolean, error: String?, onSave: (String?) -> Unit, onDismiss: () -> Unit) {
    var value by remember { mutableStateOf(id.value.orEmpty()) }
    AtSheet(
        title = id.title(),
        onDismiss = onDismiss,
        buttons = {
            if (id.value != null) {
                OutlinedButton(enabled = !busy, onClick = { onSave(null) }) { Text(stringResource(S.string.wf_clear)) }
            } else {
                OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            }
            Button(enabled = !busy && value.isNotBlank(), onClick = { onSave(value.trim()) }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        OutlinedTextField(
            value = value,
            onValueChange = { value = it.take(60) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}
