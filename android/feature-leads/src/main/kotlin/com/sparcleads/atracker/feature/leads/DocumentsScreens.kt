package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.DocBlock
import com.sparcleads.atracker.core.model.DocTemplate
import com.sparcleads.atracker.core.model.DocTemplates
import com.sparcleads.atracker.core.model.LeadDocuments
import com.sparcleads.atracker.core.model.LeadSelection
import com.sparcleads.atracker.core.model.NumberPattern
import com.sparcleads.atracker.core.model.NumberPatterns
import com.sparcleads.atracker.core.model.latinDigits
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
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
import java.time.ZoneId
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.put

internal fun docTypeText(t: String) = when (t) {
    "receipt" -> S.string.doc_t_receipt
    "refund", "refund_receipt" -> S.string.doc_t_refund
    "admit_card" -> S.string.doc_t_admit_card
    "offer_letter" -> S.string.doc_t_offer
    "admission_confirmation" -> S.string.doc_t_confirmation
    "waitlist_letter" -> S.string.doc_t_waitlist
    else -> S.string.doc_t_seat_offer
}

private fun scopeText(s: String) = when (s) {
    "never" -> S.string.num_scope_never
    "course" -> S.string.num_scope_course
    "year_course" -> S.string.num_scope_year_course
    else -> S.string.num_scope_year
}

// ---------------------------------------------------------------- Settings → Number patterns (§3.15)

