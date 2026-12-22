package com.sparcleads.atracker.feature.leads

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.data.WaOpens
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.Lead
import com.sparcleads.atracker.core.model.MessageTemplate
import com.sparcleads.atracker.core.model.ShareFormat
import com.sparcleads.atracker.core.model.ShareLead
import com.sparcleads.atracker.core.model.SharePerson
import com.sparcleads.atracker.core.model.TemplateContext
import com.sparcleads.atracker.core.model.TemplateFill
import com.sparcleads.atracker.core.model.TemplateList
import com.sparcleads.atracker.core.model.WhatsAppLink
import com.sparcleads.atracker.core.ui.ActionCircle
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.TextButton
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.launch

// ---------------------------------------------------------------------------
// Opening WhatsApp and SMS (§2.41 §6.1, §2.20 review additions)
// ---------------------------------------------------------------------------

private val WA_PACKAGES = listOf("com.whatsapp", "com.whatsapp.w4b")

internal fun copyText(context: Context, text: String) {
    val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return
    cm.setPrimaryClip(ClipData.newPlainText("message", text))
}

private fun tryStart(context: Context, intent: Intent): Boolean = try {
    context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    true
} catch (_: ActivityNotFoundException) {
    false
} catch (_: SecurityException) {
    false
}

/** Opening a lead's chat: [opened] and the message to show, if any. */
internal data class OpenResult(val opened: Boolean, val message: String?)

/** A lead's WhatsApp open to record (D242): who, from where, and the template sent, if any. */
internal data class WaTrack(
    val leadId: String,
    val leadName: String,
    val source: String,
    val templateId: String? = null,
    val templateName: String? = null,
    val edited: Boolean = false
)

/** Opens the chat and, with [track], records the open so the app can ask on return what happened. */
internal fun openLeadWhatsApp(context: Context, number: String?, username: String?, text: String?, track: WaTrack? = null): OpenResult {
    val r = openChat(context, number, username, text)
    if (r.opened && track != null) {
        WaOpens.opened(
            context,
            track.leadId,
            track.leadName,
            track.source,
            withText = !text.isNullOrBlank(),
            templateId = track.templateId,
            templateName = track.templateName,
            edited = track.edited
        )
    }
    return r
}

private fun openChat(context: Context, number: String?, username: String?, text: String?): OpenResult {
    val digits = WhatsAppLink.digits(number)
    if (digits != null) {
        val enc = text?.takeIf { it.isNotEmpty() }?.let { WhatsAppLink.encode(it) }
        val app = Uri.parse("whatsapp://send?phone=$digits" + (enc?.let { "&text=$it" } ?: ""))
        if (tryStart(context, Intent(Intent.ACTION_VIEW, app))) return OpenResult(true, null)
        val web = Uri.parse("https://wa.me/$digits" + (enc?.let { "?text=$it" } ?: ""))
        if (tryStart(context, Intent(Intent.ACTION_VIEW, web))) return OpenResult(true, null)
        return OpenResult(false, context.getString(S.string.wa_not_available))
    }
    if (username != null) {
        val msg = if (text.isNullOrEmpty()) {
            copyText(context, "@$username")
            context.getString(S.string.wa_user_copied, username)
        } else {
            copyText(context, text)
            context.getString(S.string.wa_user_text_copied, username)
        }
        val launched = WA_PACKAGES.any { p ->
            context.packageManager.getLaunchIntentForPackage(p)?.let { tryStart(context, it) } ?: false
        }
        return if (launched) OpenResult(true, msg) else OpenResult(false, context.getString(S.string.wa_not_available))
    }
    return OpenResult(false, context.getString(S.string.wa_not_available))
}

internal fun openSms(context: Context, phone: String, text: String?): OpenResult {
    val i = Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:$phone"))
    if (!text.isNullOrEmpty()) i.putExtra("sms_body", text)
    return if (tryStart(context, i)) OpenResult(true, null) else OpenResult(false, context.getString(S.string.sms_not_available))
}

/** "💬 Open WhatsApp": the text with no chat chosen; WhatsApp asks whom to send it to. */
private fun openWhatsAppText(context: Context, text: String): Boolean {
    val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
    val installed = WA_PACKAGES.filter { context.packageManager.getLaunchIntentForPackage(it) != null }
    return when (installed.size) {
        1 -> tryStart(context, Intent(send).setPackage(installed[0]))
        0 -> false
        // both WhatsApp and WhatsApp Business: the user picks
        else -> tryStart(context, Intent.createChooser(send, context.getString(S.string.share_open_wa)))
    }
}

