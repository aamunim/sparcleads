package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExtendedFloatingActionButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ListItem
import com.sparcleads.atracker.core.model.SettingsList
import com.sparcleads.atracker.core.model.StageColors
import com.sparcleads.atracker.core.ui.BackButton
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.TextButton
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** Settings → Lists (§2.12): the lists an admin keeps for leads. */
@Composable
fun SettingsListsScreen(repo: LeadRepository, onBack: () -> Unit, start: SettingsList? = null) {
    var open by remember { mutableStateOf(start) }
    BackHandler { if (open != null && start == null) open = null else onBack() }
    open?.let {
        ListEditor(repo, it, onBack = { if (start != null) onBack() else open = null })
        return
    }
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                BackButton(onBack)
                Text(stringResource(S.string.settings_lists_title), style = MaterialTheme.typography.titleLarge)
            }
            SettingsList.entries.forEach { list ->
                Column(Modifier.fillMaxWidth().clickable { open = list }.padding(horizontal = 16.dp, vertical = 12.dp)) {
                    Text(stringResource(listTitle(list)), style = MaterialTheme.typography.titleSmall)
                    Text(stringResource(listHint(list)), style = MaterialTheme.typography.bodySmall)
                }
                HorizontalDivider()
            }
        }
    }
}

@Composable
private fun ListEditor(repo: LeadRepository, list: SettingsList, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var items by remember { mutableStateOf<List<ListItem>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var editing by remember { mutableStateOf<ListItem?>(null) }
    var adding by remember { mutableStateOf(false) }

    fun reload() {
        scope.launch { repo.listItems(list).onSuccess { items = it }.onFailure { e -> error = e.message } }
    }
    LaunchedEffect(list) { reload() }

    fun save(id: String?, row: kotlinx.serialization.json.JsonObject, done: () -> Unit) {
        scope.launch {
            repo.saveItem(list, id, row)
                .onSuccess {
                    error = null
                    done()
                    reload()
                }
                .onFailure { e -> error = e.message }
        }
    }

    /** Stages move by swapping sort_order with the neighbour (§2.12.2 ↑/↓). */
    fun move(item: ListItem, up: Boolean) {
        val open = items.orEmpty().filter { it.kind == "open" }.sortedBy { it.sortOrder }
        val i = open.indexOfFirst { it.id == item.id }
        val j = if (up) i - 1 else i + 1
        if (i < 0 || j !in open.indices) return
        val other = open[j]
        scope.launch {
            val a = if (item.sortOrder == other.sortOrder) other.sortOrder + (if (up) -1 else 1) else other.sortOrder
            repo.saveItem(list, item.id, buildJsonObject { put("sort_order", a) })
            repo.saveItem(list, other.id, buildJsonObject { put("sort_order", item.sortOrder) })
            reload()
        }
    }

    if (adding || editing != null) {
        ItemDialog(
            list = list,
            item = editing,
            onSave = { row ->
                save(editing?.id, row) {
                    adding = false
                    editing = null
                }
            },
            onDelete = editing?.takeIf { !it.isSystem }?.let { e ->
                {
                    scope.launch {
                        repo.deleteItem(list, e.id).onSuccess {
                            editing = null
                            reload()
                        }.onFailure { x -> error = x.message }
                    }
                }
            },
            nextSort = (items.orEmpty().filter { list != SettingsList.STAGES || it.kind == "open" }.maxOfOrNull { it.sortOrder } ?: 0) + 10,
            onDismiss = {
                adding = false
                editing = null
            }
        )
    }

    Surface(Modifier.fillMaxSize()) {
        Box(Modifier.safeDrawingPadding().fillMaxSize()) {
            Column(Modifier.fillMaxSize()) {
                Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    BackButton(onBack)
                    Text(stringResource(listTitle(list)), style = MaterialTheme.typography.titleLarge)
                }
                error?.let { Text(it, color = MaterialTheme.colorScheme.error, modifier = Modifier.padding(horizontal = 16.dp)) }
                when (val list2 = items) {
                    null -> CircularProgressIndicator(Modifier.padding(24.dp))
                    else -> LazyColumn(Modifier.fillMaxSize()) {
                        val (openRows, closedRows) = if (list == SettingsList.STAGES) {
                            list2.partition { it.kind == "open" }
                        } else {
                            list2 to emptyList()
                        }
                        items(openRows, key = { it.id }) { item ->
                            ItemRow(item, list, onClick = { editing = item }, onUp = { move(item, true) }, onDown = { move(item, false) })
                        }
                        if (closedRows.isNotEmpty()) {
                            item {
                                Text(
                                    stringResource(S.string.settings_final_stages),
                                    style = MaterialTheme.typography.labelMedium,
                                    modifier = Modifier.padding(16.dp, 12.dp, 16.dp, 4.dp)
                                )
                            }
                            items(closedRows, key = { it.id }) { item -> ItemRow(item, list, onClick = { editing = item }) }
                        }
                        item { Box(Modifier.padding(48.dp)) }
                    }
                }
            }
            ExtendedFloatingActionButton(onClick = { adding = true }, modifier = Modifier.align(Alignment.BottomEnd).padding(16.dp)) {
                Text("＋ " + stringResource(S.string.settings_add))
            }
        }
    }
}

