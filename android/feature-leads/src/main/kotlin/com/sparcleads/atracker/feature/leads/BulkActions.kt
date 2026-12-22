package com.sparcleads.atracker.feature.leads

import android.content.Context
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.BulkResult
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.TagItem
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.TextButton
import java.time.ZoneId
import kotlinx.coroutines.launch

/** "Saved for N leads." / "Saved for X of N. Y could not be changed (no permission)." (§2.4.11) */
internal fun bulkMessage(context: Context, r: BulkResult): String {
    val err = r.error
    return when {
        r.done == 0 && err != null -> err
        r.skipped == 0 && r.done == 1 -> context.getString(S.string.bulk_saved_one)
        r.skipped == 0 -> context.getString(S.string.bulk_saved_n, r.done)
        else -> context.getString(S.string.bulk_saved_some, r.done, r.done + r.skipped, r.skipped)
    }
}

/** Updates go in chunks of 200 ids; the answers are added up. */
private suspend fun chunked(ids: List<String>, call: suspend (List<String>) -> Result<BulkResult>): Result<BulkResult> {
    var done = 0
    var skipped = 0
    var error: String? = null
    for (part in ids.chunked(200)) {
        val r = call(part).getOrElse { return Result.failure(it) }
        done += r.done
        skipped += r.skipped
        error = error ?: r.error
    }
    return Result.success(BulkResult(done, skipped, error))
}

private enum class BulkDialog { RATING, NOTE, TAGS, STAGE, DELETE }

