package com.sparcleads.atracker.feature.leads

import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Switch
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
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ApiKeyRow
import com.sparcleads.atracker.core.model.IntegrationText
import com.sparcleads.atracker.core.model.Integrations
import com.sparcleads.atracker.core.model.SupportText
import com.sparcleads.atracker.core.model.Webhook
import com.sparcleads.atracker.core.model.WebhookDelivery
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.TextButton
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlinx.coroutines.launch

// Settings → Integrations (§8.3): webhooks with their delivery log, API keys, and how to send leads in.

@Composable
fun IntegrationsScreen(repo: LeadRepository, zone: ZoneId, onBack: () -> Unit) {
    var data by remember { mutableStateOf<Integrations?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var tick by remember { mutableIntStateOf(0) }
    var editing by remember { mutableStateOf<Webhook?>(null) }
    var log by remember { mutableStateOf<Webhook?>(null) }
    var newKey by remember { mutableStateOf(false) }
    var shown by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val copied = stringResource(S.string.int_copied)
    BackHandler(onBack = onBack)
    LaunchedEffect(tick) { repo.integrations().onSuccess { data = it }.onFailure { error = it.message } }
    fun act(block: suspend () -> Result<*>) {
        scope.launch {
            error = null
            block().onSuccess { tick++ }.onFailure { error = it.message }
        }
    }
    fun copy(text: String) {
        copyText(context, text)
        Toast.makeText(context, copied, Toast.LENGTH_SHORT).show()
    }
    val c = At.colors
    val fmt = remember { DateTimeFormatter.ofPattern("d MMM, h:mm a") }
    fun time(iso: String?) = SupportText.instant(iso)?.atZone(zone)?.format(fmt) ?: "—"
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.int_title), onBack = onBack)
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            val d = data ?: return@Column
            Row(verticalAlignment = Alignment.CenterVertically) {
                CapText(stringResource(S.string.int_webhooks), Modifier.weight(1f))
                TextButton(onClick = {
                    editing = Webhook(events = listOf("lead.created"))
                }) { Text(stringResource(S.string.int_add_webhook)) }
            }
            Text(stringResource(S.string.int_webhooks_hint), style = At.type.bodySmall, color = c.textMuted)
            if (d.webhooks.isEmpty()) EmptyState(stringResource(S.string.int_no_webhooks), icon = AtIcons.Link)
            d.webhooks.forEach { w ->
                AtCard(Modifier.fillMaxWidth()) {
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text(w.name, style = At.type.name, color = c.text, modifier = Modifier.weight(1f))
                            Pill(
                                stringResource(
                                    when (w.health) {
                                        "off" -> S.string.int_off
                                        "failing" -> S.string.int_failing
                                        else -> S.string.int_working
                                    }
                                ),
                                when (w.health) {
                                    "off" -> c.neutral
                                    "failing" -> c.danger
                                    else -> c.ok
                                }
                            )
                        }
                        Text(w.url, style = At.type.bodySmall, color = c.textMuted)
                        Text(w.events.joinToString(", "), style = At.type.bodySmall, color = c.text)
                        Text(
                            stringResource(S.string.int_stats, w.ok7d, w.dead7d, w.waiting),
                            style = At.type.bodySmall,
                            color = c.textMuted
                        )
                        (w.disabledReason ?: w.lastError)?.let { Text(it, style = At.type.bodySmall, color = c.danger.fg) }
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            OutlinedButton(onClick = { act { repo.webhookTest(w.id) } }) { Text(stringResource(S.string.int_test)) }
                            OutlinedButton(onClick = { log = w }) { Text(stringResource(S.string.int_log)) }
                            OutlinedButton(onClick = { editing = w }) { Text(stringResource(S.string.int_edit)) }
                            OutlinedButton(onClick = {
                                act { repo.webhookRotate(w.id).onSuccess { shown = it.secret } }
                            }) { Text(stringResource(S.string.int_rotate)) }
                        }
                    }
                }
            }

            Row(verticalAlignment = Alignment.CenterVertically) {
                CapText(stringResource(S.string.int_keys), Modifier.weight(1f))
                TextButton(onClick = { newKey = true }) { Text(stringResource(S.string.int_new_key)) }
            }
            if (d.apiKeys.isEmpty()) EmptyState(stringResource(S.string.int_no_keys), icon = AtIcons.KeyRound)
            d.apiKeys.forEach { k -> KeyCard(k, ::time) { act { repo.apiKeyRevoke(k.id) } } }

            CapText(stringResource(S.string.int_how))
            AtCard(Modifier.fillMaxWidth()) {
                val url = remember { repo.leadApiUrl() }
                val example = IntegrationText.curlExample(url)
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(stringResource(S.string.int_how_body), style = At.type.body, color = c.text)
                    SelectionContainer { Text(example, style = At.type.bodySmall.copy(fontFamily = FontFamily.Monospace), color = c.text) }
                    OutlinedButton(onClick = { copy(example) }) { Text(stringResource(S.string.int_copy)) }
                    Text(stringResource(S.string.int_how_sign), style = At.type.bodySmall, color = c.textMuted)
                }
            }
        }
    }

    editing?.let { w ->
        WebhookDialog(
            hook = w,
            events = data?.events.orEmpty(),
            onDismiss = { editing = null },
            onDelete = if (w.id.isNotEmpty()) {
                {
                    editing = null
                    act { repo.webhookDelete(w.id) }
                }
            } else {
                null
            },
            onSave = { name, url, ev, active ->
                editing = null
                act { repo.webhookSave(w.id.ifEmpty { null }, name, url, ev, active).onSuccess { r -> r.secret?.let { shown = it } } }
            }
        )
    }
    log?.let { w -> DeliveriesDialog(repo, w, ::time, onDismiss = { log = null }) }
    if (newKey) {
        var name by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { newKey = false },
            title = { Text(stringResource(S.string.int_new_key)) },
            text = {
                OutlinedTextField(name, { name = it.take(80) }, label = { Text(stringResource(S.string.int_key_name)) }, singleLine = true)
            },
            confirmButton = {
                Button(onClick = {
                    newKey = false
                    act { repo.apiKeyCreate(name.trim(), null).onSuccess { shown = it.key } }
                }, enabled = name.isNotBlank()) { Text(stringResource(S.string.int_create)) }
            },
            dismissButton = { TextButton(onClick = { newKey = false }) { Text(stringResource(S.string.int_cancel)) } }
        )
    }
    shown?.let { secret ->
        AlertDialog(
            onDismissRequest = { shown = null },
            title = { Text(stringResource(S.string.int_shown_title)) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Banner(stringResource(S.string.int_shown_once), c.warn, icon = AtIcons.TriangleAlert)
                    SelectionContainer { Text(secret, style = At.type.body.copy(fontFamily = FontFamily.Monospace), color = c.text) }
                }
            },
            confirmButton = { Button(onClick = { copy(secret) }) { Text(stringResource(S.string.int_copy)) } },
            dismissButton = { TextButton(onClick = { shown = null }) { Text(stringResource(S.string.int_done)) } }
        )
    }
}

