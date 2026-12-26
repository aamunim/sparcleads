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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.EmailAdmin
import com.sparcleads.atracker.core.model.EmailDomain
import com.sparcleads.atracker.core.model.EmailDomainCheck
import com.sparcleads.atracker.core.model.EmailFile
import com.sparcleads.atracker.core.model.EmailProvider
import com.sparcleads.atracker.core.model.Lead
import com.sparcleads.atracker.core.model.LeadEmails
import com.sparcleads.atracker.core.model.MessageTemplate
import com.sparcleads.atracker.core.model.TemplateContext
import com.sparcleads.atracker.core.model.TemplateFill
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
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** Settings → Email (§5.6.2–5.6.3): on/off, the email account, the sender, the signature, a test email and stopped addresses. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun EmailSettingsScreen(repo: LeadRepository, onBack: () -> Unit) {
    var data by remember { mutableStateOf<EmailAdmin?>(null) }
    var cfg by remember { mutableStateOf<JsonObject?>(null) }
    var version by remember { mutableIntStateOf(0) }
    var error by remember { mutableStateOf<String?>(null) }
    var note by remember { mutableStateOf<String?>(null) }
    var dirty by remember { mutableStateOf(false) }
    var reload by remember { mutableIntStateOf(0) }
    var editing by remember { mutableStateOf<EmailProvider?>(null) }
    var adding by remember { mutableStateOf(false) }
    var confirm by remember { mutableStateOf<Pair<String, suspend () -> Result<Unit>>?>(null) }
    var testing by remember { mutableStateOf(false) }
    var keyFor by remember { mutableStateOf<EmailProvider?>(null) }
    // the answer for one account at a time; null while it is asked
    var domainOf by remember { mutableStateOf<String?>(null) }
    var domain by remember { mutableStateOf<EmailDomain?>(null) }
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    BackHandler(onBack = onBack)
    LaunchedEffect(reload) {
        repo.emailAdmin().onSuccess { data = it }.onFailure { error = it.message }
        if (cfg == null || !dirty) {
            repo.settings().onSuccess { all ->
                val (v, ver) = all["email"] ?: (JsonObject(emptyMap()) to 0)
                cfg = v
                version = ver
                dirty = false
            }
        }
    }
    fun ask(q: String, run: suspend () -> Result<Unit>) {
        confirm = q to run
    }
    fun act(block: suspend () -> Result<*>) {
        error = null
        note = null
        scope.launch { block().onSuccess { reload++ }.onFailure { error = it.message } }
    }
    val sentText = stringResource(S.string.em_test_sent)
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.em_set_title), onBack = onBack)
        val d = data
        val a = cfg
        if (d == null || a == null) {
            error?.let { Banner(it, c.danger, Modifier.padding(16.dp), icon = AtIcons.TriangleAlert) }
                ?: Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Column
        }
        fun bool(k: String, def: Boolean) = (a[k] as? JsonPrimitive)?.content?.toBooleanStrictOrNull() ?: def
        fun int(k: String, def: Int) = (a[k] as? JsonPrimitive)?.content?.toIntOrNull() ?: def
        fun edit(k: String, v: JsonElement) {
            cfg = JsonObject(a + (k to v))
            dirty = true
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            if (!d.moduleOn) Banner(stringResource(S.string.em_module_off), c.warn, icon = AtIcons.Info)
            if (!d.pgNet) Banner(stringResource(S.string.sms_no_pgnet), c.danger, icon = AtIcons.TriangleAlert)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            note?.let { Banner(it, c.ok, icon = AtIcons.Check) }
            val on = bool("enabled", false)
            RowGroup(
                rows = listOf(
                    {
                        ListLine(
                            title = stringResource(S.string.em_on),
                            sub = stringResource(if (on) S.string.em_on_d else S.string.em_off_d)
                        ) { Switch(checked = on, onCheckedChange = { edit("enabled", JsonPrimitive(it)) }) }
                    },
                    {
                        ListLine(title = stringResource(S.string.em_free_text), sub = stringResource(S.string.em_free_text_d)) {
                            Switch(checked = bool("free_text", true), onCheckedChange = { edit("free_text", JsonPrimitive(it)) })
                        }
                    },
                    { EmailTrackingLine(bool("open_tracking", false)) { edit("open_tracking", JsonPrimitive(it)) } }
                )
            )
            if (bool("open_tracking", false)) {
                Text(stringResource(S.string.em_track_note), style = At.type.bodySmall, color = c.textMuted)
            }
            EmailNumberRow(stringResource(S.string.sms_per_minute), int("per_minute", 60), 1..300) { edit("per_minute", JsonPrimitive(it)) }
            EmailNumberRow(stringResource(S.string.em_daily_cap), int("daily_cap", 500), 1..50000) { edit("daily_cap", JsonPrimitive(it)) }
            Text(stringResource(S.string.em_sent_today, d.sentToday), style = At.type.bodySmall, color = c.textMuted)
            var sig by remember(a) { mutableStateOf((a["signature"] as? JsonPrimitive)?.content.orEmpty()) }
            OutlinedTextField(
                sig,
                {
                    sig = it.take(1000)
                    edit("signature", JsonPrimitive(sig))
                },
                label = { Text(stringResource(S.string.em_signature)) },
                modifier = Modifier.fillMaxWidth().heightIn(min = 90.dp)
            )
            if (dirty) {
                Button(onClick = {
                    act {
                        repo.setSetting("email", JsonObject(a), version).onSuccess {
                            version += 1
                            dirty = false
                        }
                    }
                }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.common_save)) }
            }

            CapText(stringResource(S.string.em_accounts))
            if (!d.unsubscribeLink) Text(stringResource(S.string.em_no_unsub), style = At.type.bodySmall, color = c.warn.fg)
            d.providers.forEach { p ->
                AtCard(Modifier.fillMaxWidth()) {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text("${p.fromName} <${p.fromAddress}>", style = At.type.name, color = c.text, modifier = Modifier.weight(1f))
                            if (p.isActive) Pill(stringResource(S.string.sms_in_use), c.ok)
                        }
                        Text(
                            emailKindName(p.kind) + (p.smtpHost?.let { " · $it" } ?: "") +
                                (p.replyTo?.let { " · " + stringResource(S.string.em_reply_to_x, it) } ?: ""),
                            style = At.type.bodySmall,
                            color = c.textMuted
                        )
                        Text(
                            if (p.keySet) stringResource(S.string.sms_key_x, p.keyHint ?: "…") else stringResource(S.string.sms_no_key),
                            style = At.type.bodySmall,
                            color = if (p.keySet) c.textMuted else c.warn.fg
                        )
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            FilterPill(stringResource(S.string.sms_edit), selected = false, icon = AtIcons.Pencil, onClick = {
                                editing = p
                            })
                            FilterPill(
                                stringResource(if (p.isActive) S.string.sms_stop_using else S.string.sms_use_this),
                                selected = false,
                                onClick = { act { repo.emailProviderSave(p.id, emailProviderJson(p, active = !p.isActive)) } }
                            )
                            val deleteQ = stringResource(S.string.em_delete_q, p.fromAddress)
                            FilterPill(stringResource(S.string.sms_delete), selected = false, icon = AtIcons.Trash2, onClick = {
                                ask(deleteQ) { repo.emailProviderDelete(p.id) }
                            })
                            FilterPill(stringResource(S.string.emd_check), selected = domainOf == p.id, icon = AtIcons.Search, onClick = {
                                domainOf = p.id
                                domain = null
                                scope.launch {
                                    val r = repo.emailDomain(p.id).getOrElse { EmailDomain(error = it.message ?: "server") }
                                    if (domainOf == p.id) domain = r
                                }
                            })
                        }
                        if (domainOf == p.id) EmailDomainBlock(p.kind, domain) else EmailDomainWarning(p)
                    }
                }
            }
            d.providers.filter { it.isActive && it.kind != "smtp" && it.hookToken != null }.forEach { p ->
                EmailHookCard(p, onCopy = { copyText(context, repo.emailHookBase() + p.hookToken) }, onKey = { keyFor = p })
            }
            Button(onClick = { adding = true }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.em_add_account)) }
            if (d.providers.any { it.isActive && it.keySet }) {
                Button(enabled = !testing, onClick = {
                    testing = true
                    error = null
                    note = null
                    scope.launch {
                        val id = repo.emailSendTest().getOrElse {
                            error = it.message
                            testing = false
                            return@launch
                        }
                        var s = repo.emailStatus(id).getOrNull()
                        var tries = 0
                        while (s != null && !s.done && tries < 10) {
                            delay(1500)
                            s = repo.emailStatus(id).getOrNull()
                            tries++
                        }
                        when (s?.status) {
                            "sent" -> note = sentText
                            null -> {}
                            else -> error = s?.error ?: s?.status
                        }
                        testing = false
                        reload++
                    }
                }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.em_test)) }
            }

            CapText(stringResource(S.string.em_stopped))
            if (d.suppressed.isEmpty()) Text(stringResource(S.string.em_stopped_none), style = At.type.bodySmall, color = c.textMuted)
            d.suppressed.forEach { s ->
                ListLine(s.email, emailReason(s.reason)) {
                    val q = stringResource(S.string.em_unstop_q, s.email)
                    TextButton(onClick = { ask(q) { repo.emailUnsuppress(s.email) } }) {
                        Text(stringResource(S.string.em_unstop))
                    }
                }
            }
        }
    }

    if (adding || editing != null) {
        EmailProviderDialog(editing, onDismiss = {
            adding = false
            editing = null
        }) { json ->
            val id = editing?.id
            adding = false
            editing = null
            act { repo.emailProviderSave(id, json) }
        }
    }
    keyFor?.let { p ->
        var key by remember(p.id) { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { keyFor = null },
            title = { Text(stringResource(S.string.emh_key)) },
            text = {
                OutlinedTextField(
                    key,
                    { key = it.take(500) },
                    Modifier.fillMaxWidth(),
                    visualTransformation = PasswordVisualTransformation(),
                    singleLine = true
                )
            },
            confirmButton = {
                TextButton(enabled = key.isNotBlank(), onClick = {
                    keyFor = null
                    act { repo.emailHookKeySave(p.id, key.trim()) }
                }) { Text(stringResource(S.string.common_save)) }
            },
            dismissButton = { TextButton(onClick = { keyFor = null }) { Text(stringResource(S.string.common_close)) } }
        )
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

private fun emailProviderJson(p: EmailProvider, active: Boolean): JsonObject = EmailAccountForm.of(p).copy(active = active).toJson()

private fun emailKindName(kind: String) = when (kind) {
    "sendgrid" -> "SendGrid"
    "postmark" -> "Postmark"
    "smtp" -> "SMTP"
    else -> "Resend"
}

/** Where the email service tells what became of each email: the address to paste there, and its signing key (D315). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun EmailHookCard(p: EmailProvider, onCopy: () -> Unit, onKey: () -> Unit) {
    val c = At.colors
    // Postmark does not sign what it sends
    val signs = p.kind != "postmark"
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(stringResource(S.string.emh_title, emailKindName(p.kind)), style = At.type.name, color = c.text)
            Text(stringResource(if (signs) S.string.emh_hint_key else S.string.emh_hint), style = At.type.bodySmall, color = c.textMuted)
            val last = LeadTime.dayTime(p.lastEventAt, ZoneId.systemDefault())
            Text(
                when {
                    signs && !p.hookSigned -> stringResource(S.string.emh_no_key)
                    last == null -> stringResource(S.string.emh_none)
                    else -> stringResource(S.string.emh_last, last)
                },
                style = At.type.bodySmall,
                color = if (signs && !p.hookSigned) {
                    c.warn.fg
                } else if (last == null) {
                    c.textMuted
                } else {
                    c.ok.fg
                }
            )
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                FilterPill(stringResource(S.string.mr_copy), selected = false, icon = AtIcons.Copy, onClick = onCopy)
                if (signs) FilterPill(stringResource(S.string.emh_key), selected = p.hookSigned, icon = AtIcons.Pencil, onClick = onKey)
            }
        }
    }
}

/** The daily look found SPF or DKIM missing (D380). Nothing is said while all is well. */
@Composable
internal fun EmailDomainWarning(p: EmailProvider) {
    val gone = p.domainMissing
    if (!p.isActive || gone.isEmpty()) return
    Banner(
        stringResource(S.string.emd_daily, p.fromAddress.substringAfter('@'), gone.joinToString(", ")),
        At.colors.warn,
        icon = AtIcons.TriangleAlert
    )
}

/** What the sender's domain says to the world (D367): SPF, DKIM and DMARC, each with the name to look at. */
@Composable
internal fun EmailDomainBlock(kind: String, d: EmailDomain?) {
    val c = At.colors
    HorizontalDivider(color = c.divider)
    when {
        d == null -> Text(stringResource(S.string.emd_reading), style = At.type.bodySmall, color = c.textMuted)
        d.error == "dns" || d.error == "server" -> Banner(stringResource(S.string.emd_failed), c.warn, icon = AtIcons.TriangleAlert)
        d.error != null -> Banner(d.error.orEmpty(), c.danger, icon = AtIcons.TriangleAlert)
        d.mailbox && kind == "smtp" -> Text(stringResource(S.string.emd_mailbox, d.domain), style = At.type.bodySmall, color = c.textMuted)
        d.mailbox -> Banner(stringResource(S.string.emd_mailbox_bad, d.domain, emailKindName(kind)), c.danger, icon = AtIcons.TriangleAlert)
        else -> {
            if (d.ready) {
                Banner(stringResource(S.string.emd_ready, d.domain), c.ok, icon = AtIcons.Check)
            } else {
                Text(stringResource(S.string.emd_why, d.domain), style = At.type.bodySmall, color = c.textMuted)
            }
            d.checks.forEach { EmailDomainLine(kind, it) }
        }
    }
}

@Composable
private fun EmailDomainLine(kind: String, k: EmailDomainCheck) {
    val c = At.colors
    val (word, tone) = when (k.state) {
        "ok" -> S.string.emd_ok to c.ok
        "missing" -> S.string.emd_missing to if (k.key == "dmarc") c.warn else c.danger
        "double" -> S.string.emd_double to c.danger
        else -> S.string.emd_unknown to c.warn
    }
    val hint = when {
        k.state == "ok" -> null
        k.state == "double" -> stringResource(S.string.emd_double_d)
        k.key == "dmarc" -> stringResource(S.string.emd_dmarc_d)
        k.state == "missing" && kind == "smtp" -> stringResource(S.string.emd_missing_smtp)
        k.state == "missing" -> stringResource(S.string.emd_missing_d, emailKindName(kind))
        kind == "smtp" -> stringResource(S.string.emd_unknown_smtp)
        k.key == "spf" -> stringResource(S.string.emd_unknown_spf, emailKindName(kind))
        else -> stringResource(S.string.emd_unknown_d, emailKindName(kind))
    }
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(k.key.uppercase(), style = At.type.label, color = c.text)
            Pill(stringResource(word), tone)
        }
        Text(k.host, style = At.type.caption, color = c.textMuted)
        if (hint != null) Text(hint, style = At.type.bodySmall, color = c.text)
    }
}

