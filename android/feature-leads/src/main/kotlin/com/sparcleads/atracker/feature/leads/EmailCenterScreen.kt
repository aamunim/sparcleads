package com.sparcleads.atracker.feature.leads

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.EmailBatch
import com.sparcleads.atracker.core.model.EmailFile
import com.sparcleads.atracker.core.model.EmailFiles
import com.sparcleads.atracker.core.model.EmailPreview
import com.sparcleads.atracker.core.model.LeadFilters
import com.sparcleads.atracker.core.model.MessageTemplate
import com.sparcleads.atracker.core.model.SmsFields
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.Segmented
import java.time.ZoneId
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** An email to many leads (D314): who gets it, the subject and message, files; then Send. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun EmailCenterScreen(
    repo: LeadRepository,
    institutionId: String,
    draft: SmsDraft?,
    onHistory: () -> Unit,
    onOpenBatch: (String) -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    val scope = rememberCoroutineScope()
    var allowed by remember { mutableStateOf<Boolean?>(null) }
    var templates by remember { mutableStateOf<List<MessageTemplate>>(emptyList()) }
    var group by remember { mutableStateOf(draft?.group ?: "active") }
    var ids by remember { mutableStateOf(draft?.ids) }
    var q by remember { mutableStateOf("") }
    var mine by remember { mutableStateOf(false) }
    var filters by remember { mutableStateOf(LeadFilters()) }
    var filterOpen by remember { mutableStateOf(false) }
    var exclude by remember { mutableStateOf<Set<String>>(emptySet()) }
    var subject by remember { mutableStateOf("") }
    var body by remember { mutableStateOf("") }
    var category by remember { mutableStateOf("other") }
    var files by remember { mutableStateOf<List<EmailFile>>(emptyList()) }
    var uploading by remember { mutableStateOf(false) }
    var preview by remember { mutableStateOf<EmailPreview?>(null) }
    var counting by remember { mutableStateOf(false) }
    var showNames by remember { mutableStateOf(false) }
    var showTemplates by remember { mutableStateOf(false) }
    var showFields by remember { mutableStateOf(false) }
    var confirm by remember { mutableStateOf(false) }
    var sending by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = onBack)
    LaunchedEffect(Unit) {
        allowed = repo.emailBulkCan().getOrDefault(false)
        if (allowed == true) repo.templates("email").onSuccess { t -> templates = t.templates.filter { "email" in it.channels } }
    }

    fun request(): JsonObject = buildJsonObject {
        put("group", group)
        put("category", category)
        ids?.let { put("ids", JsonArray(it.map { id -> JsonPrimitive(id) })) }
        if (ids == null) {
            if (q.isNotBlank()) put("q", q.trim())
            if (mine) put("mine", true)
            if (!filters.isEmpty) put("filter", filters.toJson())
        }
        if (exclude.isNotEmpty()) put("exclude", JsonArray(exclude.map { JsonPrimitive(it) }))
        put("subject", subject)
        put("body", body)
    }
    LaunchedEffect(allowed, group, ids, q, mine, filters, exclude, subject, body, category) {
        if (allowed != true) return@LaunchedEffect
        counting = true
        delay(500)
        repo.emailPreview(request()).onSuccess {
            preview = it
            error = null
        }.onFailure { error = it.message }
        counting = false
    }

    val filterText = filters.active().map { stringResource(filterLabel(it)) }.joinToString(", ")
    if (filterOpen) {
        SmsFilterSheet(
            repo,
            filters,
            countFor = { f -> repo.emailPreview(JsonObject(request() + ("filter" to f.toJson()))).getOrNull()?.willGet },
            onApply = {
                filters = it
                exclude = emptySet()
                filterOpen = false
            },
            onBack = { filterOpen = false }
        )
        return
    }
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.emc_title), onBack = onBack) {
            IconButton(onClick = onHistory) { Icon(AtIcons.History, contentDescription = stringResource(S.string.emc_history)) }
        }
        when (allowed) {
            null -> {
                Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                return@Column
            }
            false -> {
                Banner(stringResource(S.string.emc_not_allowed), c.warn, Modifier.padding(16.dp), icon = AtIcons.Info)
                return@Column
            }
            else -> {}
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 16.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            Segmented(
                listOf("active", "not_now", "admitted").map { it to emailGroupName(it) },
                selected = group,
                onSelect = {
                    if (it != group) {
                        group = it
                        ids = null
                        q = ""
                        filters = LeadFilters()
                        exclude = emptySet()
                        showNames = false
                    }
                }
            )
            CapText(stringResource(S.string.smsc_recipients))
            val chosen = ids
            if (chosen != null) {
                FilterPill(
                    stringResource(S.string.smsc_chosen, draft?.label ?: "", chosen.size),
                    selected = true,
                    icon = AtIcons.X,
                    onClick = { ids = null }
                )
            } else {
                OutlinedTextField(
                    q,
                    { q = it.take(60) },
                    Modifier.fillMaxWidth(),
                    placeholder = { Text(stringResource(S.string.smsc_search)) },
                    singleLine = true,
                    leadingIcon = { Icon(AtIcons.Search, null) }
                )
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    FilterPill(stringResource(S.string.smsc_mine), selected = mine, onClick = { mine = !mine })
                    FilterPill(
                        if (filters.isEmpty) {
                            stringResource(S.string.smsc_filters)
                        } else {
                            stringResource(S.string.smsc_filters_n, filters.count)
                        },
                        selected = !filters.isEmpty,
                        icon = AtIcons.SlidersHorizontal,
                        onClick = { filterOpen = true }
                    )
                }
                if (filterText.isNotEmpty()) Text(filterText, style = At.type.bodySmall, color = c.textMuted)
            }
            val p = preview
            if (p == null) {
                if (counting) Text(stringResource(S.string.smsc_counting), style = At.type.body, color = c.textMuted)
            } else {
                EmailCounts(p, emailGroupName(group), exclude.size)
                if (p.names.isNotEmpty()) {
                    TextButton(onClick = { showNames = !showNames }) {
                        Text(stringResource(if (showNames) S.string.smsc_hide_names else S.string.smsc_see_names, p.names.size))
                    }
                }
                if (showNames) {
                    AtCard(Modifier.fillMaxWidth()) {
                        p.names.forEach { n ->
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Checkbox(checked = n.leadId !in exclude, onCheckedChange = { exclude = exclude + n.leadId })
                                Text(n.name + " · " + n.email, style = At.type.body, modifier = Modifier.weight(1f))
                            }
                        }
                    }
                }
                if (exclude.isNotEmpty()) {
                    TextButton(onClick = { exclude = emptySet() }) { Text(stringResource(S.string.smsc_put_back)) }
                }
            }

            CapText(stringResource(S.string.smsc_message))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                FilterPill(stringResource(S.string.smsc_templates, templates.size), selected = showTemplates, onClick = {
                    showTemplates = !showTemplates
                    showFields = false
                })
                FilterPill(stringResource(S.string.smsc_fields), selected = showFields, onClick = {
                    showFields = !showFields
                    showTemplates = false
                })
            }
            if (showTemplates) {
                if (templates.isEmpty()) {
                    Text(stringResource(S.string.em_no_templates), style = At.type.bodySmall, color = c.textMuted)
                }
                templates.forEach { t ->
                    ListLine(t.name, t.subject ?: t.body.take(80), onClick = {
                        subject = (t.subject ?: t.name).take(150)
                        body = t.body
                        category = t.category
                        showTemplates = false
                    })
                }
            }
            if (showFields) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    SmsFields.all.forEach { f -> FilterPill(f, selected = false, onClick = { body = (body + f).take(20000) }) }
                }
            }
            OutlinedTextField(
                subject,
                { subject = it.take(150) },
                Modifier.fillMaxWidth(),
                label = { Text(stringResource(S.string.em_subject)) },
                singleLine = true
            )
            OutlinedTextField(
                body,
                { body = it.take(20000) },
                Modifier.fillMaxWidth().heightIn(min = 160.dp),
                label = { Text(stringResource(S.string.em_body)) }
            )
            EmailFilesRow(repo, institutionId, files, { files = it }, { uploading = it })
            p?.first?.takeIf { subject.isNotBlank() && body.isNotBlank() }?.let { f ->
                Surface(color = c.info.bg, shape = RoundedCornerShape(14.dp), modifier = Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(12.dp)) {
                        Text("${f.name} · ${f.email}", style = At.type.bodySmall, color = c.textMuted)
                        Text(f.subject, style = At.type.name, color = c.text)
                        Text(f.body, style = At.type.body, color = c.text, maxLines = 12)
                    }
                }
            }
        }
        val p = preview
        val ready = p != null && p.willGet > 0 && subject.isNotBlank() && body.isNotBlank() && !counting && !sending && !uploading
        Surface(color = c.surface, modifier = Modifier.fillMaxWidth()) {
            Row(Modifier.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    if (p == null || counting) stringResource(S.string.smsc_counting) else stringResource(S.string.smsc_people, p.willGet),
                    style = At.type.name,
                    modifier = Modifier.weight(1f)
                )
                Button(enabled = ready, onClick = { confirm = true }) { Text(stringResource(S.string.smsc_send)) }
            }
        }
    }
    if (confirm) {
        val p = preview
        AlertDialog(
            onDismissRequest = { confirm = false },
            title = { Text(stringResource(S.string.emc_confirm_q, p?.willGet ?: 0)) },
            text = {
                Text(
                    emailGroupName(group) + " · " + subject +
                        (if (files.isEmpty()) "" else "\n" + files.joinToString(", ") { it.name }) +
                        (if ((p?.later ?: 0) > 0) "\n" + stringResource(S.string.emc_later, p?.later ?: 0, p?.dailyCap ?: 0) else "")
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    confirm = false
                    sending = true
                    scope.launch {
                        val ask = buildJsonObject {
                            request().forEach { (k, v) -> put(k, v) }
                            put("files", JsonArray(files.map { JsonPrimitive(it.id) }))
                            (draft?.label?.takeIf { ids != null } ?: filterText.takeIf { ids == null && it.isNotEmpty() })
                                ?.let { put("filter_label", it.take(200)) }
                        }
                        repo.emailBulkSend(ask).onSuccess { onOpenBatch(it.batchId) }.onFailure { error = it.message }
                        sending = false
                    }
                }) { Text(stringResource(S.string.smsc_send)) }
            },
            dismissButton = { TextButton(onClick = { confirm = false }) { Text(stringResource(S.string.common_close)) } }
        )
    }
}