@Composable
private fun KeyCard(k: ApiKeyRow, time: (String?) -> String, onRevoke: () -> Unit) {
    val c = At.colors
    var confirm by remember { mutableStateOf(false) }
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(k.name, style = At.type.name, color = c.text, modifier = Modifier.weight(1f))
                if (k.revoked) Pill(stringResource(S.string.int_revoked), c.neutral)
            }
            Text("${k.prefix}…", style = At.type.bodySmall.copy(fontFamily = FontFamily.Monospace), color = c.textMuted)
            Text(stringResource(S.string.int_key_used, k.useCount, time(k.lastUsedAt)), style = At.type.bodySmall, color = c.textMuted)
            if (!k.revoked) {
                if (confirm) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Button(onClick = onRevoke) { Text(stringResource(S.string.int_revoke_yes)) }
                        TextButton(onClick = { confirm = false }) { Text(stringResource(S.string.int_cancel)) }
                    }
                } else {
                    OutlinedButton(onClick = { confirm = true }) { Text(stringResource(S.string.int_revoke)) }
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun WebhookDialog(
    hook: Webhook,
    events: List<String>,
    onDismiss: () -> Unit,
    onDelete: (() -> Unit)?,
    onSave: (String, String, List<String>, Boolean) -> Unit
) {
    var name by remember { mutableStateOf(hook.name) }
    var url by remember { mutableStateOf(hook.url) }
    var active by remember { mutableStateOf(hook.id.isEmpty() || hook.active) }
    val chosen = remember { mutableStateListOf<String>().apply { addAll(hook.events) } }
    val urlOk = IntegrationText.urlLooksOk(url)
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(if (hook.id.isEmpty()) S.string.int_add_webhook else S.string.int_edit)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(name, { name = it.take(80) }, label = { Text(stringResource(S.string.int_name)) }, singleLine = true)
                OutlinedTextField(
                    url,
                    { url = it.trim().take(500) },
                    label = { Text(stringResource(S.string.int_url)) },
                    singleLine = true,
                    isError = url.isNotEmpty() && !urlOk
                )
                CapText(stringResource(S.string.int_events))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    events.forEach { e ->
                        FilterPill(e, e in chosen, onClick = { if (e in chosen) chosen.remove(e) else chosen.add(e) })
                    }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(S.string.int_active), style = At.type.body, color = At.colors.text, modifier = Modifier.weight(1f))
                    Switch(active, { active = it })
                }
                onDelete?.let { TextButton(onClick = it) { Text(stringResource(S.string.int_delete), color = At.colors.danger.fg) } }
            }
        },
        confirmButton = {
            Button(
                onClick = { onSave(name.trim(), url.trim(), chosen.toList(), active) },
                enabled = name.isNotBlank() && urlOk && chosen.isNotEmpty()
            ) { Text(stringResource(S.string.int_save)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.int_cancel)) } }
    )
}