/** Counting who opened an email to many leads; off until the institution wants it (§5.6, D331). */
@Composable
internal fun EmailTrackingLine(on: Boolean, onChange: (Boolean) -> Unit) {
    ListLine(title = stringResource(S.string.em_track), sub = stringResource(S.string.em_track_d)) {
        Switch(checked = on, onCheckedChange = onChange)
    }
}

/** ✓ Sent, ✓✓ Delivered, ⚠ Bounced: the state of one email in words (§5.6.8). */
@Composable
internal fun emailStateText(status: String, delivery: String?, opened: Boolean = false, clicked: Boolean = false): String = when {
    clicked && delivery == "delivered" -> "🔗 " + stringResource(S.string.emh_st_clicked)
    opened && delivery == "delivered" -> "👁 " + stringResource(S.string.emh_st_opened)
    delivery == "delivered" -> "✓✓ " + stringResource(S.string.smsc_st_delivered)
    delivery == "bounced" -> "⚠ " + stringResource(S.string.emh_st_bounced)
    delivery == "complained" -> "⚠ " + stringResource(S.string.emh_st_spam)
    status == "sent" -> "✓ " + stringResource(S.string.smsc_st_sent)
    status == "failed" -> "✕ " + stringResource(S.string.smsc_st_failed)
    status == "cancelled" -> "⏹ " + stringResource(S.string.smsc_st_stopped)
    else -> "⏳ " + stringResource(S.string.smsc_st_waiting)
}

