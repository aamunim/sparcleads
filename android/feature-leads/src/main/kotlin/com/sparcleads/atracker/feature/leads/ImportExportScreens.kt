package com.sparcleads.atracker.feature.leads

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Checkbox
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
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
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Avatar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.LinkText
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.SectionCard
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.core.ui.StatTile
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

/**
 * A field-like picker that opens a menu of [options]; [selected] null shows [none]. With a [label] it
 * reads "label … value ▾" across the row; with an empty label it shows only the value, as a dropdown box.
 */
@Composable
internal fun <T> ChoiceButton(
    label: String,
    options: List<Pair<T, String>>,
    selected: T?,
    none: String?,
    modifier: Modifier = Modifier,
    onPick: (T?) -> Unit
) {
    var open by remember { mutableStateOf(false) }
    val c = At.colors
    val value = options.firstOrNull { it.first == selected }?.second ?: none ?: "—"
    Box(modifier) {
        Row(
            Modifier
                .fillMaxWidth()
                .heightIn(min = 46.dp)
                .clip(AtShape.control)
                .background(c.surface)
                .border(1.dp, c.outline, AtShape.control)
                .clickable(role = Role.DropdownList) { open = true }
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            if (label.isNotEmpty()) {
                Text(label, style = At.type.body, color = c.textBody, modifier = Modifier.weight(1f))
                Text(value, style = At.type.name, color = if (selected == null) c.textMuted else c.text, maxLines = 1)
            } else {
                Text(
                    value,
                    style = At.type.name,
                    color = if (selected == null) c.textMuted else c.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f)
                )
            }
            Icon(AtIcons.ChevronDown, contentDescription = null, tint = c.textMuted, modifier = Modifier.size(16.dp))
        }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            if (none != null) {
                DropdownMenuItem(text = { Text(none) }, onClick = {
                    open = false
                    onPick(null)
                })
            }
            options.forEach { (v, text) ->
                DropdownMenuItem(text = { Text(text) }, onClick = {
                    open = false
                    onPick(v)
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

    val c = At.colors
    val r = run
    val picking = !showHistory && r == null
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.imp_title), onBack = onBack) {
            if (picking) LinkText(stringResource(S.string.imp_history), onClick = { showHistory = true }, underline = false)
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            when {
                showHistory -> ImportHistory(history, readError, onUndo = { id ->
                    scope.launch {
                        repo.undoImport(id).onSuccess { readError = null }.onFailure { readError = it.message }
                        history = null
                        repo.importHistory().onSuccess { history = it }
                    }
                }, onClose = {
                    showHistory = false
                    readError = null
                })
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
                    val pick = {
                        picker.launch(arrayOf("text/csv", "text/comma-separated-values", "text/plain", "application/vnd.ms-excel"))
                    }
                    if (fileName == null) {
                        AtCard {
                            FileBadge()
                            Text(stringResource(S.string.imp_intro), style = At.type.body, color = c.textBody)
                            AtButton(stringResource(S.string.imp_pick), pick, Modifier.fillMaxWidth(), icon = AtIcons.Upload)
                        }
                    } else {
                        AtCard {
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                FileBadge()
                                Column(Modifier.weight(1f)) {
                                    Text(fileName!!, style = At.type.name, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                    Text(stringResource(S.string.imp_rows_n, rows.size), style = At.type.bodySmall, color = c.textMuted)
                                }
                                AtButton(stringResource(S.string.imp_pick_other), pick, kind = ButtonKind.Outline, compact = true)
                            }
                        }
                    }
                    readError?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
                    if (fileName != null) {
                        val first = rows.firstOrNull()
                        val cols = header.mapIndexed { i, h -> i to h.ifBlank { "#${i + 1}" } }
                        AtCard(padding = PaddingValues(0.dp)) {
                            Row(Modifier.padding(start = 14.dp, end = 14.dp, top = 14.dp, bottom = 8.dp)) {
                                CapText(stringResource(S.string.imp_col_field), Modifier.weight(1f))
                                CapText(stringResource(S.string.imp_col_from), Modifier.weight(1f))
                            }
                            ImportField.entries.forEach { f ->
                                HorizontalDivider(color = c.divider)
                                Row(
                                    Modifier.padding(horizontal = 14.dp, vertical = 10.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                                ) {
                                    Column(Modifier.weight(1f)) {
                                        Text(fieldLabel(f) + if (f.required) " *" else "", style = At.type.name, color = c.text)
                                        val sample = mapping[f]?.let { first?.getOrNull(it) }?.takeIf { it.isNotBlank() }
                                        sample?.let {
                                            Text(
                                                it,
                                                style = At.type.bodySmall,
                                                color = c.textMuted,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis
                                            )
                                        }
                                    }
                                    ChoiceButton(
                                        label = "",
                                        options = cols,
                                        selected = mapping[f],
                                        none = stringResource(S.string.imp_not_in_file),
                                        modifier = Modifier.weight(1f)
                                    ) { col -> if (col == null) mapping.remove(f) else mapping[f] = col }
                                }
                            }
                        }
                        if (!hasContact) Banner(stringResource(S.string.imp_need_contact), c.warn, icon = AtIcons.TriangleAlert)

                        CapText(stringResource(S.string.imp_settings))
                        if (courses.isNotEmpty()) {
                            ChoiceButton(
                                label = stringResource(S.string.imp_f_course) + if (ImportField.COURSE in mapping) "" else " *",
                                options = courses.map { it.id to it.displayName() },
                                selected = courseId,
                                none = if (ImportField.COURSE in mapping) stringResource(S.string.imp_from_file) else null
                            ) { courseId = it }
                            if (ImportField.COURSE in mapping) {
                                Text(stringResource(S.string.imp_course_fallback), style = At.type.bodySmall, color = c.textMuted)
                            }
                        }
                        ChoiceButton(
                            label = stringResource(S.string.imp_f_source),
                            options = lookups.sources.filter { it.isActive }.map { it.id to it.displayName() },
                            selected = sourceId,
                            none = stringResource(if (ImportField.SOURCE in mapping) S.string.imp_from_file else S.string.imp_none)
                        ) { sourceId = it }

                        Text(stringResource(S.string.imp_dup_title), style = At.type.name, color = c.text)
                        Segmented(
                            listOf(
                                "skip" to stringResource(S.string.imp_dup_skip),
                                "update" to stringResource(S.string.imp_dup_update),
                                "create" to stringResource(S.string.imp_dup_create)
                            ),
                            selected = onDuplicate,
                            onSelect = { onDuplicate = it }
                        )

                        Text(stringResource(S.string.imp_assign_title), style = At.type.name, color = c.text)
                        Segmented(
                            listOf(
                                "none" to stringResource(S.string.imp_assign_none),
                                "one" to stringResource(S.string.imp_assign_one),
                                "share" to stringResource(S.string.imp_assign_share)
                            ),
                            selected = assign,
                            onSelect = {
                                assign = it
                                chosen.clear()
                            }
                        )
                        if (assign != "none") {
                            RowGroup(
                                rows = people.map<HandoverPerson, @Composable () -> Unit> { p ->
                                    {
                                        val toggle = { on: Boolean ->
                                            if (assign == "one") chosen.clear()
                                            if (on) chosen.add(p.userId) else chosen.remove(p.userId)
                                        }
                                        ListLine(
                                            title = p.name + if (p.isMe) " (" + stringResource(S.string.imp_me) + ")" else "",
                                            sub = null,
                                            leading = { Avatar(p.name, size = 36.dp) },
                                            onClick = { toggle(p.userId !in chosen) }
                                        ) {
                                            Checkbox(checked = p.userId in chosen, onCheckedChange = { toggle(it) })
                                        }
                                    }
                                }
                            )
                        }
                    }
                }
            }
        }
        if (picking && fileName != null) {
            BottomActionBar {
                Text(
                    stringResource(S.string.imp_bottom_hint),
                    style = At.type.bodySmall,
                    color = c.textMuted,
                    modifier = Modifier.weight(1f)
                )
                AtButton(stringResource(S.string.imp_run, rows.size), { start() }, enabled = ready)
            }
        }
    }
}