@Composable
private fun DeliveriesDialog(repo: LeadRepository, hook: Webhook, time: (String?) -> String, onDismiss: () -> Unit) {
    var rows by remember { mutableStateOf<List<WebhookDelivery>?>(null) }
    var tick by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    LaunchedEffect(tick) { repo.webhookDeliveries(hook.id).onSuccess { rows = it }.onFailure { error = it.message } }
    val c = At.colors
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(S.string.int_log_title, hook.name)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
                if (rows?.isEmpty() == true) Text(stringResource(S.string.int_log_empty), color = c.textMuted)
                rows?.forEach { r ->
                    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text(r.event, style = At.type.label, color = c.text, modifier = Modifier.weight(1f))
                            Pill(
                                r.status + (r.responseCode?.let { " $it" } ?: ""),
                                when (r.status) {
                                    "ok" -> c.ok
                                    "dead" -> c.danger
                                    "failed" -> c.warn
                                    else -> c.neutral
                                }
                            )
                        }
                        Text(
                            stringResource(S.string.int_log_line, time(r.createdAt), r.attempts) +
                                (r.nextAt?.let { " · " + time(it) } ?: ""),
                            style = At.type.bodySmall,
                            color = c.textMuted
                        )
                        r.responseText?.takeIf {
                            r.status != "ok"
                        }?.let { Text(it.take(160), style = At.type.bodySmall, color = c.danger.fg) }
                        if (r.status == "dead" || r.status == "ok") {
                            TextButton(enabled = !busy, onClick = {
                                busy = true
                                error = null
                                scope.launch {
                                    repo.webhookRedeliver(r.id).onSuccess { tick++ }.onFailure { error = it.message }
                                    busy = false
                                }
                            }) {
                                Text(stringResource(S.string.int_redeliver))
                            }
                        }
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.int_done)) } }
    )
}