/** The emails this lead got before, newest first, and a warning when the address stopped working. */
@Composable
internal fun LeadEmailsBlock(e: LeadEmails, zone: ZoneId) {
    val c = At.colors
    if (e.suppressed) Banner(stringResource(S.string.emh_suppressed), c.warn, icon = AtIcons.TriangleAlert)
    if (e.items.isEmpty()) return
    CapText(stringResource(S.string.emc_history))
    e.items.take(5).forEach { m ->
        val state = emailStateText(m.status, m.delivery, m.openedAt != null, m.clickedAt != null)
        ListLine(m.subject, listOfNotNull(state, LeadTime.dayTime(m.at, zone), m.by).joinToString(" · "))
    }
}

@Composable
private fun emailReason(reason: String) = stringResource(
    when (reason) {
        "hard_bounce" -> S.string.em_r_bounce
        "soft_bounce" -> S.string.em_r_soft
        "complaint" -> S.string.em_r_spam
        else -> S.string.em_r_manual
    }
)

@Composable
private fun EmailNumberRow(label: String, value: Int, range: IntRange, onChange: (Int) -> Unit) {
    var text by remember(value) { mutableStateOf(value.toString()) }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label, style = At.type.body, modifier = Modifier.weight(1f))
        OutlinedTextField(
            text,
            { v ->
                text = v.latinDigits().filter { it.isDigit() }.take(6)
                text.toIntOrNull()?.takeIf { it in range }?.let(onChange)
            },
            Modifier.width(110.dp),
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number)
        )
    }
}

