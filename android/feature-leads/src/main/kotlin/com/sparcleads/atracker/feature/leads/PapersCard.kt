package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.LeadPaper
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.PaperFile
import com.sparcleads.atracker.core.model.ReadyStage
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.core.ui.TextButton
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.launch
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

@Composable
private fun LeadPaper.label() = localName(name, nameBn)

/**
 * The Papers card (§3.7 5.2): folded to "📄 Papers · 3 of 5 required"; open, the file's place, each
 * paper (tap ticks, ⋯ details), and "Remind to bring" as a next call.
 */
@Composable
internal fun PapersCard(vm: LeadPageViewModel, state: LeadPageState, lookups: Lookups, zone: ZoneId) {
    val p = state.papers ?: return
    val lead = state.detail?.lead ?: return
    if (lead.deletedAt != null) return
    var open by rememberSaveable { mutableStateOf(false) }
    var detail by remember { mutableStateOf<LeadPaper?>(null) }
    var folder by remember { mutableStateOf(false) }
    var ready by remember { mutableStateOf<ReadyStage?>(null) }
    var rejecting by remember { mutableStateOf<PaperFile?>(null) }
    var fileNote by remember { mutableStateOf<Int?>(null) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    // papers the applicant sent open the card by themselves (D316)
    LaunchedEffect(p.filesWaiting > 0) { if (p.filesWaiting > 0) open = true }
    val canEdit = p.canEdit && !state.busy
    val c = At.colors
    val onResult: (com.sparcleads.atracker.core.model.PaperResult) -> Unit = { r -> ready = r.ready }

    AtCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(AtIcons.FileText, null, Modifier.size(20.dp), tint = c.textMuted)
            Text(stringResource(S.string.papers_title), style = At.type.name, modifier = Modifier.weight(1f))
            if (p.filesWaiting > 0) Pill(stringResource(S.string.pf_n_to_check, p.filesWaiting), c.info)
            if (p.required > 0) {
                Pill(
                    stringResource(S.string.papers_n_of_m, p.received, p.required),
                    if (p.missing == 0) c.ok else c.warn
                )
            }
            IconAction(
                if (open) AtIcons.ChevronUp else AtIcons.ChevronDown,
                stringResource(if (open) S.string.papers_fold else S.string.papers_unfold),
                { open = !open }
            )
        }
        if (!open) return@AtCard
        if (p.papers.isEmpty()) {
            Text(stringResource(S.string.papers_none), style = At.type.bodySmall, color = c.textMuted)
            return@AtCard
        }
        fileNote?.let { Text(stringResource(it), style = At.type.bodySmall, color = c.textMuted) }
        PaperFilesBlock(
            papers = p.papers,
            zone = zone,
            canEdit = canEdit,
            onOpen = { f ->
                fileNote = S.string.pf_opening
                scope.launch {
                    fileNote = vm.paperFile(f.path).fold(
                        onSuccess = { if (openPaper(context, f, it)) null else S.string.pf_no_app },
                        onFailure = { S.string.pf_open_failed }
                    )
                }
            },
            onAccept = { f -> vm.paperReview(f.id, true, null, onResult) },
            onReject = { rejecting = it }
        )
        ListLine(
            title = p.keptAt?.let { stringResource(S.string.papers_kept_at, it) } ?: stringResource(S.string.papers_kept_at_none),
            sub = null,
            leading = { Icon(AtIcons.FolderOpen, null, Modifier.size(20.dp), tint = c.textMuted) },
            onClick = if (canEdit) ({ folder = true }) else null
        )
        RowGroup(
            rows = p.papers.map<LeadPaper, @Composable () -> Unit> { paper ->
                {
                    ListLine(
                        title = paper.label() + if (!paper.isRequired) " · " + stringResource(S.string.papers_optional) else "",
                        sub = paperLine(paper, zone),
                        subColor = if (!paper.applies) c.textFaint else c.textMuted,
                        leading = {
                            Checkbox(
                                checked = paper.status == "received",
                                enabled = canEdit && paper.status != "not_needed",
                                onCheckedChange = { on ->
                                    vm.setPaper(paper.id, buildJsonObject { put("status", if (on) "received" else null) }, onResult)
                                }
                            )
                        },
                        onClick = if (canEdit) ({ detail = paper }) else null
                    ) {
                        IconAction(AtIcons.EllipsisVertical, stringResource(S.string.papers_details), { detail = paper }, enabled = canEdit)
                    }
                }
            }
        )
        val missing = p.papers.filter { it.applies && it.isRequired && it.status == null }
        if (missing.isNotEmpty() && canEdit) {
            val names = missing.map { it.label() }
            AtButton(
                stringResource(S.string.papers_remind, missing.size),
                {
                    val at = LeadTime.at(Instant.now(), zone, 1, 10)
                    val note = "📄 " + names.joinToString(", ")
                    vm.scheduleNextCall(at.toString(), note) {}
                },
                Modifier.fillMaxWidth(),
                kind = ButtonKind.Tonal,
                icon = AtIcons.Phone,
                compact = true
            )
        }
    }

    rejecting?.let { f ->
        PaperRejectDialog(state.busy, onSend = { why ->
            vm.paperReview(f.id, false, why) {}
            rejecting = null
        }, onDismiss = { rejecting = null })
    }
    detail?.let { paper ->
        PaperSheet(lead.id, paper, zone, state.busy, onSave = { row ->
            vm.setPaper(paper.id, row) { r ->
                detail = null
                onResult(r)
            }
        }, onReturned = { returned -> vm.paperReturned(paper.id, returned) { detail = null } }, onDismiss = { detail = null })
    }
    if (folder) {
        FolderSheet(p.keptAt, state.busy, loadPlaces = { vm.paperPlaces() }, onSave = { place ->
            vm.paperFolder(place) { folder = false }
        }, onDismiss = { folder = false })
    }
    ready?.let { r ->
        val stage = lookups.stage(r.id)
        AlertDialog(
            onDismissRequest = { ready = null },
            title = { Text(stringResource(S.string.papers_all_in)) },
            text = {
                Text(
                    if (r.needsMore) {
                        stringResource(S.string.papers_ready_step_bar, localName(r.name, r.nameBn))
                    } else {
                        stringResource(S.string.papers_ready_ask, localName(r.name, r.nameBn))
                    }
                )
            },
            confirmButton = {
                if (!r.needsMore && stage != null) {
                    TextButton(onClick = {
                        ready = null
                        vm.move(stage, null, null) {}
                    }) { Text(stringResource(S.string.move_button)) }
                } else {
                    TextButton(onClick = { ready = null }) { Text(stringResource(S.string.common_ok)) }
                }
            },
            dismissButton = if (!r.needsMore && stage != null) {
                { TextButton(onClick = { ready = null }) { Text(stringResource(S.string.common_cancel)) } }
            } else {
                null
            }
        )
    }
}