// ---------------------------------------------------------------------------
// The lead page row: 💬 WhatsApp, ✉️ SMS, 📤 Share
// ---------------------------------------------------------------------------

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun ContactBar(
    repo: LeadRepository,
    lead: Lead,
    zone: ZoneId,
    prefsKey: String,
    onLogged: () -> Unit,
    leading: @Composable () -> Unit = {}
) {
    val context = LocalContext.current
    var info by remember { mutableStateOf<TemplateList?>(null) }
    var sheet by remember { mutableStateOf<String?>(null) }
    var sharing by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }
    var canEmail by remember { mutableStateOf(false) }
    var emailing by remember { mutableStateOf(false) }
    LaunchedEffect(lead.id) {
        info = repo.templates(channel = "none", leadId = lead.id).getOrNull()
        canEmail = repo.emailCanSend().getOrDefault(false)
    }
    val canUse = info?.let { it.enabled && it.canUse } ?: false
    val tapSheet = info?.tap != "long_press"
    val hasWa = lead.whatsappNumber != null || lead.phone != null || lead.whatsappUsername != null

    sheet?.let { channel ->
        TemplateSheet(repo, lead, channel, zone, onDismiss = { sheet = null }, onSent = { text ->
            sheet = null
            message = text
            onLogged()
        })
    }
    if (emailing) {
        EmailSheet(repo, prefsKey.substringBefore(":"), lead, zone, onDismiss = { emailing = false }, onSent = { text ->
            emailing = false
            message = text
            onLogged()
        })
    }
    if (sharing) {
        ShareLeadsSheet(repo, listOf(lead.id), lead.name, zone, prefsKey, onDismiss = { sharing = false }, onDone = { text ->
            sharing = false
            message = text
            onLogged()
        })
    }
    val c = At.colors
    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally), verticalAlignment = Alignment.Top) {
            leading()
            if (hasWa && lead.deletedAt == null) {
                fun plain() {
                    message = openLeadWhatsApp(
                        context,
                        lead.whatsappNumber ?: lead.phone,
                        lead.whatsappUsername,
                        null,
                        WaTrack(lead.id, lead.name, "lead_page")
                    ).message
                }
                ActionCircle(
                    AtIcons.MessageCircle,
                    stringResource(S.string.wa_button),
                    onClick = { if (canUse && tapSheet) sheet = "whatsapp" else plain() },
                    container = c.whatsapp.bg,
                    tint = c.whatsapp.fg,
                    onLongClick = { if (canUse) sheet = "whatsapp" }
                )
            }
            if (lead.phone != null && lead.deletedAt == null) {
                ActionCircle(
                    AtIcons.MessageSquare,
                    stringResource(S.string.sms_button),
                    onClick = {
                        if (canUse && tapSheet) {
                            sheet = "sms"
                        } else {
                            message = openSms(context, lead.phone.orEmpty(), null).message
                        }
                    },
                    container = c.info.bg,
                    tint = c.primary,
                    onLongClick = { if (canUse) sheet = "sms" }
                )
            }
            if (canEmail && lead.deletedAt == null) {
                ActionCircle(
                    AtIcons.Mail,
                    stringResource(S.string.em_button),
                    onClick = { emailing = true },
                    container = c.surface,
                    tint = c.primary
                )
            }
            ActionCircle(AtIcons.Share2, stringResource(S.string.share_button), onClick = {
                sharing = true
            }, container = c.surface, tint = c.text)
        }
        message?.let { Text(it, color = c.primary, style = At.type.bodySmall, modifier = Modifier.padding(top = 6.dp)) }
    }
}

// ---------------------------------------------------------------------------
// TemplateSheet (§7.4)
// ---------------------------------------------------------------------------

internal val TEMPLATE_CATEGORIES = listOf(
    "welcome", "fee", "visit", "admission", "papers", "follow_up", "event", "greeting", "feedback", "other"
)