/** What is typed for an email account; [key] is empty when the saved one stays. */
internal data class EmailAccountForm(
    val kind: String = "resend",
    val name: String = "",
    val from: String = "",
    val reply: String = "",
    val host: String = "",
    val port: Int = 465,
    val user: String = "",
    val key: String = "",
    val active: Boolean = true
) {
    val ready: Boolean get() = name.isNotBlank() && from.isNotBlank() && (kind != "smtp" || (host.isNotBlank() && user.isNotBlank()))

    fun toJson(): JsonObject = buildJsonObject {
        put("kind", kind)
        put("from_name", name.trim())
        put("from_address", from.trim())
        put("reply_to", reply.trim())
        put("api_key", key.trim())
        put("is_active", active)
        if (kind == "smtp") {
            put("smtp_host", host.trim())
            put("smtp_port", port)
            put("smtp_user", user.trim())
        }
    }

    companion object {
        fun of(p: EmailProvider?) = if (p == null) {
            EmailAccountForm()
        } else {
            EmailAccountForm(
                p.kind,
                p.fromName,
                p.fromAddress,
                p.replyTo.orEmpty(),
                p.smtpHost.orEmpty(),
                p.smtpPort ?: 465,
                p.smtpUser.orEmpty(),
                active = p.isActive
            )
        }
    }
}