@Composable
private fun paperLine(p: LeadPaper, zone: ZoneId): String? {
    val parts = buildList {
        if (!p.applies) add(stringResource(S.string.papers_not_for_course))
        when (p.status) {
            "received" -> {
                add(stringResource(if (p.copyType == "original") S.string.papers_original else S.string.papers_photocopy))
                if (p.copyType == "original") {
                    add(
                        if (p.returnedAt != null) {
                            stringResource(S.string.papers_returned_on, LeadTime.day(p.returnedAt, zone).orEmpty())
                        } else {
                            stringResource(S.string.papers_with_us)
                        }
                    )
                }
                p.keptAt?.let { add(it) }
            }
            "not_needed" -> add(stringResource(S.string.papers_s_not_needed))
            else -> p.description?.let { add(it) }
        }
        p.note?.let { add("“$it”") }
    }
    return parts.joinToString(" · ").ifEmpty { null }
}

/** Paper details: status, original or photocopy, kept elsewhere, note, handed back. */
@Composable
private fun PaperSheet(
    leadId: String,
    p: LeadPaper,
    zone: ZoneId,
    busy: Boolean,
    onSave: (kotlinx.serialization.json.JsonObject) -> Unit,
    onReturned: (Boolean) -> Unit,
    onDismiss: () -> Unit
) {
    var status by remember { mutableStateOf(p.status ?: "none") }
    var copy by remember { mutableStateOf(p.copyType ?: "photocopy") }
    var kept by remember { mutableStateOf(p.keptAt.orEmpty()) }
    var note by remember { mutableStateOf(p.note.orEmpty()) }
    AtSheet(
        title = p.label(),
        subtitle = p.description,
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy, onClick = {
                onSave(
                    buildJsonObject {
                        put("status", status.takeIf { it != "none" })
                        put("copy_type", copy)
                        put("kept_at", kept.trim().ifEmpty { null })
                        put("note", note.trim().ifEmpty { null })
                    }
                )
            }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        CapText(stringResource(S.string.papers_status))
        Segmented(
            listOf(
                "received" to stringResource(S.string.papers_s_received),
                "not_needed" to stringResource(S.string.papers_s_not_needed),
                "none" to stringResource(S.string.papers_s_none)
            ),
            selected = status,
            onSelect = { status = it }
        )
        if (status == "received") {
            CapText(stringResource(S.string.papers_copy))
            Segmented(
                listOf("original" to stringResource(S.string.papers_original), "photocopy" to stringResource(S.string.papers_photocopy)),
                selected = copy,
                onSelect = { copy = it }
            )
            OutlinedTextField(
                value = kept,
                onValueChange = { kept = it.take(120) },
                label = { Text(stringResource(S.string.papers_elsewhere)) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
        }
        OutlinedTextField(
            value = note,
            onValueChange = { note = it.take(500) },
            label = { Text(stringResource(S.string.move_note_optional)) },
            placeholder = {
                Text(stringResource(if (status == "not_needed") S.string.papers_note_hint_not_needed else S.string.papers_note_hint))
            },
            modifier = Modifier.fillMaxWidth()
        )
        VoiceNoteButton(leadId, "papers")
        if (p.status == "received" && p.copyType == "original") {
            AtCard(color = At.colors.surfaceMuted, border = null) {
                CapText(stringResource(S.string.papers_original))
                Text(
                    if (p.returnedAt != null) {
                        stringResource(S.string.papers_returned_by, LeadTime.day(p.returnedAt, zone).orEmpty(), p.returnedBy ?: "—")
                    } else {
                        stringResource(S.string.papers_with_us_long)
                    },
                    style = At.type.bodySmall
                )
                AtButton(
                    stringResource(if (p.returnedAt != null) S.string.papers_back_with_us else S.string.papers_hand_back),
                    { onReturned(p.returnedAt == null) },
                    Modifier.fillMaxWidth(),
                    kind = ButtonKind.Outline,
                    icon = AtIcons.Undo2,
                    enabled = !busy,
                    compact = true
                )
            }
        }
    }
}

/** Where the whole file is kept, with places used before. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun FolderSheet(
    current: String?,
    busy: Boolean,
    loadPlaces: suspend () -> List<String>,
    onSave: (String?) -> Unit,
    onDismiss: () -> Unit
) {
    var place by remember { mutableStateOf(current.orEmpty()) }
    var places by remember { mutableStateOf<List<String>>(emptyList()) }
    LaunchedEffect(Unit) { places = loadPlaces() }
    AtSheet(
        title = stringResource(S.string.papers_where),
        onDismiss = onDismiss,
        buttons = {
            if (current != null) {
                OutlinedButton(enabled = !busy, onClick = { onSave(null) }) { Text(stringResource(S.string.papers_remove_place)) }
            } else {
                OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            }
            Button(enabled = !busy && place.isNotBlank(), onClick = { onSave(place.trim()) }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        OutlinedTextField(
            value = place,
            onValueChange = { place = it.take(120) },
            placeholder = { Text(stringResource(S.string.papers_place_hint)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        if (places.isNotEmpty()) {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                CapText(stringResource(S.string.papers_used_before))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    places.forEach { pl -> FilterPill(pl, selected = place == pl, onClick = { place = pl }) }
                }
            }
        }
    }
}