/**
 * The action bar of marked leads (§2.4.11): Rating, Note, Tags, Stage, Give to, Share (≤50) and
 * Delete. [onDone] gets the message to show; the list refreshes and the marks clear.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun BulkBar(
    repo: LeadRepository,
    ids: List<String>,
    lookups: Lookups,
    zone: ZoneId,
    prefsKey: String,
    canDelete: Boolean,
    onGive: (() -> Unit)?,
    onSms: (() -> Unit)? = null,
    onEmail: (() -> Unit)? = null,
    onDone: (String) -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var dialog by remember { mutableStateOf<BulkDialog?>(null) }
    var sharing by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    fun go(call: suspend (List<String>) -> Result<BulkResult>) {
        busy = true
        error = null
        scope.launch {
            chunked(ids, call).onSuccess {
                dialog = null
                onDone(bulkMessage(context, it))
            }.onFailure { error = it.message }
            busy = false
        }
    }

    when (dialog) {
        BulkDialog.RATING -> AlertDialog(
            onDismissRequest = { dialog = null },
            title = { Text(stringResource(S.string.bulk_rating)) },
            text = {
                Column {
                    listOf("hot", "warm", "cold").forEach { r ->
                        TextButton(enabled = !busy, onClick = { go { repo.bulkRating(it, r) } }) {
                            Text(stringResource(ratingText(r)))
                        }
                    }
                    TextButton(enabled = !busy, onClick = { go { repo.bulkRating(it, null) } }) {
                        Text(stringResource(S.string.bulk_rating_none))
                    }
                    error?.let { Text(it, color = At.colors.danger.fg) }
                }
            },
            confirmButton = { TextButton(onClick = { dialog = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
        BulkDialog.NOTE -> {
            var text by remember { mutableStateOf("") }
            AtSheet(
                title = stringResource(S.string.bulk_note),
                onDismiss = { dialog = null },
                buttons = {
                    OutlinedButton(onClick = { dialog = null }) { Text(stringResource(S.string.common_cancel)) }
                    Button(enabled = !busy && text.isNotBlank(), onClick = { go { repo.bulkNote(it, text.trim()) } }) {
                        Text(stringResource(S.string.bulk_note_save))
                    }
                }
            ) {
                Column {
                    OutlinedTextField(text, { text = it.take(2000) }, modifier = Modifier.fillMaxWidth().heightIn(min = 120.dp))
                    Text(stringResource(S.string.bulk_note_hint), style = MaterialTheme.typography.bodySmall)
                    error?.let { Text(it, color = At.colors.danger.fg) }
                }
            }
        }
        BulkDialog.TAGS -> {
            var tags by remember { mutableStateOf<List<TagItem>?>(null) }
            // each tap: nothing → + (add) → − (remove) → nothing
            var marks by remember { mutableStateOf(mapOf<String, Int>()) }
            LaunchedEffect(Unit) { repo.tags().onSuccess { list -> tags = list.filter { it.isActive } }.onFailure { error = it.message } }
            AtSheet(
                title = stringResource(S.string.bulk_tags),
                onDismiss = { dialog = null },
                buttons = {
                    OutlinedButton(onClick = { dialog = null }) { Text(stringResource(S.string.common_cancel)) }
                    Button(enabled = !busy && marks.values.any { it != 0 }, onClick = {
                        val add = marks.filterValues { it == 1 }.keys.toList()
                        val remove = marks.filterValues { it == 2 }.keys.toList()
                        go { repo.bulkTags(it, add, remove) }
                    }) { Text(stringResource(S.string.bulk_tags_save)) }
                }
            ) {
                Text(stringResource(S.string.bulk_tags_hint), style = MaterialTheme.typography.bodySmall)
                val list = tags
                if (list != null && list.isEmpty()) Text(stringResource(S.string.bulk_tags_none))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    list.orEmpty().forEach { t ->
                        val m = marks[t.id] ?: 0
                        FilterChip(selected = m != 0, onClick = { marks = marks + (t.id to (m + 1) % 3) }, label = {
                            Text(
                                when (m) {
                                    1 -> "+ "
                                    2 -> "− "
                                    else -> ""
                                } + t.name
                            )
                        })
                    }
                }
                error?.let { Text(it, color = At.colors.danger.fg) }
            }
        }
        BulkDialog.STAGE -> AlertDialog(
            onDismissRequest = { dialog = null },
            title = { Text(stringResource(S.string.bulk_stage)) },
            text = {
                Column(Modifier.verticalScroll(rememberScrollState())) {
                    lookups.stages.filter { it.isOpen && it.isActive }.sortedBy { it.sortOrder }.forEach { s ->
                        TextButton(enabled = !busy, onClick = { go { repo.bulkStage(it, s.id) } }) { Text(s.displayName()) }
                    }
                    Text(stringResource(S.string.bulk_stage_hint), style = MaterialTheme.typography.bodySmall)
                    error?.let { Text(it, color = At.colors.danger.fg) }
                }
            },
            confirmButton = { TextButton(onClick = { dialog = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
        BulkDialog.DELETE -> AlertDialog(
            onDismissRequest = { dialog = null },
            text = { Text(stringResource(S.string.bulk_delete_confirm, ids.size)) },
            confirmButton = {
                TextButton(enabled = !busy, onClick = {
                    busy = true
                    scope.launch {
                        var n = 0
                        var failed: String? = null
                        for (part in ids.chunked(200)) {
                            repo.delete(part, restore = false).onSuccess { n += it }.onFailure { failed = it.message }
                        }
                        busy = false
                        dialog = null
                        onDone(failed ?: context.getString(S.string.bulk_deleted, n))
                    }
                }) { Text(stringResource(S.string.bulk_delete)) }
            },
            dismissButton = { TextButton(onClick = { dialog = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
        null -> {}
    }
    if (sharing) {
        ShareLeadsSheet(repo, ids, "", zone, prefsKey, onDismiss = { sharing = false }, onDone = { msg ->
            sharing = false
            onDone(msg)
        })
    }

    BulkTiles(
        onRating = { dialog = BulkDialog.RATING },
        onNote = { dialog = BulkDialog.NOTE },
        onTags = { dialog = BulkDialog.TAGS },
        onStage = { dialog = BulkDialog.STAGE },
        onGive = onGive,
        onSms = onSms,
        onEmail = onEmail,
        onShare = { if (ids.size > 50) onDone(context.getString(S.string.bulk_share_max)) else sharing = true },
        onDelete = if (canDelete) {
            { dialog = BulkDialog.DELETE }
        } else {
            null
        }
    )
}

/** The bulk bar (D279): icon tiles in one scrolling row, like the long-press sheet. */
@Composable
internal fun BulkTiles(
    onRating: () -> Unit,
    onNote: () -> Unit,
    onTags: () -> Unit,
    onStage: () -> Unit,
    onGive: (() -> Unit)?,
    onSms: (() -> Unit)?,
    onEmail: (() -> Unit)? = null,
    onShare: () -> Unit,
    onDelete: (() -> Unit)?
) {
    val c = At.colors
    Surface(color = c.surface, modifier = Modifier.fillMaxWidth()) {
        Column {
            HorizontalDivider(color = c.outline)
            Row(
                Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 8.dp, vertical = 4.dp),
                horizontalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                val w = 76.dp
                ActionTile(AtIcons.Flame, stringResource(S.string.bulk_rating), c.warn, onRating, width = w)
                ActionTile(AtIcons.FileText, stringResource(S.string.bulk_note), c.info, onNote, width = w)
                ActionTile(AtIcons.Tag, stringResource(S.string.bulk_tags), c.sky, onTags, width = w)
                ActionTile(AtIcons.Layers, stringResource(S.string.bulk_stage), c.info, onStage, width = w)
                onGive?.let { ActionTile(AtIcons.Handshake, stringResource(S.string.la_give), c.ai, it, width = w) }
                onSms?.let { ActionTile(AtIcons.MessageSquare, stringResource(S.string.smsc_bulk), c.sky, it, width = w) }
                onEmail?.let { ActionTile(AtIcons.Mail, stringResource(S.string.emc_bulk), c.teal, it, width = w) }
                ActionTile(AtIcons.Share2, stringResource(S.string.share_button), c.ok, onShare, width = w)
                onDelete?.let { ActionTile(AtIcons.Trash2, stringResource(S.string.bulk_delete), c.danger, it, width = w) }
            }
        }
    }
}
