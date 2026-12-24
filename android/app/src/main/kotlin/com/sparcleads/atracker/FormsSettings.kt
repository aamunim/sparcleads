package com.sparcleads.atracker

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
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
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.BlockList
import com.sparcleads.atracker.core.model.CustomFields
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.model.FieldDraft
import com.sparcleads.atracker.core.model.FieldOption
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSearchField
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.NavRow
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.shared.BdMobile
import kotlinx.coroutines.launch

// Settings → Forms & fields (D229): the institution's own lead fields and the block list.

/** The Settings hub tiles that open a screen in this file. */
internal val FORMS_TILES = setOf("fields", "blocklist", "forms")

private fun bn() = java.util.Locale.getDefault().language == "bn"

private fun typeName(type: String): Int = when (type) {
    "text" -> S.string.ff_t_text
    "long_text" -> S.string.ff_t_long_text
    "integer" -> S.string.ff_t_integer
    "decimal" -> S.string.ff_t_decimal
    "currency" -> S.string.ff_t_currency
    "date" -> S.string.ff_t_date
    "yes_no" -> S.string.ff_t_yes_no
    "dropdown" -> S.string.ff_t_dropdown
    "multi_select" -> S.string.ff_t_multi_select
    "rating" -> S.string.ff_t_rating
    "phone" -> S.string.ff_t_phone
    "email" -> S.string.ff_t_email
    "url" -> S.string.ff_t_url
    "file" -> S.string.ff_t_file
    "photo" -> S.string.ff_t_photo
    "formula" -> S.string.ff_t_formula
    else -> S.string.ff_t_other
}

private fun typeMark(type: String): String = when (type) {
    "text" -> "Aa"
    "long_text" -> "¶"
    "integer" -> "12"
    "decimal" -> "1.5"
    "currency" -> "৳"
    "date" -> "31"
    "yes_no" -> "✓"
    "dropdown" -> "▾"
    "multi_select" -> "☰"
    "rating" -> "★"
    "phone" -> "☎"
    "email" -> "@"
    "url" -> "↗"
    "file" -> "▤"
    "photo" -> "▣"
    "formula" -> "ƒ"
    else -> "•"
}

// ------------------------------------------------------------------------------------------- Field list

@Composable
fun FieldsScreen(leads: LeadRepository, onBack: () -> Unit) {
    var rows by remember { mutableStateOf<List<FieldDef>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var editing by remember { mutableStateOf<FieldDraft?>(null) }
    var busy by remember { mutableStateOf(false) }
    var editError by remember { mutableStateOf<String?>(null) }
    var tries by remember { mutableIntStateOf(0) }
    // a tab per record type (D258)
    var entity by remember { mutableStateOf("lead") }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tries, entity) {
        rows = null
        leads.fieldsList(entity).onSuccess {
            rows = it
            error = null
        }.onFailure { error = it.message }
    }
    val draft = editing
    if (draft != null) {
        val original = rows?.firstOrNull { it.id == draft.id }
        val back = {
            editing = null
            editError = null
        }
        BackHandler(onBack = back)
        FieldEditBody(
            draft = draft,
            original = original,
            entity = entity,
            fields = rows.orEmpty(),
            busy = busy,
            error = editError,
            onChange = { editing = it },
            onSave = {
                val all = rows.orEmpty()
                val d = if (draft.id == null) {
                    draft.copy(
                        key = CustomFields.keyFrom(draft.labelEn, all.map { it.key }.toSet()),
                        sort = (all.maxOfOrNull { it.sort } ?: 0) + 1
                    )
                } else {
                    draft
                }
                busy = true
                editError = null
                scope.launch {
                    leads.saveField(entity, d, all).onSuccess {
                        back()
                        tries++
                    }.onFailure { editError = it.message }
                    busy = false
                }
            },
            onArchive = { archived ->
                val id = draft.id ?: return@FieldEditBody
                busy = true
                scope.launch {
                    leads.archiveField(id, archived).onSuccess {
                        back()
                        tries++
                    }.onFailure { editError = it.message }
                    busy = false
                }
            },
            onDelete = {
                val id = draft.id ?: return@FieldEditBody
                busy = true
                scope.launch {
                    leads.deleteField(id).onSuccess {
                        back()
                        tries++
                    }.onFailure { editError = it.message }
                    busy = false
                }
            },
            onBack = back
        )
        return
    }
    BackHandler(onBack = onBack)
    FieldsBody(
        rows = rows,
        error = error,
        entity = entity,
        onEntity = { entity = it },
        onAdd = { editing = FieldDraft() },
        onOpen = { editing = FieldDraft.from(it) },
        onMove = { f, up ->
            val active = rows.orEmpty().filter { !it.archived }.toMutableList()
            val i = active.indexOfFirst { it.id == f.id }
            val j = if (up) i - 1 else i + 1
            if (i >= 0 && j in active.indices) {
                val moved = active.removeAt(i)
                active.add(j, moved)
                rows = active.mapIndexed { n, d -> d.copy(sort = n + 1) } + rows.orEmpty().filter { it.archived }
                scope.launch { leads.fieldsReorder(entity, active.map { it.id }).onFailure { error = it.message } }
            }
        },
        onRetry = { tries++ },
        onBack = onBack
    )
}