/** How many get it, and why the others do not. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun EmailCounts(p: EmailPreview, groupLabel: String, takenOut: Int) {
    val c = At.colors
    Text(stringResource(S.string.smsc_will_get, p.willGet, p.selected), style = At.type.name, color = c.text)
    if (p.later > 0) Text(stringResource(S.string.emc_later, p.later, p.dailyCap), style = At.type.bodySmall, color = c.warn.fg)
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        if (p.noEmail > 0) Pill(stringResource(S.string.emc_no_email, p.noEmail), c.warn, bold = false)
        if (p.stopped > 0) Pill(stringResource(S.string.emc_stopped, p.stopped), c.warn, bold = false)
        if (p.sameEmail > 0) Pill(stringResource(S.string.emc_same, p.sameEmail), c.neutral, bold = false)
        if (p.otherGroup > 0) Pill(stringResource(S.string.smsc_other_group, p.otherGroup, groupLabel), c.neutral, bold = false)
        if (takenOut > 0) Pill(stringResource(S.string.smsc_taken_out, takenOut), c.neutral, bold = false)
    }
}

@Composable
internal fun emailGroupName(g: String) = stringResource(
    when (g) {
        "not_now" -> S.string.smsc_g_not_now
        "admitted" -> S.string.smsc_g_admitted
        else -> S.string.smsc_g_active
    }
)

/** 📎 Files that go with an email: picked on the phone and put up at once. */
@Composable
internal fun EmailFilesRow(
    repo: LeadRepository,
    institutionId: String,
    files: List<EmailFile>,
    onFiles: (List<EmailFile>) -> Unit,
    onBusy: (Boolean) -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    // the list may change while a file is going up
    val current by rememberUpdatedState(files)
    val tooMuch = stringResource(S.string.emc_files_too_big)
    val badType = stringResource(S.string.emc_files_type)
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null || busy) return@rememberLauncherForActivityResult
        busy = true
        onBusy(true)
        error = null
        scope.launch {
            val got = withContext(Dispatchers.IO) { runCatching { readPicked(context, uri) } }
            val file = got.getOrNull()
            when {
                file == null -> error = got.exceptionOrNull()?.message ?: tooMuch
                file.mime !in EmailFiles.TYPES -> error = badType
                !EmailFiles.fits(current, file.bytes.size) -> error = tooMuch
                else -> repo.emailFileAdd(institutionId, file.name, file.mime, file.bytes)
                    .onSuccess { onFiles(current + EmailFile(it, file.name, file.bytes.size)) }
                    .onFailure { error = it.message }
            }
            busy = false
            onBusy(false)
        }
    }
    EmailFilesView(files, busy, error, onAdd = { pick.launch(EmailFiles.TYPES.toTypedArray()) }, onRemove = { f -> onFiles(files - f) })
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun EmailFilesView(files: List<EmailFile>, busy: Boolean, error: String?, onAdd: () -> Unit, onRemove: (EmailFile) -> Unit) {
    val c = At.colors
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            files.forEach { f ->
                val name = if (f.name.length > 24) f.name.take(14) + "…" + f.name.takeLast(8) else f.name
                FilterPill("$name · ${maxOf(1, f.size / 1024)} KB", selected = true, icon = AtIcons.X, onClick = { onRemove(f) })
            }
            if (files.size < EmailFiles.MAX_FILES) {
                FilterPill(
                    stringResource(if (busy) S.string.emc_files_busy else S.string.emc_files_add),
                    selected = false,
                    icon = AtIcons.Plus,
                    onClick = { if (!busy) onAdd() }
                )
            }
        }
        Text(
            error ?: stringResource(S.string.emc_files_hint),
            style = At.type.bodySmall,
            color = if (error ==
                null
            ) {
                c.textMuted
            } else {
                c.danger.fg
            }
        )
    }
}

