package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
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
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ConfigChange
import com.sparcleads.atracker.core.model.ConfigPartChange
import com.sparcleads.atracker.core.model.ConfigText
import com.sparcleads.atracker.core.model.ConfigVersionRow
import com.sparcleads.atracker.core.model.PackPartDiff
import com.sparcleads.atracker.core.model.SupportText
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.Pill
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.jsonObject

// Settings → Configuration history (§8.2 item 3): who changed what, the diff, roll back; and promote the
// practice space's configuration to live (§8.2 item 2).

private val diffJson = Json { ignoreUnknownKeys = true }

@Composable
fun ConfigHistoryScreen(repo: LeadRepository, zone: ZoneId, onBack: () -> Unit) {
    var tab by remember { mutableStateOf("history") }
    BackHandler(onBack = onBack)
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.hub_confighistory_t), onBack = onBack)
        Row(Modifier.padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            FilterPill(stringResource(S.string.cfg_tab_history), tab == "history", { tab = "history" })
            FilterPill(stringResource(S.string.cfg_tab_promote), tab == "promote", { tab = "promote" })
        }
        if (tab == "history") HistoryTab(repo, zone) else PromoteTab(repo)
    }
}

@Composable
private fun HistoryTab(repo: LeadRepository, zone: ZoneId) {
    var rows by remember { mutableStateOf<List<ConfigVersionRow>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var open by remember { mutableStateOf<ConfigVersionRow?>(null) }
    var tick by remember { mutableIntStateOf(0) }
    LaunchedEffect(tick) { repo.configHistory().onSuccess { rows = it }.onFailure { error = it.message } }
    val c = At.colors
    val fmt = remember { DateTimeFormatter.ofPattern("d MMM yyyy, h:mm a") }
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
        if (rows?.isEmpty() == true) EmptyState(stringResource(S.string.cfg_empty))
        rows?.forEach { r ->
            AtCard(Modifier.fillMaxWidth(), onClick = { open = r }) {
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(
                            r.label ?: kindTitle(r.kind),
                            style = At.type.name,
                            color = c.text,
                            modifier = Modifier.weight(1f, fill = false)
                        )
                        Text("v${r.version}", style = At.type.label, color = c.textMuted)
                        if (r.byPlatform) Pill(stringResource(S.string.cfg_by_platform), c.ai)
                        if (r.status == "rolled_back") Pill(stringResource(S.string.cfg_rolled_back), c.neutral)
                    }
                    Text(
                        listOfNotNull(
                            r.label?.let { kindTitle(r.kind) },
                            r.by,
                            SupportText.instant(r.at)?.atZone(zone)?.format(fmt)
                        ).joinToString(" · "),
                        style = At.type.bodySmall,
                        color = c.textMuted
                    )
                }
            }
        }
    }
    open?.let { r -> VersionDialog(repo, r, onClose = { open = null }, onChanged = { tick++ }) }
}

@Composable
private fun kindTitle(kind: String): String = when {
    kind.startsWith("settings:") -> stringResource(S.string.cfg_kind_setting, ConfigText.objectName(kind))
    kind == "pack_apply" -> stringResource(S.string.cfg_kind_pack)
    else -> kind.replace('_', ' ').replaceFirstChar { it.uppercase() }
}

