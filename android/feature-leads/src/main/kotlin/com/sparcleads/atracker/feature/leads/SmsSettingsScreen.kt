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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.MessagingInbound
import com.sparcleads.atracker.core.model.RoleChoice
import com.sparcleads.atracker.core.model.SmsAdmin
import com.sparcleads.atracker.core.model.SmsBalance
import com.sparcleads.atracker.core.model.SmsLength
import com.sparcleads.atracker.core.model.SmsProvider
import com.sparcleads.atracker.core.model.SmsSender
import com.sparcleads.atracker.core.model.latinDigits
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
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Segmented
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** Settings → SMS (§5.2 8.2): on/off, speed, who may send, SMS companies and sender IDs, a test SMS and the balance. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SmsSettingsScreen(repo: LeadRepository, onHistory: () -> Unit, onBack: () -> Unit) {
    var data by remember { mutableStateOf<SmsAdmin?>(null) }
    var cfg by remember { mutableStateOf<JsonObject?>(null) }
    var version by remember { mutableIntStateOf(0) }
    var roles by remember { mutableStateOf<List<RoleChoice>>(emptyList()) }
    var error by remember { mutableStateOf<String?>(null) }
    var note by remember { mutableStateOf<String?>(null) }
    var dirty by remember { mutableStateOf(false) }
    var reload by remember { mutableIntStateOf(0) }
    var editProvider by remember { mutableStateOf<SmsProvider?>(null) }
    var newProvider by remember { mutableStateOf(false) }
    var editSender by remember { mutableStateOf<Pair<SmsProvider, SmsSender?>?>(null) }
    var confirm by remember { mutableStateOf<Pair<String, suspend () -> Result<Unit>>?>(null) }
    var balance by remember { mutableStateOf<SmsBalance?>(null) }
    var link by remember { mutableStateOf<MessagingInbound?>(null) }
    val context = LocalContext.current
    val copied = stringResource(S.string.mr_copied)
    val scope = rememberCoroutineScope()
    BackHandler(onBack = onBack)
    LaunchedEffect(reload) {
        repo.smsAdmin().onSuccess { data = it }.onFailure { error = it.message }
        if (cfg == null || !dirty) {
            repo.settings().onSuccess { all ->
                val (v, ver) = all["sms"] ?: (JsonObject(emptyMap()) to 0)
                cfg = v
                version = ver
                dirty = false
            }
        }
        if (roles.isEmpty()) repo.roleChoices().onSuccess { roles = it }
        // only for people who manage messaging rules; without it the card stays away
        if (link == null) repo.inboundLink().onSuccess { link = it }
    }
    fun ask(q: String, run: suspend () -> Result<Unit>) {
        confirm = q to run
    }
    fun act(block: suspend () -> Result<*>) {
        error = null
        note = null
        scope.launch { block().onSuccess { reload++ }.onFailure { error = it.message } }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.sms_set_title), onBack = onBack)
        val d = data
        val a = cfg
        if (d == null || a == null) {
            error?.let { Banner(it, c.danger, Modifier.padding(16.dp), icon = AtIcons.TriangleAlert) }
                ?: Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Column
        }
        fun bool(o: JsonObject, k: String, def: Boolean) = (o[k] as? JsonPrimitive)?.content?.toBooleanStrictOrNull() ?: def
        fun int(k: String, def: Int) = (a[k] as? JsonPrimitive)?.content?.toIntOrNull() ?: def
        fun edit(k: String, v: JsonElement) {
            cfg = JsonObject(a + (k to v))
            dirty = true
        }
        val send = a["send"] as? JsonObject ?: JsonObject(emptyMap())
        val sendRoles = (send["roles"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.content } ?: listOf("admin")
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            if (!d.moduleOn) Banner(stringResource(S.string.sms_module_off), c.warn, icon = AtIcons.Info)
            if (!d.pgNet) Banner(stringResource(S.string.sms_no_pgnet), c.danger, icon = AtIcons.TriangleAlert)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            note?.let { Banner(it, c.ok, icon = AtIcons.Check) }
            val on = bool(a, "enabled", false)
            RowGroup(
                rows = listOf(
                    {
                        ListLine(
                            title = stringResource(S.string.sms_on),
                            sub = stringResource(if (on) S.string.sms_on_d else S.string.sms_off_d)
                        ) { Switch(checked = on, onCheckedChange = { edit("enabled", JsonPrimitive(it)) }) }
                    }
                )
            )
            CapText(stringResource(S.string.sms_speed))
            NumberRow(stringResource(S.string.sms_per_minute), int("per_minute", 60), 1..500) { edit("per_minute", JsonPrimitive(it)) }
            NumberRow(stringResource(S.string.sms_max_per_send), int("max_per_send", 5000), 1..20000) {
                edit("max_per_send", JsonPrimitive(it))
            }
            NumberRow(stringResource(S.string.sms_low_balance), int("low_balance", 500), 0..1000000) {
                edit("low_balance", JsonPrimitive(it))
            }
            CapText(stringResource(S.string.sms_who))
            RowGroup(
                rows = listOf(
                    {
                        ListLine(title = stringResource(S.string.sms_who_all), sub = stringResource(S.string.sms_who_hint)) {
                            Switch(checked = bool(send, "all", false), onCheckedChange = {
                                edit("send", JsonObject(send + ("all" to JsonPrimitive(it))))
                            })
                        }
                    }
                )
            )
            if (!bool(send, "all", false)) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    roles.forEach { r ->
                        val picked = r.key in sendRoles
                        FilterPill(localName(r.name, r.nameBn), selected = picked, onClick = {
                            val next = if (picked) sendRoles - r.key else sendRoles + r.key
                            edit("send", JsonObject(send + ("roles" to JsonArray(next.map { JsonPrimitive(it) }))))
                        })
                    }
                }
            }
            if (dirty) {
                Button(onClick = {
                    act {
                        repo.setSetting("sms", JsonObject(a), version).onSuccess {
                            version += 1
                            dirty = false
                        }
                    }
                }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.common_save)) }
            }

            PlatformServiceCard(sms = true, p = d.platform, on = d.platform.on) { use -> act { repo.smsPlatformUse(use) } }
            CapText(stringResource(S.string.sms_companies))
            d.providers.forEach { p ->
                AtCard(Modifier.fillMaxWidth()) {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(p.name, style = At.type.name, color = c.text, modifier = Modifier.weight(1f))
                            if (p.isActive) Pill(stringResource(S.string.sms_in_use), c.ok)
                        }
                        Text(p.sendUrl, style = At.type.bodySmall, color = c.textMuted, maxLines = 2)
                        Text(
                            if (p.keySet) stringResource(S.string.sms_key_x, p.keyHint ?: "…") else stringResource(S.string.sms_no_key),
                            style = At.type.bodySmall,
                            color = if (p.keySet) c.textMuted else c.warn.fg
                        )
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            FilterPill(stringResource(S.string.sms_edit), selected = false, icon = AtIcons.Pencil, onClick = {
                                editProvider =
                                    p
                            })
                            FilterPill(
                                stringResource(if (p.isActive) S.string.sms_stop_using else S.string.sms_use_this),
                                selected = false,
                                onClick = { act { repo.smsProviderSave(p.id, providerJson(p, active = !p.isActive)) } }
                            )
                            val removeKeyQ = stringResource(S.string.sms_remove_key_q, p.name)
                            if (p.keySet) {
                                FilterPill(stringResource(S.string.sms_remove_key), selected = false, onClick = {
                                    ask(removeKeyQ) { repo.smsProviderRemoveKey(p.id) }
                                })
                            }
                            val deleteQ = stringResource(S.string.sms_delete_q, p.name)
                            FilterPill(stringResource(S.string.sms_delete), selected = false, icon = AtIcons.Trash2, onClick = {
                                ask(deleteQ) { repo.smsProviderDelete(p.id) }
                            })
                        }
                        p.senders.forEach { s ->
                            ListLine(
                                s.senderId + (if (s.isDefault) " ★" else ""),
                                senderKind(s.kind) + (s.label?.let { " · $it" } ?: "") +
                                    (if (!s.isActive) " · " + stringResource(S.string.sms_off_short) else ""),
                                onClick = { editSender = p to s }
                            )
                        }
                        FilterPill(stringResource(S.string.sms_add_sender), selected = false, icon = AtIcons.Plus, onClick = {
                            editSender =
                                p to null
                        })
                    }
                }
            }
            Button(onClick = { newProvider = true }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.sms_add_company)) }
            link?.takeIf { it.token.isNotEmpty() && d.providers.isNotEmpty() }?.let { l ->
                SmsReportLink(repo.smsReportBase(), l) {
                    copyText(context, it)
                    android.widget.Toast.makeText(context, copied, android.widget.Toast.LENGTH_SHORT).show()
                }
            }
            TextButton(onClick = onHistory) { Text(stringResource(S.string.sms_sent_so_far)) }

            val active = d.providers.firstOrNull { it.isActive }
            if (active != null || d.platform.on) {
                var senders by remember(d) { mutableStateOf(active?.senders.orEmpty().filter { it.isActive }) }
                LaunchedEffect(d) { if (active == null) repo.smsSenders().onSuccess { senders = it } }
                TestSms(repo, senders)
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Button(onClick = {
                        scope.launch {
                            var b = repo.smsBalanceAsk(true).getOrElse {
                                error = it.message
                                return@launch
                            }
                            var tries = 0
                            while (b.waiting && tries < 8) {
                                delay(if (tries == 0) 700 else 1200)
                                b = repo.smsBalance().getOrElse { break }
                                tries++
                            }
                            balance = b
                        }
                    }) { Text(stringResource(S.string.sms_check_balance)) }
                    balance?.let { b ->
                        Text(
                            when {
                                !b.available -> stringResource(S.string.sms_balance_na, b.provider ?: "")
                                b.balance != null -> stringResource(S.string.sms_balance_x, Math.round(b.balance!!).toString())
                                else -> b.raw ?: "…"
                            },
                            style = At.type.body,
                            color = if (b.isLow) c.warn.fg else c.text
                        )
                    }
                }
            }
        }
    }

    if (newProvider || editProvider != null) {
        ProviderDialog(editProvider, onDismiss = {
            newProvider = false
            editProvider = null
        }) { json ->
            val id = editProvider?.id
            newProvider = false
            editProvider = null
            act { repo.smsProviderSave(id, json) }
        }
    }
    editSender?.let { (p, s) ->
        SenderDialog(
            s,
            onDismiss = { editSender = null },
            onDelete = s?.let {
                {
                    act { repo.smsSenderDelete(it.id) }
                    editSender = null
                }
            }
        ) { json ->
            editSender = null
            act { repo.smsSenderSave(s?.id, JsonObject(json + ("provider_id" to JsonPrimitive(p.id)))) }
        }
    }
    confirm?.let { (q, run) ->
        AlertDialog(
            onDismissRequest = { confirm = null },
            text = { Text(q) },
            confirmButton = {
                TextButton(onClick = {
                    confirm = null
                    act { run() }
                }) { Text(stringResource(S.string.sms_yes)) }
            },
            dismissButton = { TextButton(onClick = { confirm = null }) { Text(stringResource(S.string.common_close)) } }
        )
    }
}