private class Picked(val name: String, val mime: String, val bytes: ByteArray)

/** Reads a picked file; null when it is bigger than an email may carry. */
private fun readPicked(context: Context, uri: Uri): Picked? {
    val resolver = context.contentResolver
    val name = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
        if (it.moveToFirst()) it.getString(0) else null
    }
    val out = java.io.ByteArrayOutputStream()
    resolver.openInputStream(uri)?.use { input ->
        val buf = ByteArray(65536)
        while (true) {
            val n = input.read(buf)
            if (n < 0) break
            out.write(buf, 0, n)
            if (out.size() > EmailFiles.MAX_BYTES) return null
        }
    }
    return Picked(name ?: "file", resolver.getType(uri).orEmpty(), out.toByteArray())
}

/** Emails to many leads so far; reloads while some are waiting. */
@Composable
fun EmailHistoryScreen(repo: LeadRepository, zone: ZoneId, onOpen: (String) -> Unit, onBack: () -> Unit) {
    val c = At.colors
    var list by remember { mutableStateOf<List<EmailBatch>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = onBack)
    LaunchedEffect(Unit) {
        while (true) {
            repo.emailBatches().onSuccess { list = it }.onFailure { error = it.message }
            if (list?.any { it.waiting > 0 } != true) break
            delay(20_000)
        }
    }
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.emc_history), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            val l = list
            when {
                l == null && error == null -> Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator()
                }
                l.isNullOrEmpty() -> Text(stringResource(S.string.emc_history_empty), style = At.type.body, color = c.textMuted)
                else -> l.forEach { b -> EmailBatchCard(b, zone, onClick = { onOpen(b.id) }) }
            }
        }
    }
}

