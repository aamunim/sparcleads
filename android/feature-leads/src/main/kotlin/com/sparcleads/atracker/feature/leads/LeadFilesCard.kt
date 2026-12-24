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
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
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
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.sparcleads.atracker.core.data.FileStore
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.FilePaper
import com.sparcleads.atracker.core.model.FilePlan
import com.sparcleads.atracker.core.model.LeadFile
import com.sparcleads.atracker.core.model.LeadFiles
import com.sparcleads.atracker.core.model.WaitingFile
import com.sparcleads.atracker.core.model.waitingFor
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
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** What the last action left to say: a string resource and its argument, and whether it went wrong. */
internal data class FilesNote(val res: Int, val arg: String = "", val bad: Boolean = false)

private const val FIRST = 4
private const val AT_ONCE = 10
private const val LOOKS = 5
private const val LOOK_MS = 6000L

/**
 * The Files card on the lead page (§2.45, D372): only when the institution's Google Drive is connected. Tap opens a
 * file; "Add" asks which paper it is, then takes a photo or picks files. [scope] outlives the card, so preparing goes on; sending is done by [FileStore].
 */
@Composable
internal fun LeadFilesCard(repo: LeadRepository, scope: CoroutineScope, leadId: String, zone: ZoneId, onChanged: () -> Unit) {
    val context = LocalContext.current
    val store = remember { FileStore.get(context) }
    var files by remember(leadId) { mutableStateOf<LeadFiles?>(null) }
    var tick by remember(leadId) { mutableIntStateOf(0) }
    var adding by remember { mutableStateOf(false) }
    // the camera opens over the app, so these have to survive the app being closed behind it
    var paperId by rememberSaveable(leadId) { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf<FilesNote?>(null) }
    var note by remember { mutableStateOf<FilesNote?>(null) }
    var removing by remember { mutableStateOf<LeadFile?>(null) }
    var dropping by remember { mutableStateOf<WaitingFile?>(null) }
    LaunchedEffect(leadId, tick) {
        repo.leadFiles(leadId).onSuccess { files = it }
        // a new file is in Drive within seconds: look again while one is on its way
        var left = LOOKS
        while (left-- > 0 && files?.let { f -> f.drive == "ready" && f.files.any { it.state == "waiting" } } == true) {
            delay(LOOK_MS)
            repo.leadFiles(leadId).onSuccess { files = it }
        }
    }

    // files that wait on the phone, and the ones the server just took (D375)
    val waiting by store.waiting.collectAsState()
    val current by store.current.collectAsState()
    val sent by store.sent.collectAsState()
    val seen = remember(leadId) { store.sent.value.count }
    LaunchedEffect(leadId, sent.count) {
        if (sent.count == seen || sent.leadId != leadId) return@LaunchedEffect
        note = if (sent.paperTicked) FilesNote(S.string.lfile_ticked) else null
        tick++
        if (sent.paperTicked) onChanged()
    }

    /** Copies what was picked into the queue right away: Android lets the app read it only for now. */
    fun keep(uris: List<Pair<Uri, String?>>) {
        val folder = files?.folder ?: "" // the server gives it again below when the card was closed in between
        val paper = paperId
        val known = files?.papers
        note = null
        scope.launch {
            var kept = 0
            var bad: FilesNote? = null
            val again = if (folder.isEmpty()) repo.leadFiles(leadId).getOrNull() else null
            val to = folder.ifEmpty { again?.folder.orEmpty() }
            val rule = (known ?: again?.papers).orEmpty().firstOrNull { it.id == paper }?.rule
            uris.forEachIndexed { i, (uri, hint) ->
                busy = FilesNote(S.string.lfile_preparing, "${i + 1}/${uris.size}")
                runCatching {
                    check(to.isNotEmpty())
                    val ready = prepareFile(context, uri, hint, rule)
                    withContext(Dispatchers.IO) { store.add(leadId, to, ready.toUpload(), paper) }
                    if (ready.tooBig) bad = FilesNote(S.string.lfile_still_big, FilePlan.sizeText(ready.bytes.size.toLong()))
                }.onSuccess { kept++ }.onFailure { e ->
                    bad = FilesNote(if (e is PrepError) prepText(e.key) else S.string.lfile_not_kept, bad = true)
                }
            }
            File(context.cacheDir, CAMERA).listFiles()?.forEach { it.delete() }
            busy = null
            note = bad ?: FilesNote(S.string.lfile_queued, kept.toString())
            if (kept > 0) store.wakeUp()
        }
    }

    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { ok ->
        val f = File(File(context.cacheDir, CAMERA), PHOTO)
        if (ok && f.length() > 0) keep(listOf(Uri.fromFile(f) to PHOTO))
    }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { uris ->
        if (uris.isNotEmpty()) keep(uris.take(AT_ONCE).map { it to null })
    }

    val here = waitingFor(waiting, files?.files.orEmpty(), leadId)
    // without internet the list is not known, but what waits on the phone is
    val f = files?.takeIf { it.on } ?: if (files == null && here.isNotEmpty()) LeadFiles(on = true) else return
    LeadFilesBody(
        files = f,
        zone = zone,
        busy = busy,
        note = note,
        onAdd = {
            note = null
            adding = true
        },
        onOpen = { file ->
            note = null
            busy = FilesNote(S.string.lfile_opening)
            scope.launch {
                val got = repo.leadFileBytes(file.id)
                busy = null
                got.onSuccess {
                    if (!openFile(context, file.id, file.name, file.mime, it)) {
                        note =
                            FilesNote(S.string.lfile_no_app, bad = true)
                    }
                }
                    .onFailure { note = FilesNote(S.string.lfile_open_failed, it.message.orEmpty(), bad = true) }
            }
        },
        onDelete = { removing = it },
        onZip = {
            note = null
            scope.launch {
                runCatching { zip(context, repo, leadId) { i, n -> busy = FilesNote(S.string.lfile_zipping, "$i/$n") } }
                    .onSuccess { share(context, it) }
                    .onFailure { note = FilesNote(S.string.lfile_zip_failed, it.message.orEmpty(), bad = true) }
                busy = null
            }
        },
        waiting = here,
        current = current,
        onOpenWaiting = { w ->
            note = null
            scope.launch {
                val bytes = withContext(Dispatchers.IO) { store.bytes(w.id) }
                if (bytes == null || !openFile(context, w.id, w.name, w.mime, bytes)) note = FilesNote(S.string.lfile_no_app, bad = true)
            }
        },
        onDropWaiting = { dropping = it },
        onAgain = { store.again(it.id) }
    )
    dropping?.let { w ->
        AtSheet(
            stringResource(S.string.lfile_delete_title),
            onDismiss = { dropping = null },
            buttons = {
                AtButton(
                    stringResource(S.string.lfile_delete),
                    {
                        dropping = null
                        // too late when it is going up at this moment
                        if (store.current.value != w.id) store.remove(w.id)
                    },
                    Modifier.fillMaxWidth(),
                    kind = ButtonKind.Danger
                )
            }
        ) {
            Text(stringResource(S.string.lfile_delete_waiting, w.name), style = At.type.body, color = At.colors.text)
        }
    }

    if (adding) {
        AtSheet(stringResource(S.string.lfile_add), onDismiss = { adding = false }) {
            AddFileBody(f.papers, paperId, onPaper = { paperId = it }, onCamera = {
                adding = false
                val dir = File(context.cacheDir, CAMERA).apply { mkdirs() }
                dir.listFiles()?.forEach { it.delete() }
                runCatching {
                    camera.launch(FileProvider.getUriForFile(context, context.packageName + ".files", File(dir, PHOTO)))
                }.onFailure { note = FilesNote(S.string.lfile_no_camera, bad = true) }
            }, onPick = {
                adding = false
                picker.launch(
                    when (f.papers.firstOrNull { it.id == paperId }?.rule?.accept) {
                        "image" -> arrayOf("image/*")
                        "pdf" -> arrayOf("application/pdf")
                        else -> arrayOf("image/*", "application/pdf", "audio/*")
                    }
                )
            })
        }
    }
    removing?.let { file ->
        AtSheet(
            stringResource(S.string.lfile_delete_title),
            onDismiss = { removing = null },
            buttons = {
                AtButton(
                    stringResource(S.string.lfile_delete),
                    {
                        removing = null
                        scope.launch {
                            repo.leadFileDelete(file.id).onSuccess {
                                note = FilesNote(S.string.lfile_deleted, file.name)
                                tick++
                            }.onFailure { note = FilesNote(S.string.lfile_failed, it.message.orEmpty(), bad = true) }
                        }
                    },
                    Modifier.fillMaxWidth(),
                    kind = ButtonKind.Danger
                )
            }
        ) {
            Text(stringResource(S.string.lfile_delete_text, file.name), style = At.type.body, color = At.colors.text)
        }
    }
}