/** The address an SMS company calls to say what was delivered (D312), and when it last did. */
@Composable
internal fun SmsReportLink(base: String, link: MessagingInbound, onCopy: (String) -> Unit) {
    val c = At.colors
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(stringResource(S.string.sms_report_t), style = At.type.name, color = c.text)
            Text(stringResource(S.string.sms_report_d), style = At.type.bodySmall, color = c.textMuted)
            Text(
                base.substringAfter("//").substringBefore("/") + "/…/report/" + link.token.take(6) + "…",
                style = At.type.bodySmall,
                color = c.textMuted
            )
            val last = LeadTime.dayTime(link.lastReportAt, ZoneId.systemDefault())
            Text(
                if (last == null) stringResource(S.string.sms_report_none) else stringResource(S.string.sms_report_last, last),
                style = At.type.bodySmall,
                color = if (last == null) c.textMuted else c.ok.fg
            )
            FilterPill(stringResource(S.string.mr_copy), selected = false, icon = AtIcons.Copy, onClick = { onCopy(base + link.token) })
        }
    }
}

private fun providerJson(p: SmsProvider, active: Boolean): JsonObject = buildJsonObject {
    put("name", p.name)
    put("send_url", p.sendUrl)
    put("method", p.method)
    put("balance_url", p.balanceUrl)
    put("number_format", p.numberFormat)
    put("success_match", p.successMatch)
    put("is_active", active)
}

