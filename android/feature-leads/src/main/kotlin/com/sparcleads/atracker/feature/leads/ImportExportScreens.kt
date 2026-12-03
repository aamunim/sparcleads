package com.sparcleads.atracker.feature.leads

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Checkbox
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.Csv
import com.sparcleads.atracker.core.model.HandoverPerson
import com.sparcleads.atracker.core.model.ImportBatch
import com.sparcleads.atracker.core.model.ImportError
import com.sparcleads.atracker.core.model.ImportField
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.ui.BackButton
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.TextButton
import java.io.File
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** Rows sent per `import_leads` call (the server takes at most 200). */
private const val CHUNK = 200

/** The most rows one file may have; bigger lists are split by the user (D110). */
private const val MAX_ROWS = 5000

/** The export columns, in `export_leads` order; English so the file imports back as is. */
internal val EXPORT_HEADER = listOf(
    "Name", "Phone", "WhatsApp number", "WhatsApp username", "Alt phone", "Email", "Area",
    "Guardian name", "Guardian phone", "Guardian relation", "Course", "Stage", "Rating", "Source",
    "Campaign", "Referred by", "Lead type", "Tags", "Assigned to", "Created", "Created by",
    "Next follow-up", "Last contacted", "Campus visit", "Score", "Notes"
)

/** A button that opens a menu of [options]; [selected] null shows [none]. */
@Composable
internal fun <T> ChoiceButton(label: String, options: List<Pair<T, String>>, selected: T?, none: String?, onPick: (T?) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        OutlinedButton(onClick = { open = true }) {
            Text(label + ": " + (options.firstOrNull { it.first == selected }?.second ?: none ?: "—"))
        }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            if (none != null) {
                DropdownMenuItem(text = { Text(none) }, onClick = {
                    open = false
                    onPick(null)
                })
            }
            options.forEach { (value, text) ->
                DropdownMenuItem(text = { Text(text) }, onClick = {
                    open = false
                    onPick(value)
                })
            }
        }
    }
}

@Composable
private fun fieldLabel(f: ImportField): String = stringResource(
    when (f) {
        ImportField.NAME -> S.string.imp_f_name
        ImportField.PHONE -> S.string.imp_f_phone
        ImportField.WHATSAPP_NUMBER -> S.string.imp_f_wa_number
        ImportField.WHATSAPP_USERNAME -> S.string.imp_f_wa_username
        ImportField.ALT_PHONE -> S.string.imp_f_alt_phone
        ImportField.EMAIL -> S.string.imp_f_email
        ImportField.AREA -> S.string.imp_f_area
        ImportField.GUARDIAN_NAME -> S.string.imp_f_guardian_name
        ImportField.GUARDIAN_PHONE -> S.string.imp_f_guardian_phone
        ImportField.GUARDIAN_RELATION -> S.string.imp_f_guardian_relation
        ImportField.SOURCE -> S.string.imp_f_source
        ImportField.COURSE -> S.string.imp_f_course
        ImportField.NOTES -> S.string.imp_f_notes
    }
)

private fun readText(context: Context, uri: Uri): String =
    context.contentResolver.openInputStream(uri)?.use { it.readBytes().toString(Charsets.UTF_8) }.orEmpty()

private fun displayName(context: Context, uri: Uri): String = runCatching {
    context.contentResolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
        if (c.moveToFirst()) c.getString(0) else null
    }
}.getOrNull() ?: "leads.csv"

@Composable
private fun TopBar(title: String, onBack: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
        BackButton(onBack)
        Text(title, style = MaterialTheme.typography.titleLarge)
    }
}

/** What the import run has done so far. */
private data class ImportRun(
    val batchId: String? = null,
    val done: Int = 0,
    val created: Int = 0,
    val updated: Int = 0,
    val skipped: Int = 0,
    val errors: List<ImportError> = emptyList(),
    val finished: Boolean = false,
    val failure: String? = null,
    val undone: String? = null
)