@Composable
internal fun EmailBatchCard(b: EmailBatch, zone: ZoneId, onClick: (() -> Unit)?) {
    val c = At.colors
    AtCard(Modifier.fillMaxWidth(), onClick = onClick) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(b.subject, style = At.type.name, color = c.text, maxLines = 2)
            Text(
                listOfNotNull(emailGroupName(b.group), b.filterLabel).joinToString(" · "),
                style = At.type.bodySmall,
                color = c.textMuted
            )
            Text(b.body, style = At.type.body, color = c.textBody, maxLines = if (onClick == null) 12 else 2)
            if (b.files.isNotEmpty()) Text("📎 " + b.files.joinToString(", "), style = At.type.bodySmall, color = c.textMuted)
            Text(
                buildString {
                    append("✅ ${b.sent}")
                    if (b.delivered > 0) append("  📬 ${b.delivered}")
                    if (b.opened > 0) append("  👁 ${b.opened}")
                    if (b.clicked > 0) append("  🔗 ${b.clicked}")
                    if (b.bounced > 0) append("  ⚠ ${b.bounced}")
                    if (b.failed > 0) append("  ❌ ${b.failed}")
                    if (b.cancelled > 0) append("  ⏹ ${b.cancelled}")
                    if (b.waiting > 0) append("  ⏳ ${b.waiting}")
                },
                style = At.type.body
            )
            Text(listOfNotNull(b.by, LeadTime.dayTime(b.at, zone)).joinToString(" · "), style = At.type.bodySmall, color = c.textMuted)
        }
    }
}