@Composable
private fun VersionDialog(repo: LeadRepository, r: ConfigVersionRow, onClose: () -> Unit, onChanged: () -> Unit) {
    var fields by remember { mutableStateOf<List<ConfigChange>?>(null) }
    var parts by remember { mutableStateOf<List<ConfigPartChange>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var ask by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(r.id) {
        repo.configVersion(r.id).onSuccess { v ->
            val diff = (v["diff"] as? JsonArray).orEmpty().map { it.jsonObject }
            if (ConfigText.isPartDiff(diff)) {
                parts = diff.map { diffJson.decodeFromJsonElement(ConfigPartChange.serializer(), it) }
            } else {
                fields = diff.map { diffJson.decodeFromJsonElement(ConfigChange.serializer(), it) }
            }
        }.onFailure { error = it.message }
    }
    val c = At.colors
    AlertDialog(
        onDismissRequest = onClose,
        title = { Text(r.label ?: kindTitle(r.kind)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                error?.let { Text(it, color = c.danger.fg, style = At.type.bodySmall) }
                fields?.let { list ->
                    if (list.isEmpty()) Text(stringResource(S.string.cfg_no_diff), style = At.type.bodySmall, color = c.textMuted)
                    list.forEach { ch -> ChangeLine(ch) }
                }
                parts?.forEach { p ->
                    Text(partTitle(p.part), style = At.type.name, color = c.text)
                    p.changes.take(20).forEach { ch -> ChangeLine(ch) }
                }
                if (ask) {
                    Text(stringResource(S.string.cfg_rollback_q), style = At.type.body, color = c.warn.fg)
                }
            }
        },
        confirmButton = {
            if (r.canRollBack) {
                TextButton(enabled = !busy, onClick = {
                    if (!ask) {
                        ask = true
                    } else {
                        busy = true
                        scope.launch {
                            repo.configRollback(r.id).onSuccess {
                                onChanged()
                                onClose()
                            }.onFailure { error = it.message }
                            busy = false
                        }
                    }
                }) { Text("↩ " + stringResource(S.string.cfg_rollback)) }
            }
        },
        dismissButton = { TextButton(onClick = onClose) { Text(stringResource(S.string.common_close)) } }
    )
}

@Composable
private fun ChangeLine(ch: ConfigChange) {
    val c = At.colors
    Column {
        ch.field?.let { Text(it, style = At.type.label, color = c.textMuted) }
        Text("− " + ConfigText.short(ch.before), style = At.type.bodySmall, color = c.danger.fg)
        Text("+ " + ConfigText.short(ch.after), style = At.type.bodySmall, color = c.ok.fg)
    }
}

@Composable
private fun partTitle(part: String): String = when (part) {
    "settings" -> stringResource(S.string.cfg_part_settings)
    "modules" -> stringResource(S.string.cfg_part_modules)
    "terminology" -> stringResource(S.string.cfg_part_terminology)
    "roles" -> stringResource(S.string.cfg_part_roles)
    "fields" -> stringResource(S.string.cfg_part_fields)
    "courses" -> stringResource(S.string.hub_courses_t)
    "stages" -> stringResource(S.string.hub_stages_t)
    "sources" -> stringResource(S.string.hub_sources_t)
    "not_now_reasons" -> stringResource(S.string.hub_notnow_t)
    "tags" -> stringResource(S.string.hub_tags_t)
    "templates" -> stringResource(S.string.hub_templates_t)
    "concessions" -> stringResource(S.string.hub_concessions_t)
    "numbers" -> stringResource(S.string.hub_numbers_t)
    "documents" -> stringResource(S.string.hub_documents_t)
    "approvals" -> stringResource(S.string.hub_approvals_t)
    else -> part
}

@Composable
private fun PromoteTab(repo: LeadRepository) {
    var diff by remember { mutableStateOf<Map<String, PackPartDiff>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var done by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var tick by remember { mutableIntStateOf(0) }
    val chosen = remember { mutableStateListOf<String>() }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tick) {
        repo.sandboxPreview().onSuccess { d ->
            diff = d
            chosen.clear()
            chosen.addAll(d.filterValues { it.count > 0 }.keys)
        }.onFailure { error = it.message }
    }
    val c = At.colors
    val doneText = stringResource(S.string.cfg_promoted)
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Banner(stringResource(S.string.cfg_promote_intro), c.info, icon = AtIcons.Info)
        error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
        done?.let { Banner(it, c.ok, icon = AtIcons.Check) }
        val parts = diff?.filterValues { it.count > 0 }.orEmpty()
        if (diff != null && parts.isEmpty()) EmptyState(stringResource(S.string.cfg_promote_same))
        parts.forEach { (part, d) ->
            AtCard(Modifier.fillMaxWidth()) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Checkbox(checked = part in chosen, onCheckedChange = { if (it) chosen.add(part) else chosen.remove(part) })
                    Column(Modifier.weight(1f)) {
                        Text(partTitle(part), style = At.type.name, color = c.text)
                        Text(
                            stringResource(S.string.cfg_promote_counts, d.added.size, d.changed.size),
                            style = At.type.bodySmall,
                            color = c.textMuted
                        )
                        (d.added.map { "+ $it" } + d.changed.map { "~ ${it.key} (${it.fields.joinToString()})" }).take(8).forEach {
                            Text(it, style = At.type.label, color = c.textMuted)
                        }
                    }
                }
            }
        }
        if (parts.isNotEmpty()) {
            Button(onClick = {
                busy = true
                error = null
                scope.launch {
                    repo.sandboxPromote(chosen.toList()).onSuccess {
                        done = doneText
                        tick++
                    }.onFailure { error = it.message }
                    busy = false
                }
            }, enabled = !busy && chosen.isNotEmpty(), modifier = Modifier.fillMaxWidth()) {
                Text(stringResource(S.string.cfg_promote))
            }
            OutlinedButton(onClick = { tick++ }, modifier = Modifier.fillMaxWidth()) { Text("🔄 " + stringResource(S.string.cfg_refresh)) }
        }
    }
}
