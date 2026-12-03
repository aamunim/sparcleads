package com.sparcleads.atracker.feature.leads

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
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.BankHistory
import com.sparcleads.atracker.core.model.BankInput
import com.sparcleads.atracker.core.model.BankRow
import com.sparcleads.atracker.core.model.BankSummary
import com.sparcleads.atracker.core.model.Csv
import com.sparcleads.atracker.core.model.HandoverPerson
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSearchField
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.DotLine
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.StatTile
import com.sparcleads.atracker.core.ui.TextButton
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Rows sent per `bank_pull` call. */
private const val PULL_CHUNK = 500

/** Rows sent per `bank_import` call. */
private const val IMPORT_CHUNK = 5000

/**
 * The Lead Bank (§2.14.2): tiles, New / Returned tabs, search, lists, "Resting too" and "Do not call",
 * rows paged 50 at a time, marking with "Into leads" and More, the peek, and "📥 Add numbers".
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun BankScreen(repo: LeadRepository, lookups: Lookups, onOpenLead: (String) -> Unit, onBack: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var tab by remember { mutableStateOf("new") }
    var listId by remember { mutableStateOf<String?>(null) }
    var noList by remember { mutableStateOf(false) }
    var query by remember { mutableStateOf("") }
    var resting by remember { mutableStateOf(false) }
    var dnc by remember { mutableStateOf(false) }
    var summary by remember { mutableStateOf<BankSummary?>(null) }
    var rows by remember { mutableStateOf<List<BankRow>?>(null) }
    var more by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    val marked = remember { mutableStateListOf<String>() }
    var reload by remember { mutableIntStateOf(0) }
    var peek by remember { mutableStateOf<String?>(null) }
    var adding by remember { mutableStateOf(false) }
    var pulling by remember { mutableStateOf(false) }
    var moving by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf(false) }
    var listMenu by remember { mutableStateOf<String?>(null) }
    var naming by remember { mutableStateOf<Pair<String?, String>?>(null) }
    BackHandler(onBack = onBack)

    LaunchedEffect(tab, listId, noList, query, resting, dnc, reload) {
        error = null
        rows = null
        marked.clear()
        repo.bankSummary(tab).onSuccess { summary = it }.onFailure { error = it.message }
        repo.bankList(tab, listId, noList, query.ifBlank { null }, resting, dnc, 0)
            .onSuccess {
                rows = it
                more = it.size == 50
            }
            .onFailure { error = it.message }
    }
    fun loadMore() = scope.launch {
        val now = rows ?: return@launch
        repo.bankList(tab, listId, noList, query.ifBlank { null }, resting, dnc, now.size).onSuccess {
            rows = now + it
            more = it.size == 50
        }
    }
    fun done(text: String) {
        message = text
        reload++
    }

    peek?.let { id ->
        BankPeekDialog(repo, id, onOpenLead = { leadId ->
            peek = null
            onOpenLead(leadId)
        }, onPull = {
            marked.clear()
            marked.add(id)
            peek = null
            pulling = true
        }, onDismiss = { peek = null })
    }
    if (adding) {
        AddNumbersDialog(repo, summary, onDone = { text ->
            adding = false
            done(text)
        }, onDismiss = { adding = false })
    }
    if (pulling) {
        PullDialog(repo, lookups, marked.toList(), hasNew = tab == "new", onDone = { text ->
            pulling = false
            done(text)
        }, onDismiss = { pulling = false })
    }
    if (moving) {
        MoveDialog(summary, onPick = { target ->
            moving = false
            scope.launch {
                repo.bankSet(marked.toList(), "list", target).onSuccess { n ->
                    done(context.getString(S.string.bank_moved, n))
                }.onFailure { error = it.message }
            }
        }, onDismiss = { moving = false })
    }
    if (deleting) {
        DeleteNumbersDialog(marked.size, onConfirm = {
            deleting = false
            scope.launch {
                repo.bankDelete(marked.toList()).onSuccess { n -> done(context.getString(S.string.bank_deleted, n)) }
                    .onFailure { error = it.message }
            }
        }, onDismiss = { deleting = false })
    }
    naming?.let { (id, current) ->
        ListNameDialog(current, onSave = { name ->
            scope.launch {
                repo.bankListSave(id, name).onSuccess {
                    naming = null
                    reload++
                }.onFailure { error = it.message }
            }
        }, onDismiss = { naming = null })
    }

    Surface(Modifier.fillMaxSize(), color = At.colors.background) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            AtTopBar(stringResource(S.string.bank_title), onBack = onBack, subtitle = stringResource(S.string.bank_subtitle)) {
                AtButton(stringResource(S.string.bank_add_short), { adding = true }, icon = AtIcons.Plus, compact = true)
            }
            LazyColumn(
                Modifier.weight(1f).padding(horizontal = AtSpace.screen),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                item {
                    summary?.let { s ->
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            StatTile(groupedCount(s.new), stringResource(S.string.bank_tab_new), Modifier.weight(1f))
                            StatTile(groupedCount(s.returned), stringResource(S.string.bank_tab_returned), Modifier.weight(1f))
                            StatTile(groupedCount(s.inLeads), stringResource(S.string.bank_in_leads), Modifier.weight(1f))
                        }
                    }
                }
                item {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        FilterChip(selected = tab == "new", onClick = {
                            tab = "new"
                        }, label = { Text(stringResource(S.string.bank_tab_new)) })
                        FilterChip(selected = tab == "returned", onClick = { tab = "returned" }, label = {
                            Text(stringResource(S.string.bank_tab_returned))
                        })
                    }
                }
                item {
                    AtSearchField(query, { query = it.take(60) }, stringResource(S.string.bank_search))
                }
                item {
                    CapText(stringResource(S.string.bank_lists), Modifier.padding(start = 4.dp, bottom = 6.dp))
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        FilterChip(selected = listId == null && !noList, onClick = {
                            listId = null
                            noList = false
                        }, label = { Text(stringResource(S.string.bank_all)) })
                        summary?.lists.orEmpty().forEach { l ->
                            Box {
                                FilterChip(selected = listId == l.id, onClick = {
                                    listId = l.id
                                    noList = false
                                }, label = { Text("${l.name} · ${l.count}") }, trailingIcon = {
                                    Icon(AtIcons.EllipsisVertical, null, Modifier.size(18.dp).clickable { listMenu = l.id })
                                })
                                DropdownMenu(expanded = listMenu == l.id, onDismissRequest = { listMenu = null }) {
                                    DropdownMenuItem(text = { Text(stringResource(S.string.bank_list_rename)) }, onClick = {
                                        listMenu = null
                                        naming = l.id to l.name
                                    })
                                    DropdownMenuItem(text = { Text(stringResource(S.string.bank_list_delete)) }, onClick = {
                                        listMenu = null
                                        scope.launch {
                                            repo.bankListDelete(l.id).onSuccess {
                                                if (listId == l.id) listId = null
                                                reload++
                                            }
                                        }
                                    })
                                }
                            }
                        }
                        FilterChip(selected = noList, onClick = {
                            noList = true
                            listId = null
                        }, label = { Text(stringResource(S.string.bank_no_list) + " · " + (summary?.noList ?: 0)) })
                        TextButton(onClick = { naming = null to "" }) { Text(stringResource(S.string.bank_new_list)) }
                    }
                    Text(
                        stringResource(S.string.bank_lists_hint),
                        style = At.type.bodySmall,
                        color = At.colors.textMuted,
                        modifier = Modifier.padding(top = 6.dp)
                    )
                }
                item {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        FilterChip(selected = resting, onClick = {
                            resting = !resting
                        }, label = { Text(stringResource(S.string.bank_resting_too)) })
                        FilterChip(selected = dnc, onClick = { dnc = !dnc }, label = { Text(stringResource(S.string.bank_dnc)) })
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        val n = rows?.size ?: 0
                        if (n > 0) {
                            OutlinedButton(onClick = {
                                scope.launch {
                                    repo.bankIds(tab, listId, noList, query.ifBlank { null }, resting, dnc).onSuccess { ids ->
                                        marked.clear()
                                        marked.addAll(ids)
                                    }
                                }
                            }) { Text(stringResource(S.string.bank_mark_all)) }
                        }
                    }
                }
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        message?.let { Banner(it, At.colors.ok, icon = AtIcons.CircleCheck) }
                        error?.let { Banner(it, At.colors.danger, icon = AtIcons.TriangleAlert) }
                    }
                }
                val list = rows
                when {
                    list == null && error == null -> item { CircularProgressIndicator(Modifier.padding(16.dp)) }
                    list != null && list.isEmpty() -> item {
                        val (title, hint) = when {
                            query.isNotBlank() -> S.string.bank_empty_search to S.string.bank_empty_search_hint
                            tab == "new" -> S.string.bank_empty_new to S.string.bank_empty_new_hint
                            else -> S.string.bank_empty_returned to S.string.bank_empty_returned_hint
                        }
                        EmptyState(stringResource(title), body = stringResource(hint), icon = AtIcons.Landmark)
                    }
                    list != null -> {
                        items(list, key = { it.id }) { r ->
                            BankRowView(r, r.id in marked, onMark = { on -> if (on) marked.add(r.id) else marked.remove(r.id) }, onOpen = {
                                peek = r.id
                            })
                        }
                        if (more) item { TextButton(onClick = { loadMore() }) { Text(stringResource(S.string.bank_more)) } }
                    }
                }
            }
            if (marked.isNotEmpty()) {
                var menu by remember { mutableStateOf(false) }
                Row(Modifier.fillMaxWidth().padding(8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Button(onClick = { pulling = true }) { Text(stringResource(S.string.bank_into_leads, marked.size)) }
                    Box {
                        OutlinedButton(onClick = { menu = true }) { Text(stringResource(S.string.bank_more_actions)) }
                        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                            DropdownMenuItem(text = { Text(stringResource(S.string.bank_move)) }, onClick = {
                                menu = false
                                moving = true
                            })
                            DropdownMenuItem(text = {
                                Text(stringResource(if (dnc) S.string.bank_dnc_off else S.string.bank_dnc_on))
                            }, onClick = {
                                menu = false
                                scope.launch {
                                    repo.bankSet(marked.toList(), if (dnc) "dnc_off" else "dnc_on").onSuccess { n ->
                                        done(context.getString(if (dnc) S.string.bank_dnc_off_done else S.string.bank_dnc_on_done, n))
                                    }.onFailure { error = it.message }
                                }
                            })
                            DropdownMenuItem(text = {
                                Text(stringResource(S.string.bank_delete), color = MaterialTheme.colorScheme.error)
                            }, onClick = {
                                menu = false
                                deleting = true
                            })
                        }
                    }
                    TextButton(onClick = { marked.clear() }) { Text(stringResource(S.string.common_cancel)) }
                }
            }
        }
    }
}

@Composable
private fun BankRowView(r: BankRow, marked: Boolean, onMark: (Boolean) -> Unit, onOpen: () -> Unit) {
    val c = At.colors
    Row(
        Modifier
            .fillMaxWidth()
            .clip(AtShape.tile)
            .background(if (marked) c.info.bg else c.surface)
            .border(1.dp, if (marked) c.primary else c.outline, AtShape.tile)
            .clickable(onClick = onOpen)
            .padding(end = 14.dp, top = 6.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Checkbox(checked = marked, onCheckedChange = onMark)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    r.name ?: stringResource(S.string.bank_no_name),
                    style = At.type.name,
                    color = c.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, false)
                )
                r.restingDays?.let { Pill(stringResource(S.string.bank_resting_days, it), c.warn) }
                r.timesPulled.takeIf { it > 0 }?.let { Pill("$it×", c.neutral) }
                if (r.doNotCall) Pill(stringResource(S.string.bank_dnc), c.danger)
            }
            Text(
                listOfNotNull(r.phone, r.whatsappNumber?.let { "WhatsApp $it" }).joinToString(" · "),
                style = At.type.bodySmall,
                color = c.textMuted
            )
            val meta = listOfNotNull(r.list, r.area).plus(r.tags.map { "#$it" })
            if (meta.isNotEmpty()) Text(meta.joinToString(" · "), style = At.type.bodySmall, color = c.textMuted)
            if (r.status == "returned") {
                DotLine(listOfNotNull(r.returnReason, r.returnedAt?.take(10)).joinToString(" · "), c.warn.strong)
            }
        }
    }
}

/** The peek: the row, and for a returned number its lead with calls, notes and activity. */
@Composable
private fun BankPeekDialog(repo: LeadRepository, id: String, onOpenLead: (String) -> Unit, onPull: () -> Unit, onDismiss: () -> Unit) {
    var h by remember { mutableStateOf<BankHistory?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var section by remember { mutableStateOf("calls") }
    LaunchedEffect(id) { repo.bankHistory(id).onSuccess { h = it }.onFailure { error = it.message } }
    AtSheet(
        title = stringResource(if (h?.status == "returned") S.string.bank_peek_returned else S.string.bank_peek_new),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_ok)) }
            val x = h
            if (x != null && x.status != "in_leads" && !x.doNotCall && x.restingDays == null) {
                Button(onClick = onPull) { Text(stringResource(S.string.bank_into_leads_one)) }
            } else {
                val leadId = x?.lead?.id
                if (x?.status == "in_leads" && leadId != null) {
                    Button(onClick = { onOpenLead(leadId) }) { Text(stringResource(S.string.bank_open_lead)) }
                }
            }
        }
    ) {
        val x = h
        Column(
            Modifier.heightIn(max = 480.dp).verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            when {
                error != null -> Text(error!!, color = MaterialTheme.colorScheme.error)
                x == null -> CircularProgressIndicator()
                else -> {
                    Text(x.name ?: stringResource(S.string.bank_no_name), style = MaterialTheme.typography.titleMedium)
                    Text(x.phone)
                    val pills = listOfNotNull(
                        x.list?.let { "📁 $it" },
                        x.area?.let { "📍 $it" },
                        x.restingDays?.let { stringResource(S.string.bank_rests, it) },
                        x.timesPulled.takeIf { it > 0 }?.let { stringResource(S.string.bank_out_times, it) },
                        stringResource(S.string.bank_dnc).takeIf { x.doNotCall }
                    )
                    if (pills.isNotEmpty()) Text(pills.joinToString("  "), style = MaterialTheme.typography.bodySmall)
                    x.returnReason?.let { Text("↩️ $it", style = MaterialTheme.typography.bodySmall) }
                    x.note?.let { Text(it, style = MaterialTheme.typography.bodySmall) }
                    x.lead?.let { l ->
                        Text(stringResource(S.string.bank_its_lead), style = MaterialTheme.typography.titleSmall)
                        Text(
                            if (l.stageKind ==
                                "lost"
                            ) {
                                "✕ " + listOfNotNull(l.stage, l.lostReason).joinToString(" · ")
                            } else {
                                l.stage.orEmpty()
                            },
                            style = MaterialTheme.typography.bodySmall
                        )
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            FilterChip(selected = section == "calls", onClick = { section = "calls" }, label = {
                                Text(stringResource(S.string.bank_calls, l.callsCount))
                            })
                            FilterChip(selected = section == "activity", onClick = { section = "activity" }, label = {
                                Text(stringResource(S.string.bank_activity, l.activityCount))
                            })
                        }
                        if (section == "calls") {
                            l.calls.forEach { c ->
                                Text(
                                    listOfNotNull(c.at?.take(10), c.outcome, c.by, c.note).joinToString(" · "),
                                    style = MaterialTheme.typography.bodySmall
                                )
                            }
                        } else {
                            l.activity.forEach { a ->
                                Text(
                                    listOfNotNull(a.at?.take(10), a.action, a.by).joinToString(" · "),
                                    style = MaterialTheme.typography.bodySmall
                                )
                            }
                        }
                        l.notes?.let { Text("📝 $it", style = MaterialTheme.typography.bodySmall) }
                    }
                }
            }
        }
    }
}