@Composable
private fun senderKind(kind: String) = stringResource(if (kind == "masking") S.string.sms_masking else S.string.sms_non_masking)

@Composable
private fun NumberRow(label: String, value: Int, range: IntRange, onChange: (Int) -> Unit) {
    var text by remember(value) { mutableStateOf(value.toString()) }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label, style = At.type.body, modifier = Modifier.weight(1f))
        OutlinedTextField(
            text,
            { v ->
                text = v.latinDigits().filter { it.isDigit() }.take(7)
                text.toIntOrNull()?.takeIf { it in range }?.let(onChange)
            },
            Modifier.width(110.dp),
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number)
        )
    }
}

@Composable
private fun ProviderDialog(p: SmsProvider?, onDismiss: () -> Unit, onSave: (JsonObject) -> Unit) {
    var name by remember { mutableStateOf(p?.name ?: "") }
    var url by remember { mutableStateOf(p?.sendUrl ?: "") }
    var method by remember { mutableStateOf(p?.method ?: "GET") }
    var format by remember { mutableStateOf(p?.numberFormat ?: "880") }
    var key by remember { mutableStateOf("") }
    var balanceUrl by remember { mutableStateOf(p?.balanceUrl ?: "") }
    var match by remember { mutableStateOf(p?.successMatch ?: "") }
    var active by remember { mutableStateOf(p?.isActive ?: true) }
    val c = At.colors
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(if (p == null) S.string.sms_add_company else S.string.sms_edit)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(name, { name = it.take(60) }, label = { Text(stringResource(S.string.sms_p_name)) }, singleLine = true)
                OutlinedTextField(
                    url,
                    { url = it.take(1000) },
                    label = { Text(stringResource(S.string.sms_p_url)) },
                    placeholder = { Text("https://…?api_key={api_key}&senderid={sender_id}&number={number}&message={message}") }
                )
                Text(stringResource(S.string.sms_p_url_hint), style = At.type.bodySmall, color = c.textMuted)
                Segmented(listOf("GET" to "GET", "POST" to "POST"), selected = method, onSelect = { method = it })
                CapText(stringResource(S.string.sms_p_format))
                Segmented(listOf("0" to "01…", "880" to "8801…", "+880" to "+8801…"), selected = format, onSelect = { format = it })
                OutlinedTextField(
                    key,
                    { key = it.take(500) },
                    label = { Text(stringResource(S.string.sms_p_key)) },
                    placeholder = { Text(if (p?.keySet == true) stringResource(S.string.sms_p_key_saved, p.keyHint ?: "") else "") },
                    visualTransformation = PasswordVisualTransformation(),
                    singleLine = true
                )
                Text(stringResource(S.string.sms_p_key_hint), style = At.type.bodySmall, color = c.textMuted)
                OutlinedTextField(balanceUrl, { balanceUrl = it.take(1000) }, label = { Text(stringResource(S.string.sms_p_balance)) })
                OutlinedTextField(match, {
                    match = it.take(200)
                }, label = { Text(stringResource(S.string.sms_p_match)) }, singleLine = true)
                Text(stringResource(S.string.sms_p_match_hint), style = At.type.bodySmall, color = c.textMuted)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(S.string.sms_in_use), style = At.type.body, modifier = Modifier.weight(1f))
                    Switch(checked = active, onCheckedChange = { active = it })
                }
            }
        },
        confirmButton = {
            TextButton(enabled = name.isNotBlank() && url.isNotBlank(), onClick = {
                onSave(
                    buildJsonObject {
                        put("name", name)
                        put("send_url", url.trim())
                        put("method", method)
                        put("number_format", format)
                        put("api_key", key.trim())
                        put("balance_url", balanceUrl.trim())
                        put("success_match", match.trim())
                        put("is_active", active)
                    }
                )
            }) { Text(stringResource(S.string.common_save)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_close)) } }
    )
}