@Composable
private fun EmailProviderDialog(p: EmailProvider?, onDismiss: () -> Unit, onSave: (JsonObject) -> Unit) {
    var form by remember { mutableStateOf(EmailAccountForm.of(p)) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(if (p == null) S.string.em_add_account else S.string.sms_edit)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                EmailAccountFields(form, savedHint = p?.keyHint?.takeIf { p.keySet }) { form = it }
            }
        },
        confirmButton = {
            TextButton(enabled = form.ready, onClick = { onSave(form.toJson()) }) { Text(stringResource(S.string.common_save)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_close)) } }
    )
}

/** The fields of an email account: a sending service with a key, or a mailbox through SMTP (D314). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun EmailAccountFields(f: EmailAccountForm, savedHint: String?, onChange: (EmailAccountForm) -> Unit) {
    val c = At.colors
    val smtp = f.kind == "smtp"

    @Composable
    fun field(value: String, label: String, max: Int = 200, type: KeyboardType = KeyboardType.Text, set: (String) -> Unit) =
        OutlinedTextField(
            value,
            { set(it.take(max)) },
            Modifier.fillMaxWidth(),
            label = { Text(label) },
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = type)
        )
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        listOf("resend", "sendgrid", "postmark", "smtp").forEach { k ->
            FilterPill(emailKindName(k), selected = f.kind == k, onClick = { onChange(f.copy(kind = k)) })
        }
    }
    field(f.name, stringResource(S.string.em_from_name), 60) { onChange(f.copy(name = it)) }
    field(f.from, stringResource(S.string.em_from_address), type = KeyboardType.Email) { onChange(f.copy(from = it)) }
    Text(stringResource(if (smtp) S.string.em_smtp_from_hint else S.string.em_from_hint), style = At.type.bodySmall, color = c.textMuted)
    field(f.reply, stringResource(S.string.em_reply_to), type = KeyboardType.Email) { onChange(f.copy(reply = it)) }
    if (smtp) {
        field(f.host, stringResource(S.string.em_smtp_host), type = KeyboardType.Uri) { onChange(f.copy(host = it)) }
        field(f.user, stringResource(S.string.em_smtp_user), type = KeyboardType.Email) { onChange(f.copy(user = it)) }
    }
    OutlinedTextField(
        f.key,
        { onChange(f.copy(key = it.take(500))) },
        Modifier.fillMaxWidth(),
        label = { Text(stringResource(if (smtp) S.string.em_smtp_password else S.string.sms_p_key)) },
        placeholder = { Text(savedHint?.let { stringResource(S.string.sms_p_key_saved, it) } ?: "") },
        visualTransformation = PasswordVisualTransformation(),
        singleLine = true
    )
    Text(stringResource(if (smtp) S.string.em_smtp_hint else S.string.sms_p_key_hint), style = At.type.bodySmall, color = c.textMuted)
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(stringResource(S.string.sms_in_use), style = At.type.body, modifier = Modifier.weight(1f))
        Switch(checked = f.active, onCheckedChange = { onChange(f.copy(active = it)) })
    }
}

/** ✉ Email to one lead (§5.6.5): an email template or free text, a subject, a copy to me, then the status. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun EmailSheet(repo: LeadRepository, institutionId: String, lead: Lead, zone: ZoneId, onDismiss: () -> Unit, onSent: (String) -> Unit) {
    val scope = rememberCoroutineScope()
    var list by remember { mutableStateOf<List<MessageTemplate>?>(null) }
    var ctx by remember { mutableStateOf<TemplateContext?>(null) }
    var past by remember { mutableStateOf<LeadEmails?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var picked by remember { mutableStateOf<MessageTemplate?>(null) }
    var writing by remember { mutableStateOf(false) }
    var to by remember { mutableStateOf(lead.email.orEmpty()) }
    var subject by remember { mutableStateOf("") }
    var body by remember { mutableStateOf("") }
    var ccMe by remember { mutableStateOf(false) }
    var files by remember { mutableStateOf<List<EmailFile>>(emptyList()) }
    var uploading by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var status by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(lead.id) {
        repo.templates("email", lead.id).onSuccess { list = it.templates }.onFailure { error = it.message }
        repo.templateContext(lead.id).onSuccess { ctx = it }.onFailure { error = it.message }
        repo.leadEmails(lead.id).onSuccess { past = it }
    }
    val today = LocalDate.now(zone)
    fun fill(t: MessageTemplate, text: String): String =
        ctx?.let { c -> TemplateFill.fill(text, TemplateFill.values(c, t.lang == "bn", today)).text } ?: text
    val sentText = stringResource(S.string.em_sent)
    val queuedText = stringResource(S.string.em_queued)
    val c = At.colors
    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Column(
            Modifier.padding(horizontal = 16.dp).padding(bottom = 24.dp).verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Text(stringResource(S.string.em_sheet_title, lead.name), style = At.type.title)
            error?.let { Text(it, color = c.danger.fg) }
            if (picked == null && !writing) {
                val rows = list
                when {
                    rows == null || ctx == null -> if (error == null) CircularProgressIndicator(Modifier.padding(16.dp))
                    else -> {
                        if (rows.isEmpty()) Text(stringResource(S.string.em_no_templates), color = c.textMuted)
                        rows.forEach { r ->
                            Column(
                                Modifier.fillMaxWidth().clickable {
                                    picked = r
                                    subject = fill(r, r.subject ?: r.name)
                                    body = fill(r, r.body)
                                }.padding(vertical = 6.dp)
                            ) {
                                Text(r.name, style = At.type.name)
                                Text(
                                    r.subject ?: fill(r, r.body),
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                    style = At.type.bodySmall,
                                    color = c.textMuted
                                )
                            }
                            HorizontalDivider()
                        }
                        TextButton(onClick = { writing = true }) { Text(stringResource(S.string.em_write)) }
                        past?.let { LeadEmailsBlock(it, zone) }
                    }
                }
            } else {
                TextButton(onClick = {
                    picked = null
                    writing = false
                    status = null
                }) { Text(stringResource(S.string.tpl_back)) }
                OutlinedTextField(
                    to,
                    { to = it.take(200) },
                    label = { Text(stringResource(S.string.em_to)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email),
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    subject,
                    { subject = it.take(150) },
                    label = { Text(stringResource(S.string.em_subject)) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    body,
                    { body = it.take(20000) },
                    label = { Text(stringResource(S.string.em_body)) },
                    modifier = Modifier.fillMaxWidth().heightIn(min = 160.dp)
                )
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Checkbox(checked = ccMe, onCheckedChange = { ccMe = it })
                    Text(stringResource(S.string.em_cc_me))
                }
                EmailFilesRow(repo, institutionId, files, { files = it }, { uploading = it })
                status?.let { Text(it, color = c.textBody) }
                Button(enabled = !busy && !uploading && to.isNotBlank() && subject.isNotBlank() && body.isNotBlank(), onClick = {
                    busy = true
                    error = null
                    scope.launch {
                        val r = repo.emailSend(
                            buildJsonObject {
                                put("lead_id", lead.id)
                                put("to", to.trim())
                                put("subject", subject.trim())
                                put("body", body.trim())
                                put("cc_me", ccMe)
                                put("files", JsonArray(files.map { JsonPrimitive(it.id) }))
                                picked?.let { put("template_id", it.id) }
                            }
                        ).getOrElse {
                            error = it.message
                            busy = false
                            return@launch
                        }
                        status = queuedText
                        var s = r
                        var tries = 0
                        while (!s.done && s.notBefore == null && tries < 40) {
                            delay(3000)
                            s = repo.emailStatus(r.id).getOrNull() ?: break
                            tries++
                        }
                        busy = false
                        when {
                            s.status == "sent" -> onSent(sentText)
                            s.done -> error = s.error ?: s.status
                            else -> onSent(queuedText)
                        }
                    }
                }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.em_send)) }
            }
        }
    }
}