/** 📥 Add numbers (§2.14.3): a list (or a new one), pasted lines or a CSV file, a preview, the result. */
@Composable
private fun AddNumbersDialog(repo: LeadRepository, summary: BankSummary?, onDone: (String) -> Unit, onDismiss: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var listId by remember { mutableStateOf<String?>(null) }
    var newList by remember { mutableStateOf("") }
    var paste by remember { mutableStateOf("") }
    var fileRows by remember { mutableStateOf<List<Map<String, String>>?>(null) }
    var fileName by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf<String?>(null) }
    val noPhone = stringResource(S.string.bank_no_phone_column)
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            val parsed = withContext(Dispatchers.IO) {
                runCatching {
                    Csv.parse(context.contentResolver.openInputStream(uri)?.use { it.readBytes().toString(Charsets.UTF_8) }.orEmpty())
                }
            }
            val rows = parsed.getOrNull()?.let(BankInput::fromFile)
            if (rows == null) {
                error = parsed.exceptionOrNull()?.message ?: noPhone
            } else {
                error = null
                fileRows = rows
                fileName = uri.lastPathSegment?.substringAfterLast('/')
            }
        }
    }
    val rows = fileRows ?: BankInput.fromPaste(paste)
    AtSheet(
        title = stringResource(S.string.bank_add),
        onDismiss = { if (busy == null) onDismiss() },
        buttons = {
            OutlinedButton(enabled = busy == null, onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = rows.isNotEmpty() && busy == null, onClick = {
                scope.launch {
                    var target = listId
                    if (target == null && newList.isNotBlank()) {
                        target = repo.bankListSave(null, newList.trim()).getOrElse {
                            error = it.message
                            return@launch
                        }
                    }
                    var added = 0
                    var inBank = 0
                    var inLeads = 0
                    var bad = 0
                    for (from in rows.indices step IMPORT_CHUNK) {
                        busy = "${minOf(from + IMPORT_CHUNK, rows.size)} / ${rows.size}…"
                        val part = rows.subList(from, minOf(from + IMPORT_CHUNK, rows.size))
                        val r = repo.bankImport(target, part).getOrElse {
                            error = it.message
                            busy = null
                            return@launch
                        }
                        added += r.added
                        inBank += r.inBank
                        inLeads += r.inLeads
                        bad += r.bad
                    }
                    busy = null
                    onDone(context.getString(S.string.bank_import_done, added, inBank, inLeads, bad))
                }
            }) { Text(stringResource(S.string.bank_add_button, rows.size)) }
        }
    ) {
        ChoiceButton(
            label = stringResource(S.string.bank_list),
            options = summary?.lists.orEmpty().map { it.id to it.name },
            selected = listId,
            none = stringResource(S.string.bank_no_list)
        ) { listId = it }
        if (listId == null) {
            OutlinedTextField(
                value = newList,
                onValueChange = { newList = it.take(80) },
                label = { Text(stringResource(S.string.bank_new_list_hint)) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
        }
        if (fileRows == null) {
            OutlinedTextField(
                value = paste,
                onValueChange = { paste = it },
                label = { Text(stringResource(S.string.bank_paste)) },
                placeholder = { Text("01XXXXXXXXX\nRahim, 01YYYYYYYYY") },
                minLines = 4,
                modifier = Modifier.fillMaxWidth()
            )
        } else {
            Text(fileName.orEmpty(), style = MaterialTheme.typography.bodySmall)
        }
        OutlinedButton(onClick = {
            picker.launch(arrayOf("text/csv", "text/comma-separated-values", "text/plain", "application/vnd.ms-excel"))
        }) { Text(stringResource(S.string.bank_choose_file)) }
        if (rows.isNotEmpty()) Text(stringResource(S.string.bank_preview, rows.size), style = MaterialTheme.typography.bodySmall)
        error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
        busy?.let {
            Text(it)
            LinearProgressIndicator(Modifier.fillMaxWidth())
        }
    }
}

/** ➡️ Into the leads (§2.14.4): a course, people in turn, a stage; sent 500 at a time. */
@Composable
private fun PullDialog(
    repo: LeadRepository,
    lookups: Lookups,
    ids: List<String>,
    hasNew: Boolean,
    onDone: (String) -> Unit,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var courseId by remember { mutableStateOf<String?>(null) }
    var stageId by remember { mutableStateOf<String?>(null) }
    var people by remember { mutableStateOf<List<HandoverPerson>>(emptyList()) }
    val chosen = remember { mutableStateListOf<String>() }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(Unit) { repo.handoverPeople().onSuccess { people = it } }
    val courses = lookups.courses.filter { it.isActive }
    val stages = lookups.stages.filter { it.kind == "open" && it.isActive }
    val needCourse = hasNew && courses.isNotEmpty() && courseId == null
    AtSheet(
        title = stringResource(S.string.bank_into_leads, ids.size),
        onDismiss = { if (busy == null) onDismiss() },
        buttons = {
            OutlinedButton(enabled = busy == null, onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !needCourse && busy == null, onClick = {
                scope.launch {
                    var created = 0
                    var back = 0
                    var skipped = 0
                    for (from in ids.indices step PULL_CHUNK) {
                        busy = "${minOf(from + PULL_CHUNK, ids.size)} / ${ids.size}…"
                        val r = repo.bankPull(ids.subList(from, minOf(from + PULL_CHUNK, ids.size)), courseId, chosen.toList(), stageId)
                            .getOrElse {
                                error = it.message + if (from > 0) " " + context.getString(S.string.bank_partly_done, from) else ""
                                busy = null
                                return@launch
                            }
                        created += r.created
                        back += r.back
                        skipped += r.skipped
                    }
                    busy = null
                    onDone(context.getString(S.string.bank_pull_done, created, back, skipped))
                }
            }) { Text(stringResource(S.string.bank_into_leads_go)) }
        }
    ) {
        if (courses.isNotEmpty()) {
            ChoiceButton(
                label = stringResource(S.string.imp_f_course) + if (hasNew) " *" else "",
                options = courses.map { it.id to it.displayName() },
                selected = courseId,
                none = if (hasNew) null else stringResource(S.string.imp_none)
            ) { courseId = it }
            Text(stringResource(S.string.bank_course_hint), style = MaterialTheme.typography.bodySmall)
        }
        Text(stringResource(S.string.bank_give_to), style = MaterialTheme.typography.titleSmall)
        people.forEach { p ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                Checkbox(checked = p.userId in chosen, onCheckedChange = { on ->
                    if (on) chosen.add(p.userId) else chosen.remove(p.userId)
                })
                Text(p.name)
            }
        }
        Text(
            if (chosen.isEmpty()) {
                stringResource(S.string.bank_give_nobody)
            } else {
                stringResource(S.string.bank_give_shared, ids.size, chosen.size)
            },
            style = MaterialTheme.typography.bodySmall
        )
        ChoiceButton(
            label = stringResource(S.string.exp_stage),
            options = stages.filter { it.usedBy(courseId) }
                .map { it.id to it.displayName() },
            selected = stageId,
            none = stringResource(S.string.bank_stage_default)
        ) { stageId = it }
        error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
        busy?.let {
            Text(it)
            LinearProgressIndicator(Modifier.fillMaxWidth())
        }
    }
}