@Composable
private fun FileBadge() {
    val c = At.colors
    Box(
        Modifier.size(44.dp).clip(AtShape.tile).background(c.ok.bg),
        contentAlignment = Alignment.Center
    ) {
        Icon(AtIcons.FileSpreadsheet, contentDescription = null, tint = c.ok.fg, modifier = Modifier.size(22.dp))
    }
}

@Composable
private fun ImportResult(r: ImportRun, total: Int, onUndo: () -> Unit, onAnother: () -> Unit, onDone: () -> Unit) {
    val c = At.colors
    if (!r.finished) {
        AtCard {
            Text(stringResource(S.string.imp_running, r.done, total), style = At.type.name, color = c.text)
            LinearProgressIndicator(
                progress = { if (total == 0) 0f else r.done.toFloat() / total },
                modifier = Modifier.fillMaxWidth(),
                color = c.primary,
                trackColor = c.surfaceMuted
            )
        }
        return
    }
    AtCard {
        Text(stringResource(S.string.imp_done_title), style = At.type.title, color = c.text)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            StatTile("${r.created}", stringResource(S.string.imp_s_created), Modifier.weight(1f), valueColor = c.ok.fg)
            StatTile("${r.updated}", stringResource(S.string.imp_s_updated), Modifier.weight(1f))
            StatTile("${r.skipped}", stringResource(S.string.imp_s_skipped), Modifier.weight(1f))
            StatTile(
                "${r.errors.size}",
                stringResource(S.string.imp_s_errors),
                Modifier.weight(1f),
                valueColor = if (r.errors.isEmpty()) c.text else c.danger.fg
            )
        }
    }
    r.failure?.let { Banner(stringResource(S.string.imp_stopped, r.done, it), c.danger, icon = AtIcons.TriangleAlert) }
    r.undone?.let { Banner(it, c.ok, icon = AtIcons.Undo2) }
    if (r.errors.isNotEmpty()) {
        SectionCard(stringResource(S.string.imp_errors), icon = AtIcons.TriangleAlert, titleColor = c.danger.fg) {
            r.errors.take(100).forEach { e ->
                Text(stringResource(S.string.imp_error_row, e.row, e.reason), style = At.type.bodySmall, color = c.textBody)
            }
            if (r.errors.size > 100) Text("…", style = At.type.bodySmall, color = c.textMuted)
        }
    }
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        if (r.undone == null && r.batchId != null && r.created + r.updated > 0) {
            AtButton(stringResource(S.string.imp_undo), onUndo, Modifier.weight(1f), kind = ButtonKind.DangerOutline)
        }
        AtButton(stringResource(S.string.imp_another), onAnother, Modifier.weight(1f), kind = ButtonKind.Outline)
        AtButton(stringResource(S.string.imp_done), onDone, Modifier.weight(1f))
    }
}