/**
 * Import leads from a CSV file (§2.13): pick → check the columns → settings → run in chunks of 200 →
 * result with the rows that failed and Undo (24 hours). Recent imports are listed under History.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ImportScreen(repo: LeadRepository, lookups: Lookups, onBack: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var fileName by remember { mutableStateOf<String?>(null) }
    var header by remember { mutableStateOf<List<String>>(emptyList()) }
    var rows by remember { mutableStateOf<List<List<String>>>(emptyList()) }
    var readError by remember { mutableStateOf<String?>(null) }
    val mapping = remember { mutableStateMapOf<ImportField, Int>() }
    var courseId by remember { mutableStateOf<String?>(null) }
    var sourceId by remember { mutableStateOf<String?>(null) }
    var onDuplicate by remember { mutableStateOf("skip") }
    var assign by remember { mutableStateOf("none") }
    val chosen = remember { mutableStateListOf<String>() }
    var people by remember { mutableStateOf<List<HandoverPerson>>(emptyList()) }
    var run by remember { mutableStateOf<ImportRun?>(null) }
    var history by remember { mutableStateOf<List<ImportBatch>?>(null) }
    var showHistory by remember { mutableStateOf(false) }
    val tooBig = stringResource(S.string.imp_too_big, MAX_ROWS)
    val empty = stringResource(S.string.imp_empty)

    BackHandler(onBack = onBack)
    LaunchedEffect(Unit) { repo.handoverPeople().onSuccess { people = it } }
    LaunchedEffect(showHistory) { if (showHistory) repo.importHistory().onSuccess { history = it } }

    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            val parsed = withContext(Dispatchers.IO) { runCatching { Csv.parse(readText(context, uri)) } }
            val all = parsed.getOrElse {
                readError = it.message
                return@launch
            }
            readError = when {
                all.size < 2 -> empty
                all.size - 1 > MAX_ROWS -> tooBig
                else -> null
            }
            if (readError != null) return@launch
            fileName = displayName(context, uri)
            header = all.first()
            rows = all.drop(1)
            mapping.clear()
            mapping.putAll(ImportField.guess(header))
            run = null
        }
    }

    val courses = lookups.courses.filter { it.isActive }
    val needsCourse = courses.isNotEmpty() && ImportField.COURSE !in mapping && courseId == null
    val hasContact = listOf(ImportField.PHONE, ImportField.WHATSAPP_NUMBER, ImportField.WHATSAPP_USERNAME).any { it in mapping }
    val assignOk = when (assign) {
        "one" -> chosen.size == 1
        "share" -> chosen.size >= 2
        else -> true
    }
    val ready = rows.isNotEmpty() && ImportField.NAME in mapping && hasContact && !needsCourse && assignOk

    fun start() {
        val options = buildJsonObject {
            courseId?.let { put("course_id", it) }
            sourceId?.let { put("source_id", it) }
            put("on_duplicate", onDuplicate)
            put("assign", assign)
            put("user_ids", buildJsonArray { if (assign != "none") chosen.forEach { add(JsonPrimitive(it)) } })
        }
        run = ImportRun()
        scope.launch {
            var state = ImportRun()
            for (from in rows.indices step CHUNK) {
                val chunk = rows.subList(from, minOf(from + CHUNK, rows.size)).map { r ->
                    mapping.entries.associate { (f, col) -> f.key to r.getOrElse(col) { "" }.trim() }.filterValues { it.isNotEmpty() }
                }
                val res = repo.importChunk(state.batchId, fileName ?: "leads.csv", options, chunk, from + 2)
                state = res.fold(
                    onSuccess = { c ->
                        state.copy(
                            batchId = c.batchId,
                            done = from + chunk.size,
                            created = state.created + c.created,
                            updated = state.updated + c.updated,
                            skipped = state.skipped + c.skipped,
                            errors = state.errors + c.errors
                        )
                    },
                    onFailure = { e -> state.copy(failure = e.message) }
                )
                run = state
                if (state.failure != null) break
            }
            run = state.copy(finished = true)
        }
    }

    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            TopBar(stringResource(S.string.imp_title), onBack)
            Column(
                Modifier.padding(horizontal = 16.dp).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                val r = run
                when {
                    showHistory -> ImportHistory(history, onUndo = { id ->
                        scope.launch {
                            repo.undoImport(id)
                            history = null
                            repo.importHistory().onSuccess { history = it }
                        }
                    }, onClose = { showHistory = false })
                    r != null -> ImportResult(r, rows.size, onUndo = {
                        r.batchId?.let { id ->
                            scope.launch {
                                repo.undoImport(id).fold(
                                    onSuccess = { u -> run = r.copy(undone = context.getString(S.string.imp_undone, u.removed, u.kept)) },
                                    onFailure = { e -> run = r.copy(failure = e.message) }
                                )
                            }
                        }
                    }, onAnother = {
                        run = null
                        rows = emptyList()
                        fileName = null
                    }, onDone = onBack)
                    else -> {
                        Text(stringResource(S.string.imp_intro), style = MaterialTheme.typography.bodyMedium)
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Button(onClick = {
                                picker.launch(arrayOf("text/csv", "text/comma-separated-values", "text/plain", "application/vnd.ms-excel"))
                            }) { Text(stringResource(if (fileName == null) S.string.imp_pick else S.string.imp_pick_other)) }
                            TextButton(onClick = { showHistory = true }) { Text(stringResource(S.string.imp_history)) }
                        }
                        readError?.let { Text(it, color = MaterialTheme.colorScheme.error) }
                        if (fileName != null) {
                            Text(stringResource(S.string.imp_file, fileName!!, rows.size), style = MaterialTheme.typography.titleSmall)
                            Text(stringResource(S.string.imp_columns), style = MaterialTheme.typography.titleSmall)
                            val cols = header.mapIndexed { i, h -> i to h.ifBlank { "#${i + 1}" } }
                            ImportField.entries.forEach { f ->
                                ChoiceButton(
                                    label = fieldLabel(f) + if (f.required) " *" else "",
                                    options = cols,
                                    selected = mapping[f],
                                    none = stringResource(S.string.imp_not_in_file)
                                ) { col -> if (col == null) mapping.remove(f) else mapping[f] = col }
                            }
                            if (!hasContact) Text(stringResource(S.string.imp_need_contact), color = MaterialTheme.colorScheme.error)
                            rows.firstOrNull()?.let { first ->
                                Text(
                                    stringResource(S.string.imp_preview) + " " +
                                        mapping.entries.sortedBy {
                                            it.key.ordinal
                                        }.joinToString(" · ") { first.getOrElse(it.value) { "" } },
                                    style = MaterialTheme.typography.bodySmall
                                )
                            }

                            Text(stringResource(S.string.imp_settings), style = MaterialTheme.typography.titleSmall)
                            if (courses.isNotEmpty()) {
                                ChoiceButton(
                                    label = stringResource(S.string.imp_f_course) + if (ImportField.COURSE in mapping) "" else " *",
                                    options = courses.map { it.id to it.displayName() },
                                    selected = courseId,
                                    none = if (ImportField.COURSE in mapping) stringResource(S.string.imp_from_file) else null
                                ) { courseId = it }
                                if (ImportField.COURSE in mapping) {
                                    Text(stringResource(S.string.imp_course_fallback), style = MaterialTheme.typography.bodySmall)
                                }
                            }
                            ChoiceButton(
                                label = stringResource(S.string.imp_f_source),
                                options = lookups.sources.filter { it.isActive }.map { it.id to it.displayName() },
                                selected = sourceId,
                                none = stringResource(if (ImportField.SOURCE in mapping) S.string.imp_from_file else S.string.imp_none)
                            ) { sourceId = it }

                            Text(stringResource(S.string.imp_dup_title), style = MaterialTheme.typography.bodyMedium)
                            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                listOf(
                                    "skip" to S.string.imp_dup_skip,
                                    "update" to S.string.imp_dup_update,
                                    "create" to S.string.imp_dup_create
                                ).forEach { (k, s) ->
                                    FilterChip(selected = onDuplicate == k, onClick = {
                                        onDuplicate = k
                                    }, label = { Text(stringResource(s)) })
                                }
                            }

                            Text(stringResource(S.string.imp_assign_title), style = MaterialTheme.typography.bodyMedium)
                            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                listOf(
                                    "none" to S.string.imp_assign_none,
                                    "one" to S.string.imp_assign_one,
                                    "share" to S.string.imp_assign_share
                                ).forEach { (k, s) ->
                                    FilterChip(selected = assign == k, onClick = {
                                        assign = k
                                        chosen.clear()
                                    }, label = { Text(stringResource(s)) })
                                }
                            }
                            if (assign != "none") {
                                people.forEach { p ->
                                    Row(verticalAlignment = Alignment.CenterVertically) {
                                        Checkbox(checked = p.userId in chosen, onCheckedChange = { on ->
                                            if (assign == "one") chosen.clear()
                                            if (on) chosen.add(p.userId) else chosen.remove(p.userId)
                                        })
                                        Text(p.name + if (p.isMe) " (" + stringResource(S.string.imp_me) + ")" else "")
                                    }
                                }
                            }

                            Button(enabled = ready, onClick = { start() }) { Text(stringResource(S.string.imp_run, rows.size)) }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ImportResult(r: ImportRun, total: Int, onUndo: () -> Unit, onAnother: () -> Unit, onDone: () -> Unit) {
    if (!r.finished) {
        Text(stringResource(S.string.imp_running, r.done, total))
        LinearProgressIndicator(progress = { if (total == 0) 0f else r.done.toFloat() / total }, modifier = Modifier.fillMaxWidth())
        return
    }
    Text(stringResource(S.string.imp_done_title), style = MaterialTheme.typography.titleMedium)
    Text(stringResource(S.string.imp_counts, r.created, r.updated, r.skipped, r.errors.size))
    r.failure?.let { Text(stringResource(S.string.imp_stopped, r.done, it), color = MaterialTheme.colorScheme.error) }
    if (r.errors.isNotEmpty()) {
        Text(stringResource(S.string.imp_errors), style = MaterialTheme.typography.titleSmall)
        r.errors.take(100).forEach { e ->
            Text(stringResource(S.string.imp_error_row, e.row, e.reason), style = MaterialTheme.typography.bodySmall)
        }
        if (r.errors.size > 100) Text("…", style = MaterialTheme.typography.bodySmall)
    }
    r.undone?.let { Text(it, color = MaterialTheme.colorScheme.primary) }
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Button(onClick = onDone) { Text(stringResource(S.string.imp_done)) }
        OutlinedButton(onClick = onAnother) { Text(stringResource(S.string.imp_another)) }
        if (r.undone == null && r.batchId != null && r.created + r.updated > 0) {
            TextButton(onClick = onUndo) { Text(stringResource(S.string.imp_undo)) }
        }
    }
}

@Composable
private fun ImportHistory(rows: List<ImportBatch>?, onUndo: (String) -> Unit, onClose: () -> Unit) {
    TextButton(onClick = onClose) { Text("← " + stringResource(S.string.imp_title)) }
    when {
        rows == null -> LinearProgressIndicator(Modifier.fillMaxWidth())
        rows.isEmpty() -> Text(stringResource(S.string.imp_history_empty))
        else -> rows.forEach { b ->
            Column {
                Text(b.fileName, style = MaterialTheme.typography.titleSmall)
                Text(
                    listOfNotNull(b.createdAt?.take(16)?.replace('T', ' '), b.by).joinToString(" · ") + " · " +
                        stringResource(S.string.imp_counts, b.created, b.updated, b.skipped, b.errors),
                    style = MaterialTheme.typography.bodySmall
                )
                if (b.undoneAt != null) {
                    Text(stringResource(S.string.imp_undone, b.removed ?: 0, b.kept ?: 0), style = MaterialTheme.typography.bodySmall)
                } else if (b.canUndo) {
                    TextButton(onClick = { onUndo(b.id) }) { Text(stringResource(S.string.imp_undo)) }
                }
            }
        }
    }
}

/** The export date choices. */
private enum class ExportRange { ALL, THIS_MONTH, LAST_30, TODAY }