/** One email to many leads: counts, Stop the rest, and every address. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun EmailBatchScreen(repo: LeadRepository, zone: ZoneId, id: String, onOpenLead: (String) -> Unit, onBack: () -> Unit) {
    val c = At.colors
    val scope = rememberCoroutineScope()
    var b by remember { mutableStateOf<EmailBatch?>(null) }
    var filter by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var note by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    val stoppedText = stringResource(S.string.emc_stopped_n)
    BackHandler(onBack = onBack)
    LaunchedEffect(id, filter, reload) {
        while (true) {
            repo.emailBatch(id, filter).onSuccess { b = it }.onFailure { error = it.message }
            if ((b?.waiting ?: 0) == 0) break
            delay(15_000)
        }
    }
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.emc_detail), onBack = onBack)
        val x = b
        if (x == null) {
            error?.let { Banner(it, c.danger, Modifier.padding(16.dp), icon = AtIcons.TriangleAlert) }
                ?: Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Column
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            note?.let { Banner(it, c.ok, icon = AtIcons.Check) }
            EmailBatchCard(x, zone, onClick = null)
            if (x.waiting > 0) {
                FilterPill(stringResource(S.string.smsc_stop_rest), selected = false, icon = AtIcons.X, onClick = {
                    scope.launch {
                        repo.emailBatchCancel(id).onSuccess {
                            note = stoppedText.format(it)
                            reload++
                        }.onFailure { error = it.message }
                    }
                })
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                listOfNotNull(
                    null to stringResource(S.string.smsc_all),
                    "sent" to stringResource(S.string.smsc_st_sent) + " ${x.sent}",
                    ("opened" to stringResource(S.string.emh_st_opened) + " ${x.opened}").takeIf { x.opened > 0 },
                    ("clicked" to stringResource(S.string.emh_st_clicked) + " ${x.clicked}").takeIf { x.clicked > 0 },
                    ("bounced" to stringResource(S.string.emh_st_bounced) + " ${x.bounced}").takeIf { x.bounced > 0 },
                    "failed" to stringResource(S.string.smsc_st_failed) + " ${x.failed}",
                    "waiting" to stringResource(S.string.smsc_st_waiting) + " ${x.waiting}",
                    "cancelled" to stringResource(S.string.smsc_st_stopped) + " ${x.cancelled}"
                ).forEach { (k, label) -> FilterPill(label, selected = filter == k, onClick = { filter = k }) }
            }
            x.rows.forEach { r ->
                val leadId = r.leadId
                ListLine(
                    r.name ?: r.email,
                    listOfNotNull(
                        emailStateText(r.status, r.delivery, r.openedAt != null, r.clickedAt != null),
                        r.email,
                        LeadTime.dayTime(
                            r.notBefore?.takeIf {
                                r.status == "queued"
                            } ?: r.at,
                            zone
                        )
                    ).joinToString(" · ") +
                        ((r.error ?: r.deliveryNote)?.let { "\n$it" } ?: ""),
                    onClick = leadId?.let { { onOpenLead(it) } }
                )
            }
        }
    }
}