@Composable
fun NumberPatternsScreen(repo: LeadRepository, onBack: () -> Unit) {
    var data by remember { mutableStateOf<NumberPatterns?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var editing by remember { mutableStateOf<NumberPattern?>(null) }
    BackHandler(onBack = onBack)
    LaunchedEffect(reload) { repo.numberPatterns().onSuccess { data = it }.onFailure { error = it.message } }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.num_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Text(stringResource(S.string.num_hint), style = At.type.bodySmall, color = c.textMuted)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            val d = data
            if (d == null) {
                if (error ==
                    null
                ) {
                    Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                }
                return@Column
            }
            RowGroup(
                rows = d.rows.map<NumberPattern, @Composable () -> Unit> { r ->
                    {
                        ListLine(
                            title = stringResource(docTypeText(r.docType)),
                            sub = r.pattern + " · " + stringResource(if (r.custom) scopeText(r.scope) else S.string.num_builtin),
                            onClick = if (d.canEdit) ({ editing = r }) else null
                        ) { if (d.canEdit) Icon(AtIcons.ChevronRight, null, tint = c.textMuted) }
                    }
                }
            )
        }
    }
    editing?.let { r ->
        NumberPatternSheet(repo, r, onDone = {
            editing = null
            reload++
        }, onDismiss = { editing = null })
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun NumberPatternSheet(repo: LeadRepository, r: NumberPattern, onDone: () -> Unit, onDismiss: () -> Unit) {
    val scope = rememberCoroutineScope()
    var pattern by remember { mutableStateOf(r.pattern) }
    var counter by remember { mutableStateOf(r.scope) }
    var start by remember { mutableStateOf(r.startValue.toString()) }
    var reserved by remember { mutableStateOf(r.reserved.joinToString(", ") { "${it[0]}-${it[1]}" }) }
    var preview by remember { mutableStateOf<List<String>>(emptyList()) }
    var problem by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    fun ranges(): List<Pair<Long, Long>>? = reserved.split(',').map { it.trim() }.filter { it.isNotEmpty() }.map { part ->
        val bits = part.split('-').map { it.trim().toLongOrNull() ?: return null }
        if (bits.size == 1) {
            bits[0] to bits[0]
        } else if (bits.size == 2) {
            bits[0] to bits[1]
        } else {
            return null
        }
    }
    fun row(): JsonObject? {
        val rs = ranges() ?: return null
        return buildJsonObject {
            put("pattern", pattern.trim())
            put("scope", counter)
            put("start_value", start.toLongOrNull() ?: 1L)
            put(
                "reserved",
                buildJsonArray {
                    rs.forEach { (a, b) ->
                        add(
                            buildJsonArray {
                                add(kotlinx.serialization.json.JsonPrimitive(a))
                                add(kotlinx.serialization.json.JsonPrimitive(b))
                            }
                        )
                    }
                }
            )
        }
    }
    LaunchedEffect(pattern, counter, start, reserved) {
        kotlinx.coroutines.delay(350)
        val body = row()
        if (body == null) {
            problem = null
            preview = emptyList()
            return@LaunchedEffect
        }
        repo.numberPreview(r.docType, body).onSuccess {
            problem = it.problem
            preview = it.next
        }.onFailure { problem = it.message }
    }
    AtSheet(
        title = stringResource(docTypeText(r.docType)),
        subtitle = stringResource(S.string.num_sheet_sub),
        onDismiss = onDismiss,
        buttons = {
            if (r.custom) {
                OutlinedButton(onClick = {
                    busy = true
                    scope.launch {
                        repo.saveNumberPattern(r.docType, null).onSuccess { onDone() }.onFailure { problem = it.message }
                        busy = false
                    }
                }, enabled = !busy) { Text(stringResource(S.string.num_builtin_back)) }
            } else {
                OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            }
            Button(enabled = !busy && problem == null && ranges() != null && pattern.isNotBlank(), onClick = {
                busy = true
                scope.launch {
                    repo.saveNumberPattern(r.docType, row()).onSuccess { onDone() }.onFailure { problem = it.message }
                    busy = false
                }
            }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        OutlinedTextField(
            value = pattern,
            onValueChange = { pattern = it.take(40) },
            label = { Text(stringResource(S.string.num_pattern)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf("{YYYY}", "{YY}", "{SESSION}", "{CODE}", "{0000}", "{CHECK}", "-", "/").forEach { tok ->
                FilterPill(tok, selected = false, onClick = { if ((pattern + tok).length <= 40) pattern += tok })
            }
        }
        Text(stringResource(S.string.num_tokens_hint), style = At.type.bodySmall, color = At.colors.textMuted)
        CapText(stringResource(S.string.num_scope))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf("year", "never", "course", "year_course").forEach { s ->
                FilterPill(stringResource(scopeText(s)), selected = counter == s, onClick = { counter = s })
            }
        }
        OutlinedTextField(
            value = start,
            onValueChange = { t -> start = t.latinDigits().filter { it.isDigit() }.take(8) },
            label = { Text(stringResource(S.string.num_start)) },
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
            modifier = Modifier.fillMaxWidth()
        )
        OutlinedTextField(
            value = reserved,
            onValueChange = { reserved = it.take(200) },
            label = { Text(stringResource(S.string.num_reserved)) },
            placeholder = { Text("100-199, 500") },
            isError = ranges() == null,
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        problem?.let { Banner(it, At.colors.danger, icon = AtIcons.TriangleAlert) }
        if (preview.isNotEmpty()) {
            CapText(stringResource(S.string.num_preview))
            Text(preview.joinToString("\n"), style = At.type.name)
            Text(stringResource(S.string.num_preview_hint), style = At.type.bodySmall, color = At.colors.textMuted)
        }
    }
}

// ---------------------------------------------------------------- Settings → Documents (§3.16)

@Composable
fun DocumentTemplatesScreen(repo: LeadRepository, onBack: () -> Unit) {
    var data by remember { mutableStateOf<DocTemplates?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var editing by remember { mutableStateOf<DocTemplate?>(null) }
    LaunchedEffect(reload) { repo.documentTemplates().onSuccess { data = it }.onFailure { error = it.message } }
    val d = data
    val open = editing
    if (d != null && open != null) {
        DocumentEditor(repo, open, d.variables, onDone = {
            editing = null
            reload++
        }, onBack = { editing = null })
        return
    }
    BackHandler(onBack = onBack)
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.doc_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Text(stringResource(S.string.doc_hint), style = At.type.bodySmall, color = c.textMuted)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            if (d == null) {
                if (error ==
                    null
                ) {
                    Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                }
                return@Column
            }
            RowGroup(
                rows = d.rows.map<DocTemplate, @Composable () -> Unit> { t ->
                    {
                        ListLine(
                            title = stringResource(docTypeText(t.docType)) + " · " + if (t.language == "bn") "বাংলা" else "English",
                            sub =
                            t.page + " · " + stringResource(
                                if (t.custom) S.string.doc_published_v else S.string.doc_builtin,
                                t.version
                            ),
                            onClick = if (d.canEdit) ({ editing = t }) else null
                        ) { if (d.canEdit) Icon(AtIcons.ChevronRight, null, tint = c.textMuted) }
                    }
                }
            )
        }
    }
}

private val blockTypes = listOf("header", "text", "table", "qr", "signature", "footer", "spacer")

private fun blockText(t: String) = when (t) {
    "header" -> S.string.doc_b_header
    "text" -> S.string.doc_b_text
    "table" -> S.string.doc_b_table
    "qr" -> S.string.doc_b_qr
    "signature" -> S.string.doc_b_signature
    "footer" -> S.string.doc_b_footer
    else -> S.string.doc_b_spacer
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun DocumentEditor(repo: LeadRepository, t: DocTemplate, variables: List<String>, onDone: () -> Unit, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var page by remember { mutableStateOf(t.page) }
    var copies by remember { mutableIntStateOf(t.copies) }
    var blocks by remember { mutableStateOf(t.blocks) }
    var editing by remember { mutableStateOf<Int?>(null) }
    var adding by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = onBack)
    val c = At.colors
    fun save(reset: Boolean) {
        busy = true
        error = null
        scope.launch {
            val row = if (reset) {
                null
            } else {
                buildJsonObject {
                    put("page", page)
                    put("copies", copies)
                    put("blocks", Json.encodeToJsonElement(blocks))
                }
            }
            repo.saveDocumentTemplate(t.docType, t.language, row).onSuccess { onDone() }.onFailure { error = it.message }
            busy = false
        }
    }
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(
            stringResource(docTypeText(t.docType)),
            onBack = onBack,
            subtitle = if (t.language == "bn") "বাংলা" else "English"
        )
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            CapText(stringResource(S.string.doc_page))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf("A4", "A5", "80mm").forEach { p -> FilterPill(p, selected = page == p, onClick = { page = p }) }
            }
            RowGroup(
                rows = listOf<@Composable () -> Unit>({
                    Toggle(stringResource(S.string.doc_two_copies), copies == 2, stringResource(S.string.doc_two_copies_hint)) {
                        copies = if (it) 2 else 1
                    }
                })
            )
            CapText(stringResource(S.string.doc_blocks))
            blocks.forEachIndexed { i, b ->
                AtCard {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(stringResource(blockText(b.type)), style = At.type.name)
                            val sub = when (b.type) {
                                "text", "footer" -> b.text.orEmpty().take(80)
                                "table" -> b.table.orEmpty()
                                else -> ""
                            }
                            if (sub.isNotEmpty()) Text(sub, style = At.type.bodySmall, color = c.textMuted, maxLines = 2)
                        }
                        IconAction(AtIcons.ChevronUp, stringResource(S.string.doc_up), {
                            blocks = blocks.toMutableList().apply { add(i - 1, removeAt(i)) }
                        }, enabled = i > 0)
                        IconAction(AtIcons.ChevronDown, stringResource(S.string.doc_down), {
                            blocks = blocks.toMutableList().apply { add(i + 1, removeAt(i)) }
                        }, enabled = i < blocks.size - 1)
                        if (b.type in
                            listOf("text", "footer", "table")
                        ) {
                            IconAction(AtIcons.Pencil, stringResource(S.string.doc_edit), { editing = i })
                        }
                        IconAction(AtIcons.Trash2, stringResource(S.string.doc_remove), {
                            blocks = blocks.filterIndexed { j, _ -> j != i }
                        }, enabled = blocks.size > 1)
                    }
                }
            }
            if (blocks.size < 40) {
                AtButton(stringResource(S.string.doc_add_block), {
                    adding = true
                }, Modifier.fillMaxWidth(), kind = ButtonKind.Outline, icon = AtIcons.Plus, compact = true)
            }
            if (t.custom) {
                AtButton(stringResource(S.string.doc_reset), {
                    save(true)
                }, Modifier.fillMaxWidth(), kind = ButtonKind.Outline, enabled = !busy, compact = true)
            }
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
        }
        BottomActionBar {
            AtButton(stringResource(S.string.doc_publish), { save(false) }, Modifier.weight(1f), enabled = !busy)
        }
    }
    if (adding) {
        AtSheet(title = stringResource(S.string.doc_add_block), onDismiss = { adding = false }) {
            blockTypes.forEach { type ->
                ListLine(title = stringResource(blockText(type)), sub = null, onClick = {
                    blocks = blocks + when (type) {
                        "text" -> DocBlock("text", text = "")
                        "footer" -> DocBlock("footer", text = "{institute}")
                        "table" -> DocBlock("table", table = "totals")
                        else -> DocBlock(type)
                    }
                    adding = false
                    if (type in listOf("text", "footer", "table")) editing = blocks.size - 1
                })
            }
        }
    }
    editing?.let { i ->
        blocks.getOrNull(i)?.let { b ->
            BlockSheet(b, variables, onSave = { nb ->
                blocks = blocks.mapIndexed { j, x -> if (j == i) nb else x }
                editing = null
            }, onDismiss = { editing = null })
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun BlockSheet(b: DocBlock, variables: List<String>, onSave: (DocBlock) -> Unit, onDismiss: () -> Unit) {
    var text by remember { mutableStateOf(b.text.orEmpty()) }
    var table by remember { mutableStateOf(b.table ?: "totals") }
    var align by remember { mutableStateOf(b.align ?: "start") }
    var size by remember { mutableStateOf(b.size ?: "body") }
    var bold by remember { mutableStateOf(b.bold == true) }
    val unknown = Regex("""\{([^{}]*)\}""").findAll(text).map { it.groupValues[1] }.filter { it !in variables }.toList()
    AtSheet(
        title = stringResource(blockText(b.type)),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = unknown.isEmpty(), onClick = {
                onSave(
                    if (b.type == "table") {
                        b.copy(table = table)
                    } else {
                        b.copy(text = text, align = align, size = size, bold = bold)
                    }
                )
            }) { Text(stringResource(S.string.common_ok)) }
        }
    ) {
        if (b.type == "table") {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(
                    "totals" to S.string.doc_tbl_totals,
                    "payments" to S.string.doc_tbl_payments,
                    "fees" to S.string.doc_tbl_fees
                ).forEach { (k, l) ->
                    FilterPill(stringResource(l), selected = table == k, onClick = { table = k })
                }
            }
            return@AtSheet
        }
        OutlinedTextField(
            value = text,
            onValueChange = { text = it.take(2000) },
            label = { Text(stringResource(S.string.doc_b_text)) },
            minLines = 3,
            isError = unknown.isNotEmpty(),
            modifier = Modifier.fillMaxWidth()
        )
        if (unknown.isNotEmpty()) {
            Text(
                stringResource(
                    S.string.doc_unknown_var,
                    unknown.joinToString(", ") {
                        "{$it}"
                    }
                ),
                style = At.type.bodySmall,
                color = At.colors.danger.fg
            )
        }
        CapText(stringResource(S.string.doc_vars))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            variables.forEach { v -> FilterPill("{$v}", selected = false, onClick = { if (text.length < 1980) text += "{$v}" }) }
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf("start" to "⇤", "center" to "↔", "end" to "⇥").forEach { (k, l) ->
                FilterPill(l, selected = align == k, onClick = {
                    align =
                        k
                })
            }
            listOf(
                "title" to S.string.doc_size_title,
                "body" to S.string.doc_size_body,
                "small" to S.string.doc_size_small
            ).forEach { (k, l) ->
                FilterPill(stringResource(l), selected = size == k, onClick = { size = k })
            }
            FilterPill(stringResource(S.string.doc_bold), selected = bold, onClick = { bold = !bold })
        }
    }
}