@Composable
internal fun FieldsBody(
    rows: List<FieldDef>?,
    error: String?,
    entity: String = "lead",
    onEntity: (String) -> Unit = {},
    onAdd: () -> Unit,
    onOpen: (FieldDef) -> Unit,
    onMove: (FieldDef, Boolean) -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    val bangla = bn()
    val active = rows?.filter { !it.archived }.orEmpty()
    val archived = rows?.filter { it.archived }.orEmpty()
    AtScreen(
        stringResource(S.string.ff_fields_title),
        onBack = onBack,
        subtitle = rows?.let { stringResource(S.string.ff_fields_sub, active.size) },
        bottomBar = {
            BottomActionBar { AtButton(stringResource(S.string.ff_field_add), onAdd, Modifier.weight(1f), icon = AtIcons.Plus) }
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            Segmented(
                listOf(
                    "lead" to stringResource(S.string.ff_ent_lead),
                    "student" to stringResource(S.string.ff_ent_student),
                    "guardian" to stringResource(S.string.ff_ent_guardian),
                    "payment" to stringResource(S.string.ff_ent_payment)
                ),
                entity,
                onEntity
            )
            Text(
                stringResource(
                    when (entity) {
                        "student" -> S.string.ff_note_student
                        "guardian" -> S.string.ff_note_guardian
                        "payment" -> S.string.ff_note_payment
                        else -> S.string.ff_fields_note
                    }
                ),
                style = At.type.bodySmall,
                color = c.textMuted
            )
            if (error != null) SetLoadFailed(error, onRetry)
            if (rows == null && error == null) SetLoading()
            if (rows != null && rows.isEmpty()) {
                AtCard {
                    Text(stringResource(S.string.ff_fields_empty), style = At.type.name, color = c.text)
                    Text(stringResource(S.string.ff_fields_empty_sub), style = At.type.bodySmall, color = c.textMuted)
                }
            }
            if (active.isNotEmpty()) {
                RowGroup(
                    rows = active.mapIndexed<FieldDef, @Composable () -> Unit> { i, f ->
                        {
                            FieldRow(f, bangla, first = i == 0, last = i == active.lastIndex, onOpen = {
                                onOpen(f)
                            }, onMove = { onMove(f, it) })
                        }
                    }
                )
            }
            if (archived.isNotEmpty()) {
                CapText(stringResource(S.string.ff_archived))
                RowGroup(
                    rows = archived.map<FieldDef, @Composable () -> Unit> { f ->
                        { FieldRow(f, bangla, first = true, last = true, onOpen = { onOpen(f) }, onMove = null) }
                    }
                )
                Text(stringResource(S.string.ff_archived_note), style = At.type.caption, color = c.textMuted)
            }
        }
    }
}