private const val CAMERA = "camera"
private const val PHOTO = "photo.jpg"

private fun PreparedFile.toUpload() = LeadRepository.FileUpload(name, mime, extension, bytes)

private fun prepText(key: String) = when (key) {
    "type" -> S.string.lfile_err_type
    "big" -> S.string.lfile_err_big
    "only_image" -> S.string.lfile_err_only_image
    "only_pdf" -> S.string.lfile_err_only_pdf
    "pdf_big" -> S.string.lfile_err_pdf_big
    else -> S.string.lfile_err_unreadable
}

/** Shows the file in another app; false when no app can. Only the newest one stays on the phone. */
private suspend fun openFile(context: Context, id: String, name: String, mime: String, bytes: ByteArray): Boolean {
    val out = withContext(Dispatchers.IO) {
        val dir = File(context.cacheDir, "documents").apply { mkdirs() }
        dir.listFiles()?.forEach { it.delete() }
        val ext = FilePlan.extension(name).let { if (it.isEmpty()) "" else ".$it" }
        File(dir, id + ext).apply { writeBytes(bytes) }
    }
    val uri = FileProvider.getUriForFile(context, context.packageName + ".files", out)
    val view = Intent(Intent.ACTION_VIEW).setDataAndType(uri, mime)
        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
    return runCatching { context.startActivity(view) }.isSuccess
}