@Composable
private fun MoveDialog(summary: BankSummary?, onPick: (String?) -> Unit, onDismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(S.string.bank_move)) },
        text = {
            Column {
                summary?.lists.orEmpty().forEach { l -> TextButton(onClick = { onPick(l.id) }) { Text(l.name) } }
                TextButton(onClick = { onPick(null) }) { Text(stringResource(S.string.bank_no_list)) }
            }
        },
        confirmButton = {},
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) } }
    )
}

/** Delete for good; more than 50 needs the count typed. */
@Composable
private fun DeleteNumbersDialog(count: Int, onConfirm: () -> Unit, onDismiss: () -> Unit) {
    var typed by remember { mutableStateOf("") }
    AtSheet(
        title = stringResource(S.string.bank_delete_title, count),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = count <= 50 || typed.trim() == count.toString(), onClick = onConfirm) {
                Text(stringResource(S.string.bank_delete_button), color = MaterialTheme.colorScheme.error)
            }
        }
    ) {
        Text(stringResource(S.string.bank_delete_body))
        if (count > 50) {
            OutlinedTextField(
                value = typed,
                onValueChange = { typed = it.take(6) },
                label = {
                    Text(stringResource(S.string.bank_delete_type, count))
                },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
        }
    }
}

@Composable
private fun ListNameDialog(current: String, onSave: (String) -> Unit, onDismiss: () -> Unit) {
    var name by remember { mutableStateOf(current) }
    AtSheet(
        title = stringResource(if (current.isEmpty()) S.string.bank_new_list else S.string.bank_list_rename),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = name.isNotBlank(), onClick = { onSave(name.trim()) }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        OutlinedTextField(
            value = name,
            onValueChange = { name = it.take(80) },
            label = {
                Text(stringResource(S.string.bank_new_list_hint))
            },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
    }
}

/** ↩️ Back to the bank (§2.14.5): a reason and a rest. [onSend] gets (reason, rest days). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun BackToBankDialog(busy: Boolean, onSend: (String, Int) -> Unit, onDismiss: () -> Unit) {
    val reasons = listOf(
        S.string.bank_reason_unreachable,
        S.string.bank_reason_not_now,
        S.string.bank_reason_next_session,
        S.string.bank_reason_wrong_number
    ).map { stringResource(it) }
    var reason by remember { mutableStateOf(reasons.first()) }
    var other by remember { mutableStateOf(false) }
    var otherText by remember { mutableStateOf("") }
    var rest by remember { mutableIntStateOf(30) }
    AtSheet(
        title = stringResource(S.string.bank_back),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy && (!other || otherText.isNotBlank()), onClick = {
                onSend(if (other) otherText.trim() else reason, rest)
            }) { Text(stringResource(S.string.bank_back_send)) }
        }
    ) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            reasons.forEach { r ->
                FilterChip(selected = !other && reason == r, onClick = {
                    other = false
                    reason = r
                }, label = { Text(r) })
            }
            FilterChip(selected = other, onClick = { other = true }, label = { Text(stringResource(S.string.bank_reason_other)) })
        }
        if (other) {
            OutlinedTextField(
                value = otherText,
                onValueChange = { otherText = it.take(200) },
                placeholder = {
                    Text(stringResource(S.string.bank_reason_hint))
                },
                modifier = Modifier.fillMaxWidth()
            )
        }
        Text(stringResource(S.string.bank_rest_title), style = MaterialTheme.typography.titleSmall)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf(0, 7, 30, 90).forEach { d ->
                FilterChip(selected = rest == d, onClick = { rest = d }, label = {
                    Text(if (d == 0) stringResource(S.string.bank_rest_none) else stringResource(S.string.bank_rest_days, d))
                })
            }
        }
    }
}

private fun groupedCount(n: Int): String = java.text.NumberFormat.getIntegerInstance().format(n)
