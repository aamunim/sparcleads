package com.sparcleads.atracker.feature.leads

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.LeadPaper
import com.sparcleads.atracker.core.model.PaperFile
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.TextButton
import java.io.File
import java.time.ZoneId

// Papers the applicant sent from the self-service page (§6.4.5, D316): open one, accept it or send it back.

/** The files to check first, each with its buttons; under them the ones already checked. */
@Composable
internal fun PaperFilesBlock(
    papers: List<LeadPaper>,
    zone: ZoneId,
    canEdit: Boolean,
    onOpen: (PaperFile) -> Unit,
    onAccept: (PaperFile) -> Unit,
    onReject: (PaperFile) -> Unit
) {
    val c = At.colors
    val all = papers.flatMap { p -> p.files.map { p to it } }
    if (all.isEmpty()) return
    val (waiting, checked) = all.partition { it.second.isWaiting }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        CapText(stringResource(S.string.pf_title))
        if (waiting.isNotEmpty()) {
            RowGroup(
                rows = waiting.map<Pair<LeadPaper, PaperFile>, @Composable () -> Unit> { (paper, f) ->
                    {
                        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            FileLine(paper, f, zone, c.warn.fg) { onOpen(f) }
                            if (canEdit) {
                                Row(
                                    Modifier.padding(start = 12.dp, end = 12.dp, bottom = 10.dp),
                                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    AtButton(
                                        stringResource(S.string.pf_accept),
                                        { onAccept(f) },
                                        Modifier.weight(1f),
                                        kind = ButtonKind.Tonal,
                                        icon = AtIcons.Check,
                                        compact = true
                                    )
                                    AtButton(
                                        stringResource(S.string.pf_send_back),
                                        { onReject(f) },
                                        Modifier.weight(1f),
                                        kind = ButtonKind.Outline,
                                        icon = AtIcons.Undo2,
                                        compact = true
                                    )
                                }
                            }
                        }
                    }
                }
            )
        }
        if (checked.isNotEmpty()) {
            RowGroup(
                rows = checked.map<Pair<LeadPaper, PaperFile>, @Composable () -> Unit> { (paper, f) ->
                    { FileLine(paper, f, zone, if (f.status == "accepted") c.ok.fg else c.danger.fg) { onOpen(f) } }
                }
            )
        }
    }
}

@Composable
private fun FileLine(paper: LeadPaper, f: PaperFile, zone: ZoneId, tone: androidx.compose.ui.graphics.Color, onOpen: () -> Unit) {
    val state = when (f.status) {
        "accepted" -> stringResource(S.string.pf_accepted)
        "rejected" -> stringResource(S.string.pf_sent_back, f.reason.orEmpty())
        else -> stringResource(S.string.pf_waiting)
    }
    ListLine(
        title = localName(paper.name, paper.nameBn),
        sub = listOfNotNull(state, LeadTime.dayTime(f.at, zone), f.name).joinToString(" · "),
        leading = { Icon(if (f.isPdf) AtIcons.FileText else AtIcons.Eye, null, Modifier.size(20.dp), tint = tone) },
        onClick = onOpen
    )
}

/** Why a paper goes back; the applicant reads it on the page. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun PaperRejectDialog(busy: Boolean, onSend: (String) -> Unit, onDismiss: () -> Unit) {
    var why by remember { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(S.string.pf_why)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf(S.string.pf_r_unclear, S.string.pf_r_wrong, S.string.pf_r_pages).forEach { r ->
                        val text = stringResource(r)
                        FilterPill(text, selected = why == text, onClick = { why = text })
                    }
                }
                OutlinedTextField(
                    value = why,
                    onValueChange = { why = it.take(200) },
                    label = { Text(stringResource(S.string.pf_why_hint)) },
                    modifier = Modifier.fillMaxWidth()
                )
            }
        },
        confirmButton = {
            TextButton(enabled = !busy && why.isNotBlank(), onClick = {
                onSend(why.trim())
            }) { Text(stringResource(S.string.pf_send_back)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) } }
    )
}

/** Opens a downloaded paper in the phone's viewer; false when no app can show it. Only the newest one stays in the cache. */
internal fun openPaper(context: Context, f: PaperFile, bytes: ByteArray): Boolean {
    val dir = File(context.cacheDir, "documents").apply { mkdirs() }
    dir.listFiles()?.forEach { it.delete() }
    val file = File(dir, f.id + "." + f.extension).apply { writeBytes(bytes) }
    val uri = FileProvider.getUriForFile(context, context.packageName + ".files", file)
    val view = Intent(Intent.ACTION_VIEW).setDataAndType(uri, f.mime)
        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
    return try {
        context.startActivity(view)
        true
    } catch (_: ActivityNotFoundException) {
        false
    }
}