/** One ZIP of everything on this lead that the person may open; made on the phone, file by file. */
private suspend fun zip(context: Context, repo: LeadRepository, leadId: String, onStep: (Int, Int) -> Unit): File {
    val all = repo.leadFilesZip(leadId).getOrThrow()
    val names = FilePlan.zipNames(all.files)
    val dir = File(context.cacheDir, "exports").apply { mkdirs() }
    dir.listFiles()?.forEach { it.delete() }
    val out = File(dir, all.name.trim().ifBlank { "files" } + ".zip")
    withContext(Dispatchers.IO) {
        ZipOutputStream(out.outputStream().buffered()).use { z ->
            all.files.forEachIndexed { i, item ->
                withContext(Dispatchers.Main) { onStep(i + 1, all.files.size) }
                val path = item.path
                val bytes = (if (path != null) repo.voiceFile(path) else repo.leadFileBytes(item.id)).getOrThrow()
                z.putNextEntry(ZipEntry(names[i]))
                z.write(bytes)
                z.closeEntry()
            }
        }
    }
    return out
}

private fun share(context: Context, file: File) {
    val uri = FileProvider.getUriForFile(context, context.packageName + ".files", file)
    val send = Intent(Intent.ACTION_SEND).apply {
        type = "application/zip"
        putExtra(Intent.EXTRA_STREAM, uri)
        putExtra(Intent.EXTRA_SUBJECT, file.name)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    context.startActivity(Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}

/** The card without loading, for screenshots. */
@Composable
internal fun LeadFilesBody(
    files: LeadFiles,
    zone: ZoneId,
    busy: FilesNote?,
    note: FilesNote?,
    onAdd: () -> Unit,
    onOpen: (LeadFile) -> Unit,
    onDelete: (LeadFile) -> Unit,
    onZip: () -> Unit,
    waiting: List<WaitingFile> = emptyList(),
    current: String? = null,
    onOpenWaiting: (WaitingFile) -> Unit = {},
    onDropWaiting: (WaitingFile) -> Unit = {},
    onAgain: (WaitingFile) -> Unit = {}
) {
    val c = At.colors
    var all by remember { mutableStateOf(false) }
    AtCard {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(AtIcons.Paperclip, null, Modifier.size(20.dp), tint = c.textMuted)
                Text(stringResource(S.string.lfile_title), style = At.type.name, modifier = Modifier.weight(1f))
                if (files.files.size > 1 && busy == null) IconAction(AtIcons.Download, stringResource(S.string.lfile_zip), onZip)
                if (files.files.isNotEmpty()) Pill(files.files.size.toString(), c.info)
            }
            if (files.drive == "broken") Banner(stringResource(S.string.lfile_drive_broken), c.danger, icon = AtIcons.TriangleAlert)
            if (files.drive == "full") Banner(stringResource(S.string.lfile_drive_full), c.warn, icon = AtIcons.TriangleAlert)
            if (waiting.isNotEmpty()) {
                RowGroup(
                    rows = waiting.map<WaitingFile, @Composable () -> Unit> { w ->
                        { WaitingRow(w, files, w.id == current, { onOpenWaiting(w) }, { onDropWaiting(w) }, { onAgain(w) }) }
                    }
                )
            }
            if (files.files.isEmpty() && waiting.isNotEmpty()) {
                // what waits says enough
            } else if (files.files.isEmpty()) {
                Text(stringResource(S.string.lfile_none), style = At.type.bodySmall, color = c.textMuted)
            } else {
                val shown = if (all) files.files else files.files.take(FIRST)
                RowGroup(
                    rows = shown.map<LeadFile, @Composable () -> Unit> { file ->
                        { FileRow(file, zone, onOpen = { onOpen(file) }, onDelete = { onDelete(file) }) }
                    }
                )
                if (!all && files.files.size > FIRST) {
                    TextButton(onClick = { all = true }) { Text(stringResource(S.string.lfile_more, files.files.size - FIRST)) }
                }
            }
            note?.let {
                Banner(
                    stringResource(it.res, it.arg),
                    if (it.bad) c.warn else c.ok,
                    icon = if (it.bad) AtIcons.TriangleAlert else AtIcons.CircleCheck
                )
            }
            if (busy != null) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                    Text(stringResource(busy.res, busy.arg), style = At.type.bodySmall, color = c.textMuted)
                }
            } else if (files.canAdd) {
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
private fun FileRow(file: LeadFile, zone: ZoneId, onOpen: () -> Unit, onDelete: () -> Unit) {
    val state = when (file.state) {
        "waiting" -> stringResource(S.string.lfile_waiting)
        "failed" -> stringResource(S.string.lfile_stuck)
        "elsewhere" -> stringResource(S.string.lfile_elsewhere)
        else -> null
    }
    ListLine(
        title = file.paper?.let { localName(it, file.paperBn) } ?: file.name,
        sub = listOfNotNull(state, FilePlan.sizeText(file.sizeBytes), LeadTime.day(file.at, zone), file.by).joinToString(" · "),
        leading = {
            Icon(
                when {
                    file.mime.startsWith("image/") -> AtIcons.Image
                    file.mime.startsWith("audio/") -> AtIcons.Mic
                    else -> AtIcons.FileText
                },
                null,
                Modifier.size(20.dp),
                tint = if (file.state == "failed") At.colors.danger.fg else At.colors.textMuted
            )
        },
        onClick = if (file.state == "elsewhere") null else onOpen
    ) {
        if (file.canDelete) IconAction(AtIcons.Trash2, stringResource(S.string.lfile_delete), onDelete)
    }
}

/** A file that is still on this phone: going up, waiting for the internet, or refused with the reason. */
@Composable
private fun WaitingRow(w: WaitingFile, files: LeadFiles, sending: Boolean, onOpen: () -> Unit, onDrop: () -> Unit, onAgain: () -> Unit) {
    val paper = files.papers.firstOrNull { it.id == w.paperId }
    val refused = w.error
    val state = when {
        refused != null -> stringResource(S.string.lfile_refused, refused)
        sending -> stringResource(S.string.lfile_sending)
        else -> stringResource(S.string.lfile_queue_wait)
    }
    ListLine(
        title = paper?.let { localName(it.name, it.nameBn) } ?: w.name,
        sub = "$state · ${FilePlan.sizeText(w.sizeBytes)}",
        leading = {
            if (sending) {
                CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
            } else {
                Icon(
                    if (refused != null) AtIcons.TriangleAlert else AtIcons.Clock,
                    null,
                    Modifier.size(20.dp),
                    tint = if (refused != null) At.colors.danger.fg else At.colors.warn.fg
                )
            }
        },
        onClick = onOpen
    ) {
        if (refused != null) IconAction(AtIcons.RotateCcw, stringResource(S.string.voice_again), onAgain)
        if (!sending) IconAction(AtIcons.Trash2, stringResource(S.string.lfile_delete), onDrop)
    }
}

/** The add sheet's inside: which paper it is, then camera or files. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun AddFileBody(papers: List<FilePaper>, paperId: String?, onPaper: (String?) -> Unit, onCamera: () -> Unit, onPick: () -> Unit) {
    val rule = papers.firstOrNull { it.id == paperId }?.rule
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (papers.isNotEmpty()) {
            CapText(stringResource(S.string.lfile_for_paper))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                papers.forEach { p ->
                    val name = localName(p.name, p.nameBn)
                    FilterPill(if (p.hasFile) "$name ✓" else name, selected = paperId == p.id, onClick = { onPaper(p.id) })
                }
                FilterPill(stringResource(S.string.lfile_other_file), selected = paperId == null, onClick = { onPaper(null) })
            }
            rule?.let { r ->
                val said = listOfNotNull(
                    when (r.accept) {
                        "image" -> stringResource(S.string.rp_accept_image)
                        "pdf" -> stringResource(S.string.rp_accept_pdf)
                        else -> null
                    },
                    r.size?.let { (w, h) -> stringResource(S.string.lfile_rule_size, "$w×$h") },
                    r.imgKb?.let { stringResource(S.string.lfile_rule_img, it.toString()) },
                    r.pdfKb?.let { stringResource(S.string.lfile_rule_pdf, it.toString()) }
                )
                Text(said.joinToString(" · "), style = At.type.bodySmall, color = At.colors.textMuted)
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            AtButton(stringResource(S.string.lfile_camera), onCamera, Modifier.weight(1f), kind = ButtonKind.Tonal, icon = AtIcons.Camera)
            AtButton(stringResource(S.string.lfile_pick), onPick, Modifier.weight(1f), icon = AtIcons.Paperclip)
        }
        Text(stringResource(S.string.lfile_add_hint), style = At.type.bodySmall, color = At.colors.textMuted)
    }
}