@Composable
private fun ImportHistory(rows: List<ImportBatch>?, error: String?, onUndo: (String) -> Unit, onClose: () -> Unit) {
    val c = At.colors
    Row(verticalAlignment = Alignment.CenterVertically) {
        CapText(stringResource(S.string.imp_history), Modifier.weight(1f))
        LinkText(stringResource(S.string.imp_title), onClick = onClose, underline = false)
    }
    error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
    when {
        rows == null -> LinearProgressIndicator(Modifier.fillMaxWidth(), color = c.primary, trackColor = c.surfaceMuted)
        rows.isEmpty() -> EmptyState(stringResource(S.string.imp_history_empty), icon = AtIcons.History)
        else -> RowGroup(
            rows = rows.map<ImportBatch, @Composable () -> Unit> { b ->
                {
                    ListLine(
                        title = b.fileName,
                        sub = listOfNotNull(b.createdAt?.take(16)?.replace('T', ' '), b.by).joinToString(" · ") + "\n" +
                            stringResource(S.string.imp_counts, b.created, b.updated, b.skipped, b.errors) +
                            if (b.undoneAt != null) "\n" + stringResource(S.string.imp_undone, b.removed ?: 0, b.kept ?: 0) else "",
                        leading = { FileBadge() }
                    ) {
                        if (b.undoneAt == null && b.canUndo) {
                            AtButton(stringResource(S.string.imp_undo), { onUndo(b.id) }, kind = ButtonKind.Outline, compact = true)
                        }
                    }
                }
            }
        )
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
    // own fields of the lead, student and main guardian as extra columns (D260)
    var own by remember { mutableStateOf<List<Pair<String, String>>?>(null) }
    BackHandler(onBack = onBack)
    LaunchedEffect(Unit) {
        repo.exportOwnColumns().onSuccess { own = it }.onFailure { error = it.message }
    }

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
                val page = repo.exportPage(filters, offset, own = true).getOrElse {
                    error = it.message
                    progress = null
                    return@launch
                }
                if (page.isEmpty()) break
                rows += page
                offset += page.size
                progress = rows.size
            }
            val header = EXPORT_HEADER + own.orEmpty().map { it.first }
            val stamp = LocalDateTime.now(zone).format(DateTimeFormatter.ofPattern("yyyyMMdd-HHmm"))
            val file = withContext(Dispatchers.IO) {
                val dir = File(context.cacheDir, "exports").apply { mkdirs() }
                dir.listFiles()?.forEach { it.delete() } // only the newest export is kept on the phone
                File(dir, "leads-$stamp.csv").apply { writeText(Csv.write(header, rows), Charsets.UTF_8) }
            }
            repo.logExport(rows.size, filters, header, Build.MANUFACTURER + " " + Build.MODEL)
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

    val c = At.colors
    val n = count
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.exp_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Text(stringResource(S.string.exp_intro), style = At.type.body, color = c.textBody)
            CapText(stringResource(S.string.exp_range))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                listOf(
                    ExportRange.ALL to S.string.exp_all,
                    ExportRange.THIS_MONTH to S.string.exp_this_month,
                    ExportRange.LAST_30 to S.string.exp_last_30,
                    ExportRange.TODAY to S.string.exp_today
                ).forEach { (k, s) -> FilterPill(stringResource(s), selected = range == k, onClick = { range = k }) }
            }
            ChoiceButton(
                label = stringResource(S.string.exp_stage),
                options = lookups.stages.map { it.id to it.displayName() },
                selected = stageId,
                none = stringResource(S.string.exp_any_stage)
            ) { stageId = it }
            when {
                error != null -> Banner(error!!, c.danger, icon = AtIcons.TriangleAlert)
                n == null -> LinearProgressIndicator(Modifier.fillMaxWidth(), color = c.primary, trackColor = c.surfaceMuted)
                else -> AtCard {
                    Text(stringResource(S.string.exp_count, n), style = At.type.title, color = c.text)
                    progress?.let { done ->
                        Text(stringResource(S.string.exp_progress, done, n), style = At.type.bodySmall, color = c.textMuted)
                        LinearProgressIndicator(
                            progress = { if (n == 0) 0f else done.toFloat() / n },
                            modifier = Modifier.fillMaxWidth(),
                            color = c.primary,
                            trackColor = c.surfaceMuted
                        )
                    }
                }
            }
            own?.takeIf { it.isNotEmpty() }?.let { cols -> ExportOwnColumns(cols.map { it.second }) }
            Banner(stringResource(S.string.exp_privacy), c.info, icon = AtIcons.Shield)
            message?.let { Banner(it, c.ok, icon = AtIcons.CircleCheck) }
        }
        BottomActionBar {
            AtButton(
                stringResource(S.string.exp_button, n ?: 0),
                { n?.let { export(it) } },
                Modifier.weight(1f),
                icon = AtIcons.Download,
                enabled = n != null && n > 0 && own != null && progress == null
            )
        }
    }
}

/** The own-field columns the file gets after the usual ones (D260), by their Bangla names. */
@Composable
internal fun ExportOwnColumns(labels: List<String>) {
    val c = At.colors
    AtCard {
        Text(stringResource(S.string.exp_own_title, labels.size), style = At.type.label, color = c.text)
        Text(labels.joinToString(" · "), style = At.type.bodySmall, color = c.textBody)
        Text(stringResource(S.string.exp_own_note), style = At.type.caption, color = c.textMuted)
    }
}