// ---------------------------------------------------------------- the lead page

/** The lead page's documents: print a letter or admit card, and the ones already given (§3.16). */
@Composable
internal fun LeadDocumentsCard(
    repo: LeadRepository,
    leadId: String,
    admitted: Boolean,
    refreshKey: Any?,
    zone: ZoneId,
    verifyBase: String?
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var docs by remember { mutableStateOf<LeadDocuments?>(null) }
    var selection by remember { mutableStateOf<LeadSelection?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var picking by remember { mutableStateOf(false) }
    LaunchedEffect(leadId, refreshKey, reload) {
        repo.leadDocuments(leadId).onSuccess { docs = it }
        repo.leadSelection(leadId).onSuccess { selection = it }
    }
    val chooser = stringResource(S.string.doc_share)
    fun print(type: String, ref: String?) {
        busy = true
        error = null
        picking = false
        scope.launch {
            repo.issueDocument(type, leadId, ref).onSuccess { d ->
                runCatching { DocumentPdf.share(context, DocumentPdf.write(context, d, verifyBase), chooser) }.onFailure {
                    error =
                        it.message
                }
                reload++
            }.onFailure { error = it.message }
            busy = false
        }
    }
    val c = At.colors
    AtCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(AtIcons.FileText, null, Modifier.size(20.dp), tint = c.textMuted)
            Text(stringResource(S.string.doc_card_title), style = At.type.name, modifier = Modifier.weight(1f))
            AtButton(stringResource(S.string.doc_print), {
                picking = true
            }, kind = ButtonKind.Outline, icon = AtIcons.FilePlus, enabled = !busy, compact = true)
        }
        error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
        docs?.rows?.forEach { d ->
            ListLine(
                title = stringResource(docTypeText(d.docType)) + " · " + d.number,
                sub = listOfNotNull(LeadTime.dayTime(d.issuedAt, zone), d.issuedBy).joinToString(" · "),
                onClick = if (busy) null else ({ print(d.docType, d.paymentId ?: d.testId) })
            ) {
                if (d.status == "void") Pill(stringResource(S.string.doc_void), c.danger)
                if (d.status == "valid" && docs?.canVoid == true && d.paymentId == null) {
                    IconAction(AtIcons.Ban, stringResource(S.string.doc_void_action), {
                        scope.launch { repo.voidDocument(d.id).onSuccess { reload++ }.onFailure { error = it.message } }
                    })
                }
            }
        }
        if (docs?.rows.isNullOrEmpty()) Text(stringResource(S.string.doc_none), style = At.type.bodySmall, color = c.textMuted)
    }
    if (picking) {
        AtSheet(title = stringResource(S.string.doc_print), subtitle = stringResource(S.string.doc_print_sub), onDismiss = {
            picking = false
        }) {
            selection?.tests?.forEach { t ->
                ListLine(title = stringResource(S.string.doc_t_admit_card) + " · " + t.name, sub = t.admitCardNo, onClick = {
                    print("admit_card", t.testId)
                })
            }
            buildList {
                add("offer_letter")
                if (admitted) add("admission_confirmation")
                add("waitlist_letter")
                add("seat_offer_letter")
            }.forEach { type ->
                ListLine(title = stringResource(docTypeText(type)), sub = null, onClick = { print(type, null) })
            }
        }
    }
}