@Composable
private fun FieldRow(f: FieldDef, bangla: Boolean, first: Boolean, last: Boolean, onOpen: () -> Unit, onMove: ((Boolean) -> Unit)?) {
    val c = At.colors
    val bits = buildList {
        add(stringResource(typeName(f.type)))
        if (f.type in CustomFields.CHOICE_TYPES) add(stringResource(S.string.ff_n_choices, f.options.size))
        if (f.required) add(stringResource(S.string.ff_required_short))
        if (f.showOnCard) add(stringResource(S.string.ff_on_card_short))
        f.used?.takeIf { it > 0 }?.let { add(stringResource(S.string.ff_used, it)) }
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        NavRow(
            f.label(bangla),
            Modifier.weight(1f),
            subtitle = bits.joinToString(" · "),
            badge = typeMark(f.type),
            tone = if (f.archived) c.neutral else c.info,
            onClick = onOpen
        )
        if (onMove != null) {
            Column {
                IconButton(onClick = { onMove(true) }, enabled = !first) {
                    Icon(AtIcons.ChevronUp, stringResource(S.string.ff_move_up), tint = if (first) c.outline else c.textMuted)
                }
                IconButton(onClick = { onMove(false) }, enabled = !last) {
                    Icon(AtIcons.ChevronDown, stringResource(S.string.ff_move_down), tint = if (last) c.outline else c.textMuted)
                }
            }
        }
    }
}