@Composable
private fun SenderDialog(s: SmsSender?, onDismiss: () -> Unit, onDelete: (() -> Unit)?, onSave: (JsonObject) -> Unit) {
    var kind by remember { mutableStateOf(s?.kind ?: "masking") }
    var id by remember { mutableStateOf(s?.senderId ?: "") }
    var label by remember { mutableStateOf(s?.label ?: "") }
    var active by remember { mutableStateOf(s?.isActive ?: true) }
    var isDefault by remember { mutableStateOf(s?.isDefault ?: false) }
    val c = At.colors
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(S.string.sms_add_sender)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Segmented(
                    listOf("masking" to stringResource(S.string.sms_masking), "non_masking" to stringResource(S.string.sms_non_masking)),
                    selected = kind,
                    onSelect = { kind = it }
                )
                Text(
                    stringResource(if (kind == "masking") S.string.sms_masking_d else S.string.sms_non_masking_d),
                    style = At.type.bodySmall,
                    color = c.textMuted
                )
                OutlinedTextField(id, { id = it.take(20) }, label = { Text(stringResource(S.string.sms_sender_id)) }, singleLine = true)
                OutlinedTextField(label, {
                    label = it.take(60)
                }, label = { Text(stringResource(S.string.sms_sender_note)) }, singleLine = true)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(S.string.sms_sender_active), style = At.type.body, modifier = Modifier.weight(1f))
                    Switch(checked = active, onCheckedChange = { active = it })
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(S.string.sms_sender_default), style = At.type.body, modifier = Modifier.weight(1f))
                    Switch(checked = isDefault, onCheckedChange = { isDefault = it })
                }
                onDelete?.let { del -> TextButton(onClick = del) { Text(stringResource(S.string.sms_delete), color = c.danger.fg) } }
            }
        },
        confirmButton = {
            TextButton(enabled = id.isNotBlank(), onClick = {
                onSave(
                    buildJsonObject {
                        put("sender_id", id.trim())
                        put("kind", kind)
                        put("label", label.trim())
                        put("is_active", active)
                        put("is_default", isDefault)
                    }
                )
            }) { Text(stringResource(S.string.common_save)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_close)) } }
    )
}

