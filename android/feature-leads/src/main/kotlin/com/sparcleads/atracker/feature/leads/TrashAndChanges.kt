package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ChangeKind
import com.sparcleads.atracker.core.model.ChangeLine
import com.sparcleads.atracker.core.model.ChangePeriod
import com.sparcleads.atracker.core.model.DeletedLead
import com.sparcleads.atracker.core.model.HandoverPerson
import com.sparcleads.atracker.core.ui.BackButton
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.TextButton
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.launch

/** 🗑 Deleted leads (§2.21 additions): search, 30 a page, Restore one or up to 200 marked. */
@Composable
fun DeletedLeadsScreen(repo: LeadRepository, zone: ZoneId, onOpen: (String) -> Unit, onBack: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var q by remember { mutableStateOf("") }
    var rows by remember { mutableStateOf<List<DeletedLead>?>(null) }
    var more by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    var confirm by remember { mutableStateOf<List<DeletedLead>?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    val marked = remember { mutableStateListOf<String>() }
    BackHandler(onBack = onBack)
    LaunchedEffect(q, reload) {
        rows = null
        marked.clear()
        repo.deletedLeads(q.ifBlank { null }, 0).onSuccess {
            rows = it
            more = it.size == 30
        }.onFailure { error = it.message }
    }
    confirm?.let { list ->
        AlertDialog(
            onDismissRequest = { confirm = null },
            title = {
                Text(
                    if (list.size == 1) {
                        stringResource(S.string.trash_restore_one, list.first().name)
                    } else {
                        stringResource(S.string.trash_restore_many, list.size)
                    }
                )
            },
            text = { Text(stringResource(S.string.trash_restore_body)) },
            confirmButton = {
                TextButton(onClick = {
                    confirm = null
                    scope.launch {
                        repo.restoreLeads(list.map { it.id }).onSuccess { r ->
                            message = context.getString(S.string.trash_restored, r.restored) +
                                if (r.unassigned > 0) " " + context.getString(S.string.trash_unassigned, r.unassigned) else ""
                            reload++
                        }.onFailure { error = it.message }
                    }
                }) { Text(stringResource(S.string.lead_restore)) }
            },
            dismissButton = { TextButton(onClick = { confirm = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                BackButton(onBack)
                Text(stringResource(S.string.trash_title), style = MaterialTheme.typography.titleLarge)
            }
            OutlinedTextField(
                value = q,
                onValueChange = { q = it.take(60) },
                label = { Text(stringResource(S.string.trash_search)) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp)
            )
            message?.let { Text(it, color = MaterialTheme.colorScheme.primary, modifier = Modifier.padding(12.dp)) }
            error?.let { Text(it, color = MaterialTheme.colorScheme.error, modifier = Modifier.padding(12.dp)) }
            val list = rows
            when {
                list == null -> if (error == null) CircularProgressIndicator(Modifier.padding(24.dp))
                list.isEmpty() -> Text(stringResource(S.string.trash_empty), Modifier.padding(24.dp))
                else -> LazyColumn(Modifier.weight(1f).padding(horizontal = 12.dp)) {
                    items(list, key = { it.id }) { d ->
                        Row(Modifier.fillMaxWidth().clickable { onOpen(d.id) }, verticalAlignment = Alignment.CenterVertically) {
                            Checkbox(checked = d.id in marked, onCheckedChange = { on ->
                                if (on && marked.size < 200) marked.add(d.id) else marked.remove(d.id)
                            })
                            Column(Modifier.weight(1f)) {
                                Text(d.name)
                                Text(
                                    listOfNotNull(d.phone, LeadTime.dayTime(d.deletedAt, zone), d.deletedBy).joinToString(" · "),
                                    style = MaterialTheme.typography.bodySmall
                                )
                            }
                            TextButton(onClick = { confirm = listOf(d) }) { Text(stringResource(S.string.lead_restore)) }
                        }
                    }
                    if (more) {
                        item {
                            TextButton(onClick = {
                                scope.launch {
                                    repo.deletedLeads(q.ifBlank { null }, list.size).onSuccess {
                                        rows = list + it
                                        more = it.size == 30
                                    }
                                }
                            }) { Text(stringResource(S.string.bank_more)) }
                        }
                    }
                }
            }
            if (marked.isNotEmpty()) {
                Row(Modifier.padding(8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Button(onClick = { confirm = list.orEmpty().filter { it.id in marked } }) {
                        Text(stringResource(S.string.trash_restore_marked, marked.size))
                    }
                    TextButton(onClick = { marked.clear() }) { Text(stringResource(S.string.common_cancel)) }
                }
            }
        }
    }
}

@Composable
private fun kindLabel(k: ChangeKind): String = stringResource(
    when (k) {
        ChangeKind.STAGE -> S.string.chg_stage
        ChangeKind.TAG -> S.string.chg_tag
        ChangeKind.CALL -> S.string.chg_call
        ChangeKind.NOTE -> S.string.chg_note
        ChangeKind.NEXT_CALL -> S.string.chg_next_call
        ChangeKind.ASSIGN -> S.string.chg_assign
        ChangeKind.RATING -> S.string.chg_rating
        ChangeKind.DETAILS -> S.string.chg_details
        ChangeKind.VISIT -> S.string.chg_visit
        ChangeKind.REMOVED_ENTRY -> S.string.chg_removed_entry
        ChangeKind.ADDED -> S.string.chg_added
        ChangeKind.MERGED -> S.string.chg_merged
        ChangeKind.OTHER -> S.string.chg_other
    }
)

/**
 * The change log (§2.22): period, "Whose changes?", kind chips with counts and a search; 50 lines a
 * page; a delete line offers Restore. Tapping a line opens the lead.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ChangeLogScreen(repo: LeadRepository, zone: ZoneId, onOpen: (String) -> Unit, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var period by remember { mutableStateOf(ChangePeriod.TODAY) }
    var person by remember { mutableStateOf<String?>(null) }
    var kind by remember { mutableStateOf<ChangeKind?>(null) }
    var q by remember { mutableStateOf("") }
    var people by remember { mutableStateOf<List<HandoverPerson>>(emptyList()) }
    var counts by remember { mutableStateOf<Map<String, Int>>(emptyMap()) }
    var rows by remember { mutableStateOf<List<ChangeLine>?>(null) }
    var more by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    BackHandler(onBack = onBack)
    val (from, to) = period.range(LocalDate.now(zone))
    LaunchedEffect(Unit) { repo.changePeople().onSuccess { people = it } }
    LaunchedEffect(period, person, kind, q, reload) {
        rows = null
        error = null
        repo.changeCounts(from.toString(), to.toString(), person, q.ifBlank { null }).onSuccess { counts = it }
        repo.changeFeed(from.toString(), to.toString(), person, kind?.let { listOf(it.key) }, q.ifBlank { null }, null)
            .onSuccess {
                rows = it
                more = it.size == 50
            }
            .onFailure { error = it.message }
    }
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                BackButton(onBack)
                Column {
                    Text(stringResource(S.string.chg_title), style = MaterialTheme.typography.titleLarge)
                    Text(stringResource(S.string.chg_subtitle), style = MaterialTheme.typography.bodySmall)
                }
            }
            LazyColumn(Modifier.weight(1f).padding(horizontal = 12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                item {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        listOf(
                            ChangePeriod.TODAY to S.string.exp_today,
                            ChangePeriod.YESTERDAY to S.string.chg_yesterday,
                            ChangePeriod.THIS_WEEK to S.string.chg_this_week,
                            ChangePeriod.THIS_MONTH to S.string.exp_this_month
                        ).forEach { (p, s) ->
                            FilterChip(selected = period == p, onClick = { period = p }, label = { Text(stringResource(s)) })
                        }
                    }
                    ChoiceButton(
                        label = stringResource(S.string.chg_whose),
                        options = people.map { it.userId to it.name },
                        selected = person,
                        none = stringResource(S.string.chg_everyone)
                    ) { person = it }
                    OutlinedTextField(
                        value = q,
                        onValueChange = { q = it.take(60) },
                        label = { Text(stringResource(S.string.chg_search)) },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        FilterChip(selected = kind == null, onClick = { kind = null }, label = {
                            Text(stringResource(S.string.bank_all) + " · " + counts.values.sum())
                        })
                        ChangeKind.entries.filter { (counts[it.key] ?: 0) > 0 || kind == it }.forEach { k ->
                            FilterChip(selected = kind == k, onClick = { kind = if (kind == k) null else k }, label = {
                                Text(kindLabel(k) + " · " + (counts[k.key] ?: 0))
                            })
                        }
                    }
                }
                error?.let { e -> item { Text(e, color = MaterialTheme.colorScheme.error) } }
                val list = rows
                when {
                    list == null && error == null -> item { CircularProgressIndicator(Modifier.padding(24.dp)) }
                    list != null && list.isEmpty() -> item { Text(stringResource(S.string.chg_empty), Modifier.padding(24.dp)) }
                    list != null -> {
                        items(list, key = { it.id }) { c ->
                            Row(
                                Modifier.fillMaxWidth().clickable {
                                    onOpen(c.leadId)
                                }.padding(vertical = 6.dp),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Column(Modifier.weight(1f)) {
                                    Text(stringResource(activityLabel(c.action)))
                                    Text(
                                        listOfNotNull(LeadTime.dayTime(c.at, zone), c.user, kindLabel(ChangeKind.of(c.kind)), c.lead)
                                            .joinToString(" · "),
                                        style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant
                                    )
                                }
                                if (c.canRestore) {
                                    TextButton(onClick = {
                                        scope.launch { repo.restore(c.id).onSuccess { reload++ }.onFailure { error = it.message } }
                                    }) { Text(stringResource(S.string.lead_restore)) }
                                }
                            }
                        }
                        if (more) {
                            item {
                                TextButton(onClick = {
                                    scope.launch {
                                        repo.changeFeed(
                                            from.toString(),
                                            to.toString(),
                                            person,
                                            kind?.let {
                                                listOf(it.key)
                                            },
                                            q.ifBlank { null },
                                            list.last()
                                        )
                                            .onSuccess {
                                                rows = list + it
                                                more = it.size == 50
                                            }
                                    }
                                }) { Text(stringResource(S.string.bank_more)) }
                            }
                        }
                    }
                }
            }
        }
    }
}
