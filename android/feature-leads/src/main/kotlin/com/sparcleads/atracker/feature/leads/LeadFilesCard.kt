package com.sparcleads.atracker.feature.leads

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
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
import androidx.core.content.FileProvider
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.EffectiveRule
import com.sparcleads.atracker.core.model.LeadFile
import com.sparcleads.atracker.core.model.LeadFiles
import com.sparcleads.atracker.core.model.UploadPlan
import com.sparcleads.atracker.core.model.UploadRules
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.TextButton
import java.io.File
import java.time.ZoneId
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** What the last upload or action left to say: a string resource and its argument, and whether it went wrong. */
internal data class FilesNote(val res: Int, val arg: String = "", val bad: Boolean = false)

/**
 * The Files card on the lead page (§2.48, D252): the lead's files, newest first; tap opens one; "Add" asks which
 * paper the file is for, then takes a photo or picks files, shapes them to the upload rule and sends them.
 */
@Composable
internal fun LeadFilesCard(repo: LeadRepository, leadId: String, zone: ZoneId, onChanged: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var files by remember(leadId) { mutableStateOf<LeadFiles?>(null) }
    var rules by remember { mutableStateOf<UploadRules?>(null) }
    var tick by remember(leadId) { mutableIntStateOf(0) }
    var adding by remember { mutableStateOf(false) }
    var paperId by rememberSaveable(leadId) { mutableStateOf<String?>(null) }
    var progress by remember { mutableStateOf<Pair<Int, Int>?>(null) }
    var note by remember { mutableStateOf<FilesNote?>(null) }
    var removing by remember { mutableStateOf<LeadFile?>(null) }
    var cameraFile by remember { mutableStateOf<File?>(null) }
    LaunchedEffect(leadId, tick) {
        repo.leadFiles(leadId).onSuccess { files = it }
        if (rules == null) repo.uploadRules().onSuccess { rules = it }
    }
    // while the server shrinks a PDF, look again every few seconds (up to about five minutes)
    var looks by remember(leadId) { mutableIntStateOf(0) }
    val waiting = files?.files?.any { it.shrinking } == true
    LaunchedEffect(waiting, tick) {
        if (waiting && looks < 60) {
            delay(5000)
            looks++
            tick++
        }
    }

    fun send(uris: List<Pair<Uri, String?>>) {
        val folder = files?.folder ?: return
        val rule = (rules ?: UploadRules()).ruleFor(paperId)
        val paper = paperId
        scope.launch {
            var added = 0
            var last: FilesNote? = null
            uris.forEachIndexed { i, (uri, nameHint) ->
                progress = i + 1 to uris.size
                val outcome = runCatching {
                    val f = prepareFile(context, uri, rule, nameHint)
                    val path = repo.leadFileUpload(folder, f.bytes, f.extension, f.mime).getOrThrow()
                    val r = repo.leadFileAdd(leadId, paper, f.name, f.mime, f.bytes.size, f.width, f.height, path, f.originalBytes)
                        .getOrThrow()
                    when {
                        r.error != null -> FilesNote(errorText(r.error!!), r.limitKb?.toString().orEmpty(), bad = true)
                        r.over -> FilesNote(S.string.lfile_still_over, r.limitKb?.toString().orEmpty(), bad = true)
                        r.compressing -> FilesNote(S.string.lfile_shrinking_note).also { added++ }
                        else -> null.also { added++ }
                    }
                }.getOrElse { e ->
                    if (e is PrepError) {
                        FilesNote(errorText(e.key), e.limitKb?.toString().orEmpty(), bad = true)
                    } else {
                        FilesNote(S.string.lfile_failed, e.message.orEmpty(), bad = true)
                    }
                }
                if (outcome != null) last = outcome
            }
            progress = null
            note = last ?: FilesNote(S.string.lfile_added, added.toString())
            tick++
            if (added > 0) onChanged()
        }
    }

    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { ok ->
        val f = cameraFile
        if (ok && f != null) send(listOf(Uri.fromFile(f) to "photo-${System.currentTimeMillis() / 1000}.jpg"))
    }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
        if (uris.isNotEmpty()) send(uris.take(10).map { it to null })
    }

    val f = files ?: return
    LeadFilesBody(
        files = f,
        zone = zone,
        progress = progress,
        note = note,
        onAdd = {
            note = null
            adding = true
        },
        onOpen = { file ->
            scope.launch {
                repo.leadFileBytes(file.path).onSuccess { openFile(context, file, it) }
                    .onFailure { note = FilesNote(S.string.lfile_open_failed, it.message.orEmpty(), bad = true) }
            }
        },
        onDelete = { removing = it }
    )

    if (adding) {
        val r = rules ?: UploadRules()
        AtSheet(stringResource(S.string.lfile_add_title), onDismiss = { adding = false }) {
            AddFileBody(r, paperId, onPaper = { paperId = it }, onCamera = {
                adding = false
                val dir = File(context.cacheDir, "camera").apply { mkdirs() }
                dir.listFiles()?.forEach { it.delete() }
                val file = File(dir, "photo.jpg")
                cameraFile = file
                runCatching { camera.launch(FileProvider.getUriForFile(context, context.packageName + ".files", file)) }
                    .onFailure { note = FilesNote(S.string.lfile_no_camera, bad = true) }
            }, onPick = {
                adding = false
                picker.launch(mimeFilter(r.ruleFor(paperId)))
            })
        }
    }
    removing?.let { file ->
        AlertDialog(
            onDismissRequest = { removing = null },
            title = { Text(stringResource(S.string.lfile_delete_title)) },
            text = { Text(stringResource(S.string.lfile_delete_text, file.name)) },
            confirmButton = {
                TextButton(onClick = {
                    removing = null
                    scope.launch {
                        repo.leadFileDelete(file.id).onSuccess {
                            note = FilesNote(S.string.lfile_deleted, file.name)
                            tick++
                        }.onFailure { note = FilesNote(S.string.lfile_failed, it.message.orEmpty(), bad = true) }
                    }
                }) { Text(stringResource(S.string.lfile_delete), color = At.colors.danger.fg) }
            },
            dismissButton = { TextButton(onClick = { removing = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
}

private fun errorText(key: String) = when (key) {
    "only_image" -> S.string.lfile_err_only_image
    "only_pdf" -> S.string.lfile_err_only_pdf
    "pdf_too_big" -> S.string.lfile_err_pdf_big
    "bad_type" -> S.string.lfile_err_type
    else -> S.string.lfile_err_unreadable
}

private fun mimeFilter(rule: EffectiveRule): Array<String> = when (rule.accept) {
    "image" -> arrayOf("image/*")
    "pdf" -> arrayOf("application/pdf")
    else -> arrayOf("image/*", "application/pdf")
}

/** Saves the file in the shared documents folder and asks another app to show it. */
private suspend fun openFile(context: Context, file: LeadFile, bytes: ByteArray) {
    val out = withContext(Dispatchers.IO) {
        val dir = File(context.cacheDir, "documents").apply { mkdirs() }
        val safe = file.name.replace(Regex("[^\\p{L}\\p{N}._ -]"), "_").take(80).ifBlank { "file" }
        File(dir, safe).apply { writeBytes(bytes) }
    }
    val uri = FileProvider.getUriForFile(context, context.packageName + ".files", out)
    val view = Intent(Intent.ACTION_VIEW).apply {
        setDataAndType(uri, file.mime)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    runCatching { context.startActivity(Intent.createChooser(view, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
}

/** The card without loading, for screenshots. */
@Composable
internal fun LeadFilesBody(
    files: LeadFiles,
    zone: ZoneId,
    progress: Pair<Int, Int>?,
    note: FilesNote?,
    onAdd: () -> Unit,
    onOpen: (LeadFile) -> Unit,
    onDelete: (LeadFile) -> Unit
) {
    val c = At.colors
    AtCard {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(AtIcons.Paperclip, null, Modifier.size(20.dp), tint = c.textMuted)
                Text(stringResource(S.string.lfile_title), style = At.type.name, modifier = Modifier.weight(1f))
                if (files.files.isNotEmpty()) Pill(files.files.size.toString(), c.info)
            }
            if (files.files.isEmpty()) {
                Text(stringResource(S.string.lfile_none), style = At.type.bodySmall, color = c.textMuted)
            } else {
                RowGroup(
                    rows = files.files.map<LeadFile, @Composable () -> Unit> { file ->
                        {
                            ListLine(
                                title = file.name,
                                sub = fileLine(file, zone),
                                subColor = if (file.processState == "failed") c.warn.fg else c.textMuted,
                                leading = {
                                    Icon(
                                        if (file.isPdf) AtIcons.FileText else AtIcons.Image,
                                        null,
                                        Modifier.size(20.dp),
                                        tint = c.textMuted
                                    )
                                },
                                onClick = { onOpen(file) }
                            ) {
                                if (files.canEdit) IconAction(AtIcons.Trash2, stringResource(S.string.lfile_delete), { onDelete(file) })
                            }
                        }
                    }
                )
            }
            note?.let {
                Banner(
                    stringResource(it.res, it.arg),
                    if (it.bad) c.warn else c.ok,
                    icon = if (it.bad) AtIcons.TriangleAlert else AtIcons.CircleCheck
                )
            }
            if (progress != null) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                    Text(
                        stringResource(S.string.lfile_uploading, progress.first, progress.second),
                        style = At.type.bodySmall,
                        color = c.textMuted
                    )
                }
            } else if (files.canEdit) {
                AtButton(
                    stringResource(S.string.lfile_add),
                    onAdd,
                    Modifier.fillMaxWidth(),
                    kind = ButtonKind.Tonal,
                    icon = AtIcons.Plus,
                    compact = true
                )
            }
        }
    }
}

@Composable
private fun fileLine(file: LeadFile, zone: ZoneId): String = listOfNotNull(
    when {
        file.shrinking -> stringResource(S.string.lfile_shrinking)
        file.processState == "failed" -> stringResource(S.string.lfile_shrink_failed)
        else -> null
    },
    file.paper?.let { localName(it, file.paperBn) },
    UploadPlan.sizeText(file.sizeBytes),
    if (file.width != null && file.height != null) "${file.width}×${file.height}" else null,
    file.by,
    LeadTime.day(file.createdAt, zone)
).joinToString(" · ")

/** The add sheet's inside: which paper, its rule, then camera or files. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun AddFileBody(rules: UploadRules, paperId: String?, onPaper: (String?) -> Unit, onCamera: () -> Unit, onPick: () -> Unit) {
    val c = At.colors
    val rule = rules.ruleFor(paperId)
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        CapText(stringResource(S.string.lfile_for_paper))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            FilterPill(stringResource(S.string.lfile_other_file), selected = paperId == null, onClick = { onPaper(null) })
            rules.papers.forEach { p ->
                FilterPill(localName(p.name, p.nameBn), selected = paperId == p.id, onClick = { onPaper(p.id) })
            }
        }
        Text(ruleLine(rule), style = At.type.bodySmall, color = c.textMuted)
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            AtButton(
                stringResource(S.string.lfile_camera),
                onCamera,
                Modifier.weight(1f),
                kind = ButtonKind.Tonal,
                icon = AtIcons.Camera,
                enabled = rule.accept != "pdf"
            )
            AtButton(stringResource(S.string.lfile_pick), onPick, Modifier.weight(1f), icon = AtIcons.Paperclip)
        }
    }
}

@Composable
private fun ruleLine(rule: EffectiveRule): String {
    val picture = if (rule.width != null && rule.height != null) {
        stringResource(S.string.lfile_rule_exact, rule.width!!, rule.height!!, rule.imgMaxKb)
    } else {
        stringResource(S.string.lfile_rule_side, rule.maxSide, rule.imgMaxKb)
    }
    val pdf = stringResource(S.string.lfile_rule_pdf, rule.pdfMaxKb)
    return when (rule.accept) {
        "image" -> picture
        "pdf" -> pdf
        else -> "$picture · $pdf"
    }
}