// ------------------------------------------------------------------------------------------- Field editor

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun FieldEditBody(
    draft: FieldDraft,
    original: FieldDef?,
    entity: String = "lead",
    fields: List<FieldDef> = emptyList(),
    busy: Boolean,
    error: String?,
    onChange: (FieldDraft) -> Unit,
    onSave: () -> Unit,
    onArchive: (Boolean) -> Unit,
    onDelete: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    val isNew = draft.id == null
    val problem = draft.problem(fields)
    var confirmDelete by remember { mutableStateOf(false) }
    AtScreen(
        stringResource(if (isNew) S.string.ff_field_new else S.string.ff_field_edit),
        onBack = onBack,
        subtitle = stringResource(S.string.ff_lead),
        bottomBar = {
            BottomActionBar {
                AtButton(stringResource(S.string.common_cancel), onBack, Modifier.weight(1f), kind = ButtonKind.Outline)
                AtButton(stringResource(S.string.common_save), onSave, Modifier.weight(1f), enabled = !busy && problem == null)
            }
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
            CapText(stringResource(S.string.ff_type))
            if (isNew) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    CustomFields.kindsFor(entity).forEach { t ->
                        FilterPill(
                            typeMark(t) + "  " + stringResource(typeName(t)),
                            draft.type == t,
                            { onChange(draft.copy(type = t)) }
                        )
                    }
                }
                Text(stringResource(S.string.ff_type_note), style = At.type.caption, color = c.textMuted)
            } else {
                AtCard {
                    Text(typeMark(draft.type) + "  " + stringResource(typeName(draft.type)), style = At.type.name, color = c.text)
                    Text(stringResource(S.string.ff_key, draft.key), style = At.type.bodySmall, color = c.textMuted)
                    Text(stringResource(S.string.ff_type_fixed), style = At.type.caption, color = c.textMuted)
                }
            }
            SetField(
                stringResource(S.string.ff_label_bn),
                draft.labelBn,
                { onChange(draft.copy(labelBn = it.take(60))) },
                error = draft.labelBn.isBlank() && draft.labelEn.isNotBlank()
            )
            SetField(
                stringResource(S.string.ff_label_en),
                draft.labelEn,
                { onChange(draft.copy(labelEn = it.take(60))) },
                hint = if (isNew && draft.labelEn.isNotBlank()) {
                    stringResource(S.string.ff_key, CustomFields.keyFrom(draft.labelEn, emptySet()))
                } else {
                    null
                },
                error = draft.labelEn.isBlank() && draft.labelBn.isNotBlank()
            )
            if (draft.type in CustomFields.CHOICE_TYPES) {
                CapText(stringResource(S.string.ff_choices))
                AtCard {
                    draft.options.forEachIndexed { i, o ->
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            OutlinedTextField(
                                value = o.labelBn,
                                onValueChange = { v ->
                                    onChange(draft.copy(options = draft.options.replace(i, o.copy(labelBn = v.take(60)))))
                                },
                                label = { Text(stringResource(S.string.ff_choice_bn)) },
                                singleLine = true,
                                modifier = Modifier.weight(1f)
                            )
                            OutlinedTextField(
                                value = o.labelEn,
                                onValueChange = { v ->
                                    onChange(draft.copy(options = draft.options.replace(i, o.copy(labelEn = v.take(60)))))
                                },
                                label = { Text(stringResource(S.string.ff_choice_en)) },
                                singleLine = true,
                                modifier = Modifier.weight(1f)
                            )
                            IconButton(onClick = { onChange(draft.copy(options = draft.options.filterIndexed { n, _ -> n != i })) }) {
                                Icon(AtIcons.X, stringResource(S.string.ff_choice_remove), tint = c.danger.fg)
                            }
                        }
                    }
                    TextButton(onClick = {
                        val key = CustomFields.optionKey("choice", draft.options.map { it.key }.toSet())
                        onChange(draft.copy(options = draft.options + FieldOption(key, "", "")))
                    }) { Text(stringResource(S.string.ff_choice_add)) }
                    if (draft.options.any { it.labelEn.isBlank() || it.labelBn.isBlank() }) {
                        Text(stringResource(S.string.ff_choice_both), style = At.type.caption, color = c.textMuted)
                    }
                }
            }
            if (draft.type in CustomFields.FILE_TYPES) {
                Banner(
                    stringResource(
                        if (draft.type ==
                            "photo"
                        ) {
                            S.string.ff_photo_note
                        } else {
                            S.string.ff_file_note
                        }
                    ),
                    c.info,
                    icon = AtIcons.Info
                )
            }
            if (draft.type == "formula") FormulaEditor(draft, fields, onChange)
            // a file comes after the lead is saved and a calculation fills itself, so neither can be needed or searched
            val typed = draft.type in CustomFields.APP_TYPES
            val needed: @Composable () -> Unit = {
                SetSwitchLine(stringResource(S.string.ff_required), stringResource(S.string.ff_required_sub), draft.required) {
                    onChange(draft.copy(required = it))
                }
            }
            val onCard: @Composable () -> Unit = {
                SetSwitchLine(stringResource(S.string.ff_on_card), stringResource(S.string.ff_on_card_sub), draft.showOnCard) {
                    onChange(draft.copy(showOnCard = it))
                }
            }
            val search: @Composable () -> Unit = {
                SetSwitchLine(stringResource(S.string.ff_searchable), stringResource(S.string.ff_searchable_sub), draft.searchable) {
                    onChange(draft.copy(searchable = it))
                }
            }
            if (typed) {
                RowGroup(rows = listOf(needed, onCard, search))
            } else if (draft.type == "formula") {
                RowGroup(rows = listOf(onCard))
            }
            SetField(
                stringResource(S.string.ff_help_bn),
                draft.helpBn,
                { onChange(draft.copy(helpBn = it.take(200))) },
                hint = stringResource(S.string.ff_help_hint)
            )
            SetField(stringResource(S.string.ff_help_en), draft.helpEn, { onChange(draft.copy(helpEn = it.take(200))) })
            if (original != null) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    AtButton(
                        stringResource(if (original.archived) S.string.ff_restore else S.string.ff_archive),
                        { onArchive(!original.archived) },
                        kind = ButtonKind.Outline,
                        icon = if (original.archived) AtIcons.RotateCcw else AtIcons.Archive,
                        enabled = !busy
                    )
                    if ((original.used ?: 0) == 0) {
                        AtButton(
                            stringResource(S.string.ff_delete),
                            { confirmDelete = true },
                            kind = ButtonKind.DangerOutline,
                            icon = AtIcons.Trash2,
                            enabled = !busy
                        )
                    }
                }
                Text(
                    if ((original.used ?: 0) > 0) {
                        stringResource(S.string.ff_has_data, original.used ?: 0)
                    } else {
                        stringResource(S.string.ff_no_data)
                    },
                    style = At.type.caption,
                    color = c.textMuted
                )
            }
        }
    }
    if (confirmDelete) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text(stringResource(S.string.ff_delete_q)) },
            text = { Text(stringResource(S.string.ff_delete_body)) },
            confirmButton = {
                TextButton(onClick = {
                    confirmDelete = false
                    onDelete()
                }) { Text(stringResource(S.string.ff_delete), color = c.danger.fg) }
            },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
}

private fun <T> List<T>.replace(i: Int, v: T): List<T> = mapIndexed { n, x -> if (n == i) v else x }

// ------------------------------------------------------------------------------------------- Block list