@Composable
private fun ItemRow(item: ListItem, list: SettingsList, onClick: () -> Unit, onUp: (() -> Unit)? = null, onDown: (() -> Unit)? = null) {
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        if (list == SettingsList.STAGES) {
            Box(Modifier.size(12.dp).clip(CircleShape).background(stageColor(item.color) ?: MaterialTheme.colorScheme.outline))
            Box(Modifier.padding(4.dp))
        }
        Column(Modifier.weight(1f)) {
            Text(localName(item.name, item.nameBn) + if (!item.isActive) " · " + stringResource(S.string.settings_off) else "")
            val marks = listOfNotNull(
                if (item.askDate) "📅 " + (item.dateLabel ?: "") else null,
                if (item.noteRequired) "✎" else null,
                item.followUpDays?.let { stringResource(S.string.settings_next_call_days, it) }
            )
            if (marks.isNotEmpty()) Text(marks.joinToString(" · "), style = MaterialTheme.typography.bodySmall)
        }
        if (onUp != null) TextButton(onClick = onUp) { Text("↑") }
        if (onDown != null) TextButton(onClick = onDown) { Text("↓") }
    }
    HorizontalDivider()
}

/** Add / edit one row. Stages also get colour, ask-for-date, note-required and next-call days. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ItemDialog(
    list: SettingsList,
    item: ListItem?,
    onSave: (kotlinx.serialization.json.JsonObject) -> Unit,
    onDelete: (() -> Unit)?,
    nextSort: Int,
    onDismiss: () -> Unit
) {
    var name by remember { mutableStateOf(item?.name.orEmpty()) }
    var nameBn by remember { mutableStateOf(item?.nameBn.orEmpty()) }
    var active by remember { mutableStateOf(item?.isActive ?: true) }
    var color by remember { mutableStateOf(item?.color ?: StageColors.palette.first()) }
    var askDate by remember { mutableStateOf(item?.askDate ?: false) }
    var dateLabel by remember { mutableStateOf(item?.dateLabel.orEmpty()) }
    var noteRequired by remember { mutableStateOf(item?.noteRequired ?: false) }
    var followUp by remember { mutableStateOf(item?.followUpDays) }
    var confirmDelete by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf(false) }
    val stage = list == SettingsList.STAGES
    val system = item?.isSystem == true

    if (confirmDelete && onDelete != null) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            text = { Text(stringResource(S.string.settings_delete_confirm, item?.name.orEmpty())) },
            confirmButton = {
                TextButton(onClick = {
                    confirmDelete = false
                    onDelete()
                }) { Text(stringResource(S.string.lead_delete)) }
            },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(if (item == null) S.string.settings_add else S.string.settings_edit)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it.take(if (stage) 40 else 80) },
                    label = { Text(stringResource(S.string.settings_name)) },
                    isError = problem,
                    supportingText = if (problem) {
                        { Text(stringResource(S.string.settings_name_needed)) }
                    } else {
                        null
                    },
                    singleLine = true
                )
                if (list.hasBangla) {
                    OutlinedTextField(
                        value = nameBn,
                        onValueChange = { nameBn = it.take(if (stage) 40 else 80) },
                        label = { Text(stringResource(S.string.settings_name_bn)) },
                        singleLine = true
                    )
                }
                if (stage) {
                    Text(stringResource(S.string.settings_colour), style = MaterialTheme.typography.labelMedium)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        StageColors.palette.forEach { c ->
                            Box(
                                Modifier.size(if (c == color) 32.dp else 26.dp).clip(CircleShape)
                                    .background(stageColor(c) ?: MaterialTheme.colorScheme.outline).clickable { color = c }
                            )
                        }
                    }
                    if (item?.kind == null || item.kind == "open") {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text("📅 " + stringResource(S.string.settings_ask_date), modifier = Modifier.weight(1f))
                            Switch(askDate, onCheckedChange = { askDate = it })
                        }
                        if (askDate) {
                            OutlinedTextField(
                                value = dateLabel,
                                onValueChange = { dateLabel = it.take(40) },
                                label = { Text(stringResource(S.string.settings_date_label)) },
                                singleLine = true
                            )
                        } else {
                            Text("⏰ " + stringResource(S.string.settings_next_call), style = MaterialTheme.typography.labelMedium)
                            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                listOf<Int?>(null, 0, 1, 2, 3, 7, 14).forEach { d ->
                                    FilterChip(followUp == d, onClick = { followUp = d }, label = {
                                        Text(
                                            when (d) {
                                                null -> stringResource(S.string.settings_none)
                                                0 -> stringResource(S.string.settings_same_day)
                                                else -> stringResource(S.string.settings_next_call_days, d)
                                            }
                                        )
                                    })
                                }
                            }
                        }
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text("✎ " + stringResource(S.string.settings_note_required), modifier = Modifier.weight(1f))
                            Switch(noteRequired, onCheckedChange = { noteRequired = it })
                        }
                    }
                }
                if (!system) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(stringResource(S.string.settings_active), modifier = Modifier.weight(1f))
                        Switch(active, onCheckedChange = { active = it })
                    }
                }
                if (onDelete != null) {
                    TextButton(onClick = { confirmDelete = true }) {
                        Text(stringResource(S.string.lead_delete), color = MaterialTheme.colorScheme.error)
                    }
                }
            }
        },
        confirmButton = {
            Button(onClick = {
                if (name.isBlank()) {
                    problem = true
                    return@Button
                }
                onSave(
                    buildJsonObject {
                        put("name", name.trim())
                        if (list.hasBangla) {
                            if (nameBn.isBlank()) put("name_bn", JsonNull) else put("name_bn", nameBn.trim())
                        }
                        if (!system) put("is_active", active)
                        if (item == null) put("sort_order", nextSort)
                        if (stage) {
                            put("color", color)
                            if (item == null) put("kind", "open")
                            if (item?.kind == null || item.kind == "open") {
                                put("ask_date", askDate)
                                if (askDate && dateLabel.isNotBlank()) put("date_label", dateLabel.trim()) else put("date_label", JsonNull)
                                if (askDate || followUp == null) put("follow_up_days", JsonNull) else put("follow_up_days", followUp)
                                put("note_required", noteRequired)
                            }
                        }
                    }
                )
            }) { Text(stringResource(S.string.common_save)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) } }
    )
}

private fun listTitle(list: SettingsList) = when (list) {
    SettingsList.COURSES -> S.string.settings_courses
    SettingsList.SOURCES -> S.string.settings_sources
    SettingsList.LOST_REASONS -> S.string.settings_lost_reasons
    SettingsList.TAGS -> S.string.settings_tags
    SettingsList.LEAD_TYPES -> S.string.settings_lead_types
    SettingsList.STAGES -> S.string.settings_stages
}

private fun listHint(list: SettingsList) = when (list) {
    SettingsList.COURSES -> S.string.settings_courses_hint
    SettingsList.SOURCES -> S.string.settings_sources_hint
    SettingsList.LOST_REASONS -> S.string.settings_lost_reasons_hint
    SettingsList.TAGS -> S.string.settings_tags_hint
    SettingsList.LEAD_TYPES -> S.string.settings_lead_types_hint
    SettingsList.STAGES -> S.string.settings_stages_hint
}