private fun keyLabel(key: String) = when (key) {
    "first_name" -> S.string.tpl_v_first_name
    "name" -> S.string.tpl_v_name
    "course" -> S.string.tpl_v_course
    "batch", "batch_start" -> S.string.tpl_v_batch
    "fee", "full_fee", "discount", "final_fee", "paid", "fee_due" -> S.string.tpl_v_fee
    "visit_time" -> S.string.tpl_v_visit_time
    "next_call" -> S.string.tpl_v_next_call
    "papers_missing" -> S.string.tpl_v_papers
    "student_id", "section" -> S.string.tpl_v_student
    "my_name" -> S.string.tpl_v_my_name
    "my_phone" -> S.string.tpl_v_my_phone
    "institute" -> S.string.tpl_v_institute
    "address" -> S.string.tpl_v_address
    "map_link" -> S.string.tpl_v_map_link
    "office_phone" -> S.string.tpl_v_office_phone
    else -> S.string.tpl_v_today
}

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
private fun TemplateSheet(
    repo: LeadRepository,
    lead: Lead,
    channel: String,
    zone: ZoneId,
    onDismiss: () -> Unit,
    onSent: (String) -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var list by remember { mutableStateOf<List<MessageTemplate>?>(null) }
    var ctx by remember { mutableStateOf<TemplateContext?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var q by remember { mutableStateOf("") }
    var cat by remember { mutableStateOf<String?>(null) }
    var picked by remember { mutableStateOf<MessageTemplate?>(null) }
    var text by remember { mutableStateOf("") }
    var filled by remember { mutableStateOf<TemplateFill.Filled?>(null) }
    var anyway by remember { mutableStateOf(false) }
    LaunchedEffect(lead.id, channel) {
        repo.templates(channel, lead.id).onSuccess { list = it.templates }.onFailure { error = it.message }
        repo.templateContext(lead.id).onSuccess { ctx = it }.onFailure { error = it.message }
    }
    val today = LocalDate.now(zone)
    fun fillOf(t: MessageTemplate): TemplateFill.Filled? =
        ctx?.let { c -> TemplateFill.fill(t.body, TemplateFill.values(c, t.lang == "bn", today)) }

    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Column(
            Modifier.padding(horizontal = 16.dp).padding(bottom = 24.dp).verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            val t = picked
            if (t == null) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        stringResource(if (channel == "sms") S.string.tpl_sheet_sms else S.string.tpl_sheet_wa, lead.name),
                        style = MaterialTheme.typography.titleMedium,
                        modifier = Modifier.weight(1f)
                    )
                    TextButton(onClick = {
                        onDismiss()
                        if (channel == "sms") {
                            lead.phone?.let { openSms(context, it, null) }
                        } else {
                            openLeadWhatsApp(
                                context,
                                lead.whatsappNumber ?: lead.phone,
                                lead.whatsappUsername,
                                null,
                                WaTrack(lead.id, lead.name, "lead_page")
                            )
                        }
                    }) { Text(stringResource(S.string.tpl_open_chat)) }
                }
                OutlinedTextField(
                    q,
                    { q = it },
                    label = { Text(stringResource(S.string.tpl_search)) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                val rows = list
                when {
                    error != null -> Text(error!!, color = At.colors.danger.fg)
                    rows == null || ctx == null -> CircularProgressIndicator(Modifier.padding(16.dp))
                    else -> {
                        val cats = rows.map { it.category }.distinct()
                        if (cats.size > 1) {
                            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                FilterChip(selected = cat == null, onClick = {
                                    cat = null
                                }, label = { Text(stringResource(S.string.tpl_all)) })
                                cats.forEach { c ->
                                    FilterChip(selected = cat == c, onClick = {
                                        cat = c
                                    }, label = { Text(stringResource(tplCategoryLabel(c))) })
                                }
                            }
                        }
                        val shown = rows.filter { r ->
                            (cat == null || r.category == cat) &&
                                (q.isBlank() || r.name.contains(q, true) || r.body.contains(q, true))
                        }
                        if (shown.isEmpty()) Text(stringResource(S.string.tpl_empty))
                        shown.forEach { r ->
                            val f = fillOf(r)
                            Column(
                                Modifier.fillMaxWidth().clickable {
                                    picked = r
                                    filled = f
                                    text = f?.text.orEmpty()
                                    anyway = false
                                }.padding(vertical = 6.dp)
                            ) {
                                Text(
                                    r.name + if (r.mine) " · " + stringResource(S.string.tpl_mine) else "",
                                    style = MaterialTheme.typography.titleSmall
                                )
                                Text(
                                    f?.text.orEmpty(),
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                    style = MaterialTheme.typography.bodySmall
                                )
                            }
                            HorizontalDivider()
                        }
                    }
                }
            } else {
                TextButton(onClick = { picked = null }) { Text(stringResource(S.string.tpl_back)) }
                Text(t.name, style = MaterialTheme.typography.titleMedium)
                val missing = filled?.missing.orEmpty()
                if (missing.isNotEmpty()) {
                    Text(
                        stringResource(S.string.tpl_missing, missing.map { stringResource(keyLabel(it)) }.distinct().joinToString(", ")),
                        color = At.colors.danger.fg
                    )
                }
                val gate = ctx?.consent?.get(channel)
                val blocked = gate != null && !gate.allow
                if (blocked) {
                    Text(stringResource(S.string.tpl_opted_out), color = At.colors.danger.fg)
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Checkbox(checked = anyway, onCheckedChange = { anyway = it })
                        Text(stringResource(S.string.tpl_send_anyway))
                    }
                }
                OutlinedTextField(text, { text = it }, modifier = Modifier.fillMaxWidth().heightIn(min = 140.dp))
                Text(
                    stringResource(if (channel == "sms") S.string.tpl_hint_sms else S.string.tpl_hint_wa),
                    style = MaterialTheme.typography.bodySmall
                )
                Button(enabled = text.isNotBlank() && (!blocked || anyway), onClick = {
                    val edited = text != filled?.text
                    val r = if (channel == "sms") {
                        openSms(context, lead.phone.orEmpty(), text)
                    } else {
                        openLeadWhatsApp(
                            context,
                            lead.whatsappNumber ?: lead.phone,
                            lead.whatsappUsername,
                            text,
                            WaTrack(lead.id, lead.name, "template", t.id, t.name, edited)
                        )
                    }
                    if (!r.opened) {
                        error = r.message
                        picked = null
                    } else {
                        scope.launch {
                            // WhatsApp: the server writes the template row from the open's answer (D242)
                            if (channel == "sms") repo.logTemplateSent(lead.id, t.id, channel, edited)
                            onSent(r.message ?: context.getString(S.string.tpl_sent, t.name))
                        }
                    }
                }) { Text(stringResource(if (channel == "sms") S.string.tpl_open_sms else S.string.tpl_open_wa)) }
            }
        }
    }
}

