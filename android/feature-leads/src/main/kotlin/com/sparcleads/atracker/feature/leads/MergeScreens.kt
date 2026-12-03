package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.RadioButton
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
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Avatar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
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
                Button(onClick = {
                    notSame = null
                    scope.launch { repo.notTheSame(g.leads.map { it.id }).onSuccess { load() } }
                }) { Text(stringResource(S.string.dups_not_same)) }
            },
            dismissButton = { OutlinedButton(onClick = { notSame = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }

    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(
            stringResource(S.string.dups_title),
            onBack = onBack,
            subtitle = if (groups != null) stringResource(S.string.dups_groups, total) else null
        )
        LazyColumn(
            Modifier.fillMaxSize(),
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            val list = groups
            when {
                error != null -> item { Banner(error!!, c.danger, icon = AtIcons.TriangleAlert) }
                list == null -> item {
                    Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                }
                list.isEmpty() -> item { EmptyState(stringResource(S.string.dups_empty), icon = AtIcons.Layers) }
                else -> {
                    items(list) { g -> DupCard(g, onOpen, onMerge = { onMerge(g.leads) }, onNotSame = { notSame = g }) }
                    if (list.size < total) {
                        item {
                            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                                OutlinedButton(onClick = { load(more = true) }) { Text(stringResource(S.string.dups_load_more)) }
                            }
                        }
                    }
                }
            }
            item { Text(stringResource(S.string.dups_intro), style = At.type.bodySmall, color = c.textMuted) }
        }
    }
}

@Composable
private fun DupCard(g: DupGroup, onOpen: (String) -> Unit, onMerge: () -> Unit, onNotSame: () -> Unit) {
    val c = At.colors
    AtCard(padding = PaddingValues(0.dp)) {
        Text(
            stringResource(S.string.dups_group_title, g.number ?: g.leads.firstOrNull()?.phone.orEmpty(), g.leads.size),
            style = At.type.name,
            color = c.text,
            modifier = Modifier.padding(start = 14.dp, end = 14.dp, top = 14.dp)
        )
        g.leads.forEach { l ->
            ListLine(
                title = l.name,
                sub = listOfNotNull(listOfNotNull(l.phone, l.altPhone).joinToString(", ").ifEmpty { null }, l.stage, l.owner)
                    .joinToString(" · "),
                leading = { Avatar(l.name, size = 36.dp, letters = 2) },
                onClick = { onOpen(l.id) }
            ) {
                Icon(AtIcons.ChevronRight, contentDescription = null, tint = c.textFaint, modifier = Modifier.size(18.dp))
            }
        }
        HorizontalDivider(color = c.divider)
        Row(Modifier.padding(12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            AtButton(stringResource(S.string.dups_not_same), onNotSame, Modifier.weight(1f), kind = ButtonKind.Outline, compact = true)
            AtButton(
                stringResource(S.string.dups_merge, g.leads.size),
                onMerge,
                Modifier.weight(1f),
                icon = AtIcons.GitMerge,
                compact = true
            )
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
                Button(onClick = {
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
            dismissButton = { OutlinedButton(onClick = { confirming = false }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }

    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.merge_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            CapText(stringResource(S.string.merge_which_stays))
            RowGroup(
                rows = leads.map<DupLead, @Composable () -> Unit> { l ->
                    {
                        ListLine(
                            title = l.name,
                            sub = listOfNotNull(l.phone, l.stage, l.owner).joinToString(" · "),
                            leading = { Avatar(l.name, size = 36.dp, letters = 2) },
                            onClick = { main = l.id }
                        ) {
                            if (main == l.id) Pill(stringResource(S.string.merge_main), c.info)
                            RadioButton(selected = main == l.id, onClick = { main = l.id })
                        }
                    }
                }
            )
            val p = preview
            if (p != null && p.differs.isNotEmpty()) {
                CapText(stringResource(S.string.merge_differ))
                AtCard {
                    p.differs.forEach { (field, values) ->
                        Text(stringResource(mergeFieldLabel(field)), style = At.type.name, color = c.text)
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            values.forEach { v ->
                                val label = when (val x = v.value) {
                                    null, JsonNull -> stringResource(S.string.merge_empty_value)
                                    is JsonPrimitive -> x.content
                                    else -> x.toString()
                                } + " · " + leads.firstOrNull { it.id == v.leadId }?.name.orEmpty()
                                FilterPill(label, selected = (chosen[field] ?: main) == v.leadId, onClick = { chosen[field] = v.leadId })
                            }
                        }
                    }
                }
            }
            p?.let {
                Banner(stringResource(S.string.merge_moving, it.calls, it.followUps, it.stars), c.info, icon = AtIcons.Info)
            }
            Text(stringResource(S.string.merge_notes), style = At.type.bodySmall, color = c.textMuted)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
        }
        BottomActionBar {
            AtButton(
                stringResource(S.string.merge_button),
                { confirming = true },
                Modifier.weight(1f),
                icon = AtIcons.GitMerge,
                enabled = !busy && error == null && preview != null
            )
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