@Composable
fun BlockListScreen(leads: LeadRepository, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    var list by remember { mutableStateOf<BlockList?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var tab by remember { mutableStateOf("contacts") }
    var query by remember { mutableStateOf("") }
    var adding by remember { mutableStateOf(false) }
    var importing by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var sheetError by remember { mutableStateOf<String?>(null) }
    var note by remember { mutableStateOf<String?>(null) }
    var tries by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    val importedText = S.string.ff_block_imported
    val context = androidx.compose.ui.platform.LocalContext.current
    LaunchedEffect(tries) {
        leads.blocksList().onSuccess {
            list = it
            error = null
        }.onFailure { error = it.message }
    }
    BlockListBody(
        list = list,
        error = error,
        note = note,
        tab = tab,
        query = query,
        onTab = { tab = it },
        onQuery = { query = it },
        onAdd = {
            sheetError = null
            adding = true
        },
        onRemove = { kind, value ->
            scope.launch { leads.blockRemove(kind, value).onSuccess { tries++ }.onFailure { error = it.message } }
        },
        onRetry = { tries++ },
        onBack = onBack
    )
    if (adding) {
        BlockAddSheet(
            startKind = if (tab == "words") "word" else "phone",
            busy = busy,
            error = sheetError,
            onSave = { kind, value, days, reason ->
                busy = true
                sheetError = null
                scope.launch {
                    leads.blockAdd(kind, value, days, reason).onSuccess {
                        adding = false
                        tab = if (kind == "word") "words" else "contacts"
                        tries++
                    }.onFailure { sheetError = it.message }
                    busy = false
                }
            },
            onImport = {
                adding = false
                importing = true
            },
            onDismiss = { adding = false }
        )
    }
    if (importing) {
        BlockImportSheet(busy = busy, error = sheetError, onImport = { lines ->
            busy = true
            sheetError = null
            scope.launch {
                leads.blockImport(lines).onSuccess { r ->
                    importing = false
                    note = context.getString(importedText, r.added, r.invalid.size)
                    tries++
                }.onFailure { sheetError = it.message }
                busy = false
            }
        }, onDismiss = { importing = false })
    }
}

@Composable
internal fun BlockListBody(
    list: BlockList?,
    error: String?,
    note: String?,
    tab: String,
    query: String,
    onTab: (String) -> Unit,
    onQuery: (String) -> Unit,
    onAdd: () -> Unit,
    onRemove: (String, String) -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    val q = query.trim().lowercase()
    AtScreen(
        stringResource(S.string.ff_block_title),
        onBack = onBack,
        subtitle = stringResource(S.string.ff_block_sub),
        bottomBar = {
            BottomActionBar { AtButton(stringResource(S.string.ff_block_add), onAdd, Modifier.weight(1f), icon = AtIcons.Ban) }
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            Segmented(
                listOf(
                    "contacts" to stringResource(S.string.ff_block_tab_contacts, list?.contacts?.size ?: 0),
                    "words" to stringResource(S.string.ff_block_tab_words, list?.words?.size ?: 0)
                ),
                tab,
                onTab
            )
            AtSearchField(query, onQuery, stringResource(S.string.ff_block_search))
            if (note != null) Banner(note, c.ok, icon = AtIcons.CircleCheck)
            if (error != null) SetLoadFailed(error, onRetry)
            if (list == null && error == null) SetLoading()
            if (list != null) {
                val rows: List<Triple<String, String, String>> = if (tab == "words") {
                    list.words.filter { q.isEmpty() || q in it.word }.map { w ->
                        Triple("word", w.word, listOfNotNull(w.by, day(w.createdAt)).joinToString(" · "))
                    }
                } else {
                    list.contacts.filter { q.isEmpty() || q in it.value.lowercase() || q in it.reason.orEmpty().lowercase() }.map { b ->
                        val until = b.expiresAt?.let { stringResource(S.string.ff_block_until, day(it)) }
                        Triple(b.kind, b.value, listOfNotNull(b.reason, b.by, day(b.createdAt), until).joinToString(" · "))
                    }
                }
                if (rows.isEmpty()) {
                    Text(
                        stringResource(if (tab == "words") S.string.ff_block_none_words else S.string.ff_block_none_contacts),
                        style = At.type.body,
                        color = c.textMuted
                    )
                } else {
                    RowGroup(
                        rows = rows.map<Triple<String, String, String>, @Composable () -> Unit> { (kind, value, sub) ->
                            {
                                NavRow(
                                    value,
                                    subtitle = sub,
                                    icon = when (kind) {
                                        "email" -> AtIcons.Mail
                                        "word" -> AtIcons.Tag
                                        else -> AtIcons.Phone
                                    },
                                    tone = c.danger,
                                    trailing = {
                                        TextButton(onClick = { onRemove(kind, value) }) {
                                            Text(stringResource(S.string.ff_block_remove), color = c.danger.fg)
                                        }
                                    }
                                )
                            }
                        }
                    )
                }
            }
            Text(
                stringResource(if (tab == "words") S.string.ff_block_words_note else S.string.ff_block_contacts_note),
                style = At.type.caption,
                color = c.textMuted
            )
        }
    }
}

private fun day(iso: String): String = iso.take(10)

@Composable
internal fun BlockAddSheet(
    startKind: String,
    busy: Boolean,
    error: String?,
    onSave: (kind: String, value: String, days: Int?, reason: String?) -> Unit,
    onImport: () -> Unit,
    onDismiss: () -> Unit
) {
    var kind by remember { mutableStateOf(startKind) }
    var value by remember { mutableStateOf("") }
    var days by remember { mutableStateOf("ever") }
    var reason by remember { mutableStateOf("") }
    val ok = when (kind) {
        "phone" -> BdMobile.normalize(value) != null
        "email" -> value.contains('@') && value.contains('.')
        else -> value.trim().length in 1..40
    }
    AtSheet(
        stringResource(S.string.ff_block_add),
        onDismiss = onDismiss,
        buttons = {
            if (kind == "phone") AtButton(stringResource(S.string.ff_block_many), onImport, kind = ButtonKind.Outline, enabled = !busy)
            AtButton(
                stringResource(S.string.ff_block_do),
                { onSave(kind, value.trim(), if (kind == "word") null else days.toIntOrNull(), reason.trim().ifEmpty { null }) },
                enabled = !busy && ok
            )
        }
    ) {
        Segmented(
            listOf(
                "phone" to stringResource(S.string.ff_block_k_phone),
                "email" to stringResource(S.string.ff_block_k_email),
                "word" to stringResource(S.string.ff_block_k_word)
            ),
            kind,
            {
                kind = it
                value = ""
            }
        )
        SetField(
            stringResource(
                when (kind) {
                    "phone" -> S.string.ff_block_k_phone
                    "email" -> S.string.ff_block_k_email
                    else -> S.string.ff_block_k_word
                }
            ),
            value,
            { value = it.take(if (kind == "word") 40 else 200) },
            keyboard = when (kind) {
                "phone" -> KeyboardType.Phone
                "email" -> KeyboardType.Email
                else -> KeyboardType.Text
            },
            hint = if (kind == "word") stringResource(S.string.ff_block_word_hint) else null
        )
        if (kind != "word") {
            Text(stringResource(S.string.ff_block_how_long), style = At.type.label, color = At.colors.text)
            Segmented(
                listOf(
                    "ever" to stringResource(S.string.ff_block_ever),
                    "7" to stringResource(S.string.ff_block_days, 7),
                    "30" to stringResource(S.string.ff_block_days, 30)
                ),
                days,
                { days = it }
            )
            SetField(stringResource(S.string.ff_block_reason), reason, { reason = it.take(200) })
        }
        if (error != null) Banner(error, At.colors.danger, icon = AtIcons.TriangleAlert)
    }
}

@Composable
private fun BlockImportSheet(busy: Boolean, error: String?, onImport: (List<String>) -> Unit, onDismiss: () -> Unit) {
    var text by remember { mutableStateOf("") }
    val lines = text.lines().map { it.trim() }.filter { it.isNotEmpty() }
    AtSheet(
        stringResource(S.string.ff_block_many),
        onDismiss = onDismiss,
        subtitle = stringResource(S.string.ff_block_many_sub),
        buttons = {
            AtButton(
                stringResource(S.string.ff_block_many_do, lines.size),
                { onImport(lines.take(5000)) },
                enabled = !busy && lines.isNotEmpty()
            )
        }
    ) {
        OutlinedTextField(
            value = text,
            onValueChange = { text = it },
            minLines = 6,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone),
            placeholder = { Text("01300000123\n01300000456") },
            modifier = Modifier.fillMaxWidth()
        )
        if (error != null) Banner(error, At.colors.danger, icon = AtIcons.TriangleAlert)
    }
}