/**
 * Export leads to a CSV file (§2.13): a date range and a stage → the count → the file is written to
 * the cache and handed to the share sheet. Every export is logged; big ones tell the owner.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ExportScreen(repo: LeadRepository, lookups: Lookups, zone: ZoneId, onBack: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var range by remember { mutableStateOf(ExportRange.ALL) }
    var stageId by remember { mutableStateOf<String?>(null) }
    var count by remember { mutableStateOf<Int?>(null) }
    var progress by remember { mutableStateOf<Int?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = onBack)

    val today = LocalDate.now(zone)
    val filters: JsonObject = buildJsonObject {
        stageId?.let { put("stage_id", it) }
        when (range) {
            ExportRange.ALL -> Unit
            ExportRange.THIS_MONTH -> put("from", today.withDayOfMonth(1).toString())
            ExportRange.LAST_30 -> put("from", today.minusDays(29).toString())
            ExportRange.TODAY -> put("from", today.toString())
        }
    }
    LaunchedEffect(filters) {
        count = null
        error = null
        repo.exportCount(filters).onSuccess { count = it }.onFailure { error = it.message }
    }

    fun export(total: Int) {
        progress = 0
        message = null
        scope.launch {
            val rows = mutableListOf<List<String?>>()
            var offset = 0
            while (offset < total) {
                val page = repo.exportPage(filters, offset).getOrElse {
                    error = it.message
                    progress = null
                    return@launch
                }
                if (page.isEmpty()) break
                rows += page
                offset += page.size
                progress = rows.size
            }
            val stamp = LocalDateTime.now(zone).format(DateTimeFormatter.ofPattern("yyyyMMdd-HHmm"))
            val file = withContext(Dispatchers.IO) {
                val dir = File(context.cacheDir, "exports").apply { mkdirs() }
                dir.listFiles()?.forEach { it.delete() } // only the newest export is kept on the phone
                File(dir, "leads-$stamp.csv").apply { writeText(Csv.write(EXPORT_HEADER, rows), Charsets.UTF_8) }
            }
            repo.logExport(rows.size, filters, EXPORT_HEADER, Build.MANUFACTURER + " " + Build.MODEL)
            progress = null
            message = context.getString(S.string.exp_ready, rows.size)
            val uri = FileProvider.getUriForFile(context, context.packageName + ".files", file)
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "text/csv"
                putExtra(Intent.EXTRA_STREAM, uri)
                putExtra(Intent.EXTRA_SUBJECT, file.name)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            context.startActivity(Intent.createChooser(send, context.getString(S.string.exp_share)))
        }
    }

    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            TopBar(stringResource(S.string.exp_title), onBack)
            Column(
                Modifier.padding(horizontal = 16.dp).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Text(stringResource(S.string.exp_intro), style = MaterialTheme.typography.bodyMedium)
                Text(stringResource(S.string.exp_range), style = MaterialTheme.typography.titleSmall)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf(
                        ExportRange.ALL to S.string.exp_all,
                        ExportRange.THIS_MONTH to S.string.exp_this_month,
                        ExportRange.LAST_30 to S.string.exp_last_30,
                        ExportRange.TODAY to S.string.exp_today
                    ).forEach { (k, s) -> FilterChip(selected = range == k, onClick = { range = k }, label = { Text(stringResource(s)) }) }
                }
                ChoiceButton(
                    label = stringResource(S.string.exp_stage),
                    options = lookups.stages.map { it.id to it.displayName() },
                    selected = stageId,
                    none = stringResource(S.string.exp_any_stage)
                ) { stageId = it }
                val n = count
                when {
                    error != null -> Text(error!!, color = MaterialTheme.colorScheme.error)
                    n == null -> LinearProgressIndicator(Modifier.fillMaxWidth())
                    else -> Text(stringResource(S.string.exp_count, n), style = MaterialTheme.typography.titleMedium)
                }
                progress?.let { done ->
                    Text(stringResource(S.string.exp_progress, done, n ?: 0))
                    LinearProgressIndicator(progress = {
                        if ((n ?: 0) ==
                            0
                        ) {
                            0f
                        } else {
                            done.toFloat() / n!!
                        }
                    }, modifier = Modifier.fillMaxWidth())
                }
                Text(stringResource(S.string.exp_privacy), style = MaterialTheme.typography.bodySmall)
                Button(enabled = n != null && n > 0 && progress == null, onClick = { n?.let { export(it) } }) {
                    Text(stringResource(S.string.exp_button, n ?: 0))
                }
                message?.let { Text(it, color = MaterialTheme.colorScheme.primary) }
            }
        }
    }
}
