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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.DupGroup
import com.sparcleads.atracker.core.model.DupLead
import com.sparcleads.atracker.core.model.MergePreview
import com.sparcleads.atracker.core.ui.BackButton
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.Card
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.TextButton
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive

/** More → Possible duplicates (§2.11.1): groups sharing a number, Merge or Not the same. */
@Composable
fun DuplicatesScreen(repo: LeadRepository, onOpen: (String) -> Unit, onMerge: (List<DupLead>) -> Unit, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var groups by remember { mutableStateOf<List<DupGroup>?>(null) }
    var total by remember { mutableStateOf(0) }
    var error by remember { mutableStateOf<String?>(null) }
    var notSame by remember { mutableStateOf<DupGroup?>(null) }
    BackHandler(onBack = onBack)

    fun load(more: Boolean = false) {
        scope.launch {
            repo.duplicateGroups(if (more) groups.orEmpty().size else 0)
                .onSuccess { g ->
                    groups = if (more) groups.orEmpty() + g.groups else g.groups
                    total = g.total
                }
                .onFailure { e -> error = e.message }
        }
    }
    // reload each time the screen shows
    LaunchedEffect(Unit) { load() }

    notSame?.let { g ->
        AlertDialog(
            onDismissRequest = { notSame = null },
            title = { Text(stringResource(S.string.dups_not_same_title)) },
            text = { Text(stringResource(S.string.dups_not_same_body)) },
            confirmButton = {
                TextButton(onClick = {
                    notSame = null
                    scope.launch { repo.notTheSame(g.leads.map { it.id }).onSuccess { load() } }
                }) { Text(stringResource(S.string.dups_not_same)) }
            },
            dismissButton = { TextButton(onClick = { notSame = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }

    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                BackButton(onBack)
                Column(Modifier.weight(1f)) {
                    Text(stringResource(S.string.dups_title), style = MaterialTheme.typography.titleLarge)
                    if (groups != null) Text(stringResource(S.string.dups_groups, total), style = MaterialTheme.typography.bodySmall)
                }
            }
            Text(
                stringResource(S.string.dups_intro),
                style = MaterialTheme.typography.bodySmall,
                modifier = Modifier.padding(horizontal = 16.dp)
            )
            when {
                error != null -> Text(error!!, color = MaterialTheme.colorScheme.error, modifier = Modifier.padding(16.dp))
                groups == null -> CircularProgressIndicator(Modifier.padding(24.dp))
                groups!!.isEmpty() -> Text(stringResource(S.string.dups_empty), Modifier.padding(24.dp))
                else -> LazyColumn(Modifier.padding(horizontal = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    items(groups!!) { g ->
                        Card(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
                            Column(Modifier.padding(12.dp)) {
                                g.leads.forEach { l ->
                                    Column(Modifier.fillMaxWidth().clickable { onOpen(l.id) }.padding(vertical = 4.dp)) {
                                        Text(l.name)
                                        Text(
                                            listOfNotNull(
                                                listOfNotNull(l.phone, l.altPhone).joinToString(", "),
                                                l.stage,
                                                l.owner
                                            ).joinToString(" · "),
                                            style = MaterialTheme.typography.bodySmall
                                        )
                                    }
                                }
                                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Button(onClick = { onMerge(g.leads) }) { Text(stringResource(S.string.dups_merge, g.leads.size)) }
                                    OutlinedButton(onClick = { notSame = g }) { Text(stringResource(S.string.dups_not_same)) }
                                }
                            }
                        }
                    }
                    if (groups!!.size < total) {
                        item { TextButton(onClick = { load(more = true) }) { Text(stringResource(S.string.dups_load_more)) } }
                    }
                }
            }
        }
    }
}

/** The merge screen (§2.11.2): which lead stays, which values to keep, what moves, confirm. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun MergeScreen(repo: LeadRepository, leads: List<DupLead>, onMerged: (String) -> Unit, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    // the oldest stays by default (the admitted one is required by the server when there is one)
    var main by remember { mutableStateOf(leads.minByOrNull { it.createdAt.orEmpty() }?.id ?: leads.first().id) }
    var preview by remember { mutableStateOf<MergePreview?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var confirming by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    val chosen = remember { mutableStateMapOf<String, String>() }
    val others = leads.map { it.id }.filter { it != main }
    BackHandler(onBack = onBack)

    LaunchedEffect(main) {
        chosen.clear()
        error = null
        repo.mergePreview(main, others).onSuccess { preview = it }.onFailure { e -> error = e.message }
    }

    if (confirming) {
        AlertDialog(
            onDismissRequest = { confirming = false },
            title = { Text(stringResource(S.string.merge_confirm_title)) },
            text = { Text(stringResource(S.string.merge_confirm_body, leads.size, leads.first { it.id == main }.name)) },
            confirmButton = {
                TextButton(onClick = {
                    confirming = false
                    busy = true
                    scope.launch {
                        repo.merge(main, others, chosen.toMap())
                            .onSuccess { onMerged(main) }
                            .onFailure { e -> error = e.message }
                        busy = false
                    }
                }) { Text(stringResource(S.string.merge_button)) }
            },
            dismissButton = { TextButton(onClick = { confirming = false }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }

    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                BackButton(onBack)
                Text(stringResource(S.string.merge_title), style = MaterialTheme.typography.titleLarge)
            }
            Column(Modifier.verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(stringResource(S.string.merge_which_stays), style = MaterialTheme.typography.titleSmall)
                leads.forEach { l ->
                    Row(Modifier.fillMaxWidth().clickable { main = l.id }, verticalAlignment = Alignment.CenterVertically) {
                        RadioButton(selected = main == l.id, onClick = { main = l.id })
                        Column {
                            Text(l.name + if (main == l.id) " " + stringResource(S.string.merge_main) else "")
                            Text(listOfNotNull(l.phone, l.stage, l.owner).joinToString(" · "), style = MaterialTheme.typography.bodySmall)
                        }
                    }
                }
                val p = preview
                if (p != null && p.differs.isNotEmpty()) {
                    Text(stringResource(S.string.merge_differ), style = MaterialTheme.typography.titleSmall)
                    p.differs.forEach { (field, values) ->
                        Text(stringResource(mergeFieldLabel(field)), style = MaterialTheme.typography.labelMedium)
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            values.forEach { v ->
                                val label = when (val x = v.value) {
                                    null, JsonNull -> stringResource(S.string.merge_empty_value)
                                    is JsonPrimitive -> x.content
                                    else -> x.toString()
                                } + " · " + leads.firstOrNull { it.id == v.leadId }?.name.orEmpty()
                                FilterChip(
                                    selected = (chosen[field] ?: main) == v.leadId,
                                    onClick = { chosen[field] = v.leadId },
                                    label = { Text(label) }
                                )
                            }
                        }
                    }
                }
                Text(stringResource(S.string.merge_notes), style = MaterialTheme.typography.bodySmall)
                p?.let {
                    Text(
                        stringResource(S.string.merge_moving, it.calls, it.followUps, it.stars),
                        style = MaterialTheme.typography.bodySmall
                    )
                }
                error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
                Button(enabled = !busy && error == null && preview != null, onClick = { confirming = true }) {
                    Text(stringResource(S.string.merge_button))
                }
            }
        }
    }
}

internal fun mergeFieldLabel(field: String) = when (field) {
    "stage_id" -> S.string.merge_field_stage_id
    "assigned_to" -> S.string.merge_field_assigned_to
    "source_id" -> S.string.merge_field_source_id
    "rating" -> S.string.merge_field_rating
    "email" -> S.string.merge_field_email
    "guardian_name" -> S.string.merge_field_guardian_name
    "guardian_phone" -> S.string.merge_field_guardian_phone
    "guardian_relation" -> S.string.merge_field_guardian_relation
    "referred_by" -> S.string.merge_field_referred_by
    "lead_type_id" -> S.string.merge_field_lead_type_id
    else -> S.string.merge_field_campaign_id
}