// ---------------------------------------------------------------------------
// ShareLeadsSheet (§2.20.1)
// ---------------------------------------------------------------------------

private fun shareFieldLabel(f: ShareFormat.Field) = when (f) {
    ShareFormat.Field.NAME -> S.string.share_f_name
    ShareFormat.Field.PHONE -> S.string.share_f_phone
    ShareFormat.Field.WHATSAPP -> S.string.share_f_whatsapp
    ShareFormat.Field.COURSE -> S.string.share_f_course
    ShareFormat.Field.STAGE -> S.string.share_f_stage
    ShareFormat.Field.SOURCE -> S.string.share_f_source
    ShareFormat.Field.AREA -> S.string.share_f_area
    ShareFormat.Field.GUARDIAN -> S.string.share_f_guardian
    ShareFormat.Field.NEXT_CALL -> S.string.share_f_next_call
    ShareFormat.Field.LAST_NOTE -> S.string.share_f_last_note
    ShareFormat.Field.ASSIGNED -> S.string.share_f_assigned
}

private const val SHARE_PREFS = "share_leads"

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun ShareLeadsSheet(
    repo: LeadRepository,
    ids: List<String>,
    title: String,
    zone: ZoneId,
    prefsKey: String,
    onDismiss: () -> Unit,
    onDone: (String) -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val prefs = remember { context.getSharedPreferences(SHARE_PREFS, Context.MODE_PRIVATE) }
    var leads by remember { mutableStateOf<List<ShareLead>?>(null) }
    var people by remember { mutableStateOf<List<SharePerson>>(emptyList()) }
    var error by remember { mutableStateOf<String?>(null) }
    var fields by remember {
        mutableStateOf(
            prefs.getString("$prefsKey:fields", null)?.split(",")?.mapNotNull { ShareFormat.Field.of(it) }?.toSet()
                ?: ShareFormat.Field.DEFAULTS
        )
    }
    var bangla by remember { mutableStateOf(prefs.getBoolean("$prefsKey:bangla", true)) }
    var heading by remember { mutableStateOf("") }
    var note by remember { mutableStateOf("") }
    LaunchedEffect(ids) {
        repo.shareInfo(ids).onSuccess {
            if (it.isEmpty()) error = context.getString(S.string.share_cant_see) else leads = it
        }.onFailure { error = it.message ?: context.getString(S.string.share_cant_load) }
        repo.sharePeople().onSuccess { people = it }
    }
    fun save(f: Set<ShareFormat.Field>, bn: Boolean) {
        prefs.edit().putString("$prefsKey:fields", f.joinToString(",") { it.key }).putBoolean("$prefsKey:bangla", bn).apply()
    }
    val text = leads?.let { ShareFormat.build(it, fields + ShareFormat.Field.NAME, bangla, heading, note, zone) }.orEmpty()
    fun log(toUser: String?, toast: String) {
        val l = leads ?: return
        scope.launch {
            // logging never blocks the share
            repo.logShare(l.map { it.id }, toUser, fields.map { it.key })
            onDone(toast)
        }
    }

    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Column(
            Modifier.padding(horizontal = 16.dp).padding(bottom = 24.dp).verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Text(
                stringResource(S.string.share_title, if (ids.size == 1) title else stringResource(S.string.share_n_leads, ids.size)),
                style = MaterialTheme.typography.titleMedium
            )
            error?.let { Text(it, color = At.colors.danger.fg) }
            if (leads == null && error == null) CircularProgressIndicator(Modifier.padding(16.dp))
            if (leads != null) {
                Text(stringResource(S.string.share_what), style = MaterialTheme.typography.titleSmall)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    ShareFormat.Field.entries.filter { it != ShareFormat.Field.NAME }.forEach { f ->
                        FilterChip(selected = f in fields, onClick = {
                            fields = if (f in fields) fields - f else fields + f
                            save(fields, bangla)
                        }, label = { Text(stringResource(shareFieldLabel(f))) })
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    FilterChip(selected = !bangla, onClick = {
                        bangla = false
                        save(fields, false)
                    }, label = { Text("English") })
                    FilterChip(selected = bangla, onClick = {
                        bangla = true
                        save(fields, true)
                    }, label = { Text("বাংলা") })
                }
                OutlinedTextField(
                    heading,
                    { heading = it.take(120) },
                    label = { Text(stringResource(S.string.share_heading)) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    note,
                    { note = it.take(500) },
                    label = { Text(stringResource(S.string.share_note)) },
                    modifier = Modifier.fillMaxWidth()
                )
                Text(stringResource(S.string.share_preview), style = MaterialTheme.typography.titleSmall)
                Surface(color = At.colors.surfaceMuted, shape = MaterialTheme.shapes.small) {
                    Text(text, Modifier.padding(10.dp).fillMaxWidth(), style = MaterialTheme.typography.bodySmall)
                }
                Button(onClick = {
                    if (openWhatsAppText(context, text)) {
                        log(null, context.getString(S.string.share_opened))
                    } else {
                        copyText(context, text)
                        log(null, context.getString(S.string.share_copied))
                    }
                }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.share_open_wa)) }
                people.forEach { p ->
                    OutlinedButton(onClick = {
                        val digits = WhatsAppLink.digits(p.whatsapp) ?: return@OutlinedButton
                        val link = WhatsAppLink.waMe(digits, text)
                        if (link != null && tryStart(context, Intent(Intent.ACTION_VIEW, Uri.parse(link)))) {
                            log(p.userId, context.getString(S.string.share_sent_to, p.name))
                        } else {
                            copyText(context, text)
                            tryStart(context, Intent(Intent.ACTION_VIEW, Uri.parse("https://wa.me/$digits")))
                            log(p.userId, context.getString(S.string.share_long_copied))
                        }
                    }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.share_send_to, p.name)) }
                }
                TextButton(onClick = {
                    copyText(context, text)
                    log(null, context.getString(S.string.share_copied))
                }) { Text(stringResource(S.string.share_copy)) }
            }
        }
    }
}