/** Test SMS (§5.2 8.2 item 8): waits up to about 15 seconds for the SMS company's answer. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun TestSms(repo: LeadRepository, senders: List<SmsSender>) {
    var phone by remember { mutableStateOf("") }
    var message by remember { mutableStateOf("") }
    var sender by remember(senders) { mutableStateOf(senders.firstOrNull { it.isDefault }?.id ?: senders.firstOrNull()?.id) }
    var result by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val c = At.colors
    val sentText = stringResource(S.string.sms_test_sent)
    val waitText = stringResource(S.string.sms_test_waiting)
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            CapText(stringResource(S.string.sms_test))
            OutlinedTextField(
                phone,
                { phone = it.take(20) },
                label = { Text(stringResource(S.string.sms_test_phone)) },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone),
                modifier = Modifier.fillMaxWidth()
            )
            OutlinedTextField(message, {
                message = it.take(1000)
            }, label = { Text(stringResource(S.string.sms_test_message)) }, modifier = Modifier.fillMaxWidth())
            Text(
                stringResource(S.string.sms_counter, message.length, SmsLength.parts(message)) +
                    if (SmsLength.unicode(message)) " · " + stringResource(S.string.sms_unicode) else "",
                style = At.type.bodySmall,
                color = c.textMuted
            )
            if (senders.isEmpty()) {
                Text(stringResource(S.string.sms_no_sender), style = At.type.bodySmall, color = c.warn.fg)
            } else {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    senders.forEach { s -> FilterPill(s.senderId, selected = sender == s.id, onClick = { sender = s.id }) }
                }
            }
            Button(enabled = !busy && phone.isNotBlank() && message.isNotBlank() && sender != null, onClick = {
                busy = true
                result = waitText
                scope.launch {
                    val sent = repo.smsSendTest(phone, message, sender!!).getOrElse {
                        result = it.message
                        busy = false
                        return@launch
                    }
                    var r = repo.smsTestResult(sent.messageId).getOrNull()
                    var tries = 0
                    while (r != null && r.status in setOf("queued", "sending") && tries < 10) {
                        delay(1500)
                        r = repo.smsTestResult(sent.messageId).getOrNull()
                        tries++
                    }
                    result = when {
                        r == null -> null
                        r.status == "sent" -> sentText + (r.response?.let { "\n$it" } ?: "")
                        r.status == "failed" -> r.error ?: r.response
                        else -> waitText
                    }
                    busy = false
                }
            }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.sms_test_send)) }
            result?.let { Text(it, style = At.type.body, color = c.textBody) }
        }
    }
}
