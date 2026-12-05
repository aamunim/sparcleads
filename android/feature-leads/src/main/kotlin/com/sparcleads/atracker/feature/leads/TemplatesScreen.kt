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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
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
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.MessageTemplate
import com.sparcleads.atracker.core.model.TemplateFill
import com.sparcleads.atracker.core.model.TemplateList
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.LinkText
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.TextButton
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put

/** The sample lead of the editor preview. */
private val SAMPLE = mapOf(
    "first_name" to "Rahim", "name" to "Rahim Uddin", "course" to "B.Ed", "batch" to "Jan 2027", "batch_start" to "5 Jan 2027",
    "fee" to "• Admission: ৳5,000\n• Course: ৳45,000", "full_fee" to "৳50,000", "discount" to "৳5,000", "final_fee" to "৳45,000",
    "paid" to "৳35,000", "fee_due" to "৳10,000", "visit_time" to "5 Jan 2027, 11:00 AM", "next_call" to "4 Jan 2027, 3:00 PM",
    "papers_missing" to "• SSC certificate\n• Photos (4)", "student_id" to "BED-27-014", "section" to "A",
    "my_name" to "Asha", "my_phone" to "01711000000", "institute" to "Sparc Institute", "address" to "House 12, Road 5, Dhanmondi",
    "map_link" to "https://maps.app/xyz", "office_phone" to "09600000000", "today" to "28 Nov 2026"
)

/** Message templates (§7.5): the admin settings, shared and own templates, the editor. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun TemplatesScreen(repo: LeadRepository, lookups: Lookups, onBack: () -> Unit) {
    var data by remember { mutableStateOf<TemplateList?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var editing by remember { mutableStateOf<MessageTemplate?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    BackHandler(onBack = { if (editing != null) editing = null else onBack() })
    LaunchedEffect(reload) { repo.templates().onSuccess { data = it }.onFailure { error = it.message } }

    editing?.let { t ->
        TemplateEditor(repo, lookups, t, canShare = data?.canManage == true, onDone = {
            editing = null
            reload++
        }, onBack = { editing = null })
        return
    }
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            AtTopBar(stringResource(S.string.tpl_title), onBack = onBack)
            val d = data
            if (d == null) {
                error?.let { Text(it, color = At.colors.danger.fg, modifier = Modifier.padding(16.dp)) }
                    ?: CircularProgressIndicator(Modifier.padding(24.dp))
                return@Column
            }
            Column(
                Modifier.padding(horizontal = 16.dp).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                if (!d.canManage && !(d.enabled && d.canUse)) {
                    Text(stringResource(S.string.tpl_off_for_you))
                    return@Column
                }
                if (d.canManage) TemplateSettingsCard(repo) { reload++ }
                val blank = MessageTemplate(id = "", name = "", body = "")
                TemplateSection(
                    stringResource(S.string.tpl_shared),
                    d.templates.filter { it.isShared },
                    stringResource(S.string.tpl_no_shared),
                    editable = d.canManage,
                    onNew = if (d.canManage) ({ editing = blank.copy(isShared = true) }) else null,
                    onEdit = { editing = it }
                )
                TemplateSection(
                    stringResource(S.string.tpl_mine_title),
                    d.templates.filter { !it.isShared },
                    stringResource(S.string.tpl_no_mine),
                    editable = true,
                    onNew = { editing = blank },
                    onEdit = { editing = it }
                )
                error?.let { Banner(it, At.colors.danger, icon = AtIcons.TriangleAlert) }
            }
        }
    }
}

/** A titled group of templates with a "New" link (mockup #37). */
@Composable
private fun TemplateSection(
    title: String,
    list: List<MessageTemplate>,
    empty: String,
    editable: Boolean,
    onNew: (() -> Unit)?,
    onEdit: (MessageTemplate) -> Unit
) {
    Row(Modifier.padding(start = 4.dp, top = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        CapText(title, Modifier.weight(1f))
        if (onNew != null) LinkText(stringResource(S.string.tpl_new), onNew, underline = false)
    }
    if (list.isEmpty()) {
        Text(empty, style = At.type.bodySmall, color = At.colors.textMuted, modifier = Modifier.padding(start = 4.dp))
    } else {
        RowGroup(rows = list.map<MessageTemplate, @Composable () -> Unit> { t -> { TemplateRow(t, editable) { onEdit(t) } } })
    }
}

@Composable
private fun TemplateRow(t: MessageTemplate, editable: Boolean, onEdit: () -> Unit) {
    val c = At.colors
    val by = when {
        t.channels.containsAll(listOf("whatsapp", "sms")) -> stringResource(S.string.tpl_by_both)
        "sms" in t.channels -> stringResource(S.string.tpl_by_sms)
        "email" in t.channels -> stringResource(S.string.tpl_by_email)
        else -> stringResource(S.string.tpl_by_wa)
    }
    Row(
        Modifier.fillMaxWidth().then(if (editable) Modifier.clickable(onClick = onEdit) else Modifier)
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(t.name, style = At.type.name, color = if (t.isActive) c.text else c.textMuted)
            Text("“${t.body}”", maxLines = 2, overflow = TextOverflow.Ellipsis, style = At.type.bodySmall, color = c.textMuted)
            Text(
                stringResource(S.string.tpl_row_meta, stringResource(tplCategoryLabel(t.category)), by, t.useCount),
                style = At.type.caption,
                color = c.textFaint
            )
        }
        if (!t.isActive) Pill(stringResource(S.string.tpl_off), c.neutral)
        if (editable) Icon(AtIcons.ChevronRight, null, Modifier.size(18.dp), tint = c.textFaint)
    }
}

internal fun tplCategoryLabel(key: String) = when (key) {
    "welcome" -> S.string.tpl_cat_welcome
    "fee" -> S.string.tpl_cat_fee
    "visit" -> S.string.tpl_cat_visit
    "admission" -> S.string.tpl_cat_admission
    "papers" -> S.string.tpl_cat_papers
    "follow_up" -> S.string.tpl_cat_follow_up
    "event" -> S.string.tpl_cat_event
    "greeting" -> S.string.tpl_cat_greeting
    "feedback" -> S.string.tpl_cat_feedback
    else -> S.string.tpl_cat_other
}

/** The admin card: on/off, what the button does, institute details. "Who can use them" keeps its value. */
@Composable
private fun TemplateSettingsCard(repo: LeadRepository, onSaved: () -> Unit) {
    val scope = rememberCoroutineScope()
    var cfg by remember { mutableStateOf<JsonObject?>(null) }
    var version by remember { mutableIntStateOf(0) }
    var name by remember { mutableStateOf("") }
    var address by remember { mutableStateOf("") }
    var map by remember { mutableStateOf("") }
    var phone by remember { mutableStateOf("") }
    var msg by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        repo.settings().onSuccess { all ->
            all["message_templates"]?.let { (v, ver) ->
                cfg = v
                version = ver
                val ins = (v["institute"] as? JsonObject) ?: JsonObject(emptyMap())
                fun s(k: String) = (ins[k] as? JsonPrimitive)?.contentOrNull.orEmpty()
                name = s("name")
                address = s("address")
                map = s("map_link")
                phone = s("phone")
            }
        }.onFailure { msg = it.message }
    }
    val c = cfg ?: return
    val on = (c["enabled"] as? JsonPrimitive)?.booleanOrNull ?: true
    val tap = (c["tap"] as? JsonPrimitive)?.contentOrNull ?: "sheet"
    fun set(key: String, value: kotlinx.serialization.json.JsonElement) {
        cfg = JsonObject(c + (key to value))
        msg = null
    }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(stringResource(S.string.tpl_settings), style = MaterialTheme.typography.titleSmall)
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(stringResource(S.string.tpl_switch))
                Text(
                    stringResource(if (on) S.string.tpl_switch_on else S.string.tpl_switch_off),
                    style = MaterialTheme.typography.bodySmall
                )
            }
            Switch(checked = on, onCheckedChange = { set("enabled", JsonPrimitive(it)) })
        }
        Text(stringResource(S.string.tpl_button_title), style = MaterialTheme.typography.bodyMedium)
        Row(verticalAlignment = Alignment.CenterVertically) {
            RadioButton(selected = tap == "sheet", onClick = { set("tap", JsonPrimitive("sheet")) })
            Text(stringResource(S.string.tpl_tap_sheet))
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            RadioButton(selected = tap == "long_press", onClick = { set("tap", JsonPrimitive("long_press")) })
            Text(stringResource(S.string.tpl_tap_hold))
        }
        Text(stringResource(S.string.tpl_institute), style = MaterialTheme.typography.bodyMedium)
        Text(stringResource(S.string.tpl_institute_hint), style = MaterialTheme.typography.bodySmall)
        OutlinedTextField(name, {
            name = it.take(120)
        }, label = { Text("{institute}") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(address, { address = it.take(500) }, label = { Text("{address}") }, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(map, {
            map = it.take(300)
        }, label = { Text("{map_link}") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(phone, {
            phone = it.take(30)
        }, label = { Text("{office_phone}") }, singleLine = true, modifier = Modifier.fillMaxWidth())
        msg?.let { Text(it, color = At.colors.primary) }
        Button(enabled = !busy, onClick = {
            busy = true
            val value = JsonObject(
                c + (
                    "institute" to buildJsonObject {
                        put("name", name.trim())
                        put("address", address.trim())
                        put("map_link", map.trim())
                        put("phone", phone.trim())
                    }
                    )
            )
            scope.launch {
                repo.setSetting("message_templates", value, version).onSuccess {
                    version += 1
                    cfg = value
                    msg = null
                    onSaved()
                }.onFailure { msg = it.message }
                busy = false
            }
        }) { Text(stringResource(S.string.tpl_save_settings)) }
        HorizontalDivider()
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun TemplateEditor(
    repo: LeadRepository,
    lookups: Lookups,
    t: MessageTemplate,
    canShare: Boolean,
    onDone: () -> Unit,
    onBack: () -> Unit
) {
    val scope = rememberCoroutineScope()
    val isNew = t.id.isEmpty()
    var name by remember { mutableStateOf(t.name) }
    var body by remember { mutableStateOf(TextFieldValue(t.body)) }
    var channels by remember { mutableStateOf(t.channels.toSet()) }
    var subject by remember { mutableStateOf(t.subject.orEmpty()) }
    var lang by remember { mutableStateOf(t.lang) }
    var category by remember { mutableStateOf(t.category) }
    var courses by remember { mutableStateOf(t.courseIds.toSet()) }
    var shared by remember { mutableStateOf(t.isShared) }
    var active by remember { mutableStateOf(t.isActive) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    val errName = stringResource(S.string.tpl_err_name)
    val errBody = stringResource(S.string.tpl_err_body)

    if (confirmDelete) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            text = { Text(stringResource(S.string.tpl_delete_confirm, t.name)) },
            confirmButton = {
                TextButton(onClick = {
                    confirmDelete = false
                    scope.launch { repo.templateDelete(t.id).onSuccess { onDone() }.onFailure { error = it.message } }
                }) { Text(stringResource(S.string.tpl_delete)) }
            },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                TextButton(onClick = onBack) { Text(stringResource(S.string.common_cancel)) }
                Text(
                    stringResource(if (isNew) S.string.tpl_new_title else S.string.tpl_edit_title),
                    style = MaterialTheme.typography.titleLarge
                )
            }
            Column(
                Modifier.padding(horizontal = 16.dp).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                OutlinedTextField(
                    name,
                    { name = it.take(60) },
                    label = { Text(stringResource(S.string.tpl_name)) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                Text(stringResource(S.string.tpl_message), style = MaterialTheme.typography.titleSmall)
                OutlinedTextField(
                    body,
                    { body = it },
                    placeholder = { Text(stringResource(S.string.tpl_placeholder)) },
                    modifier = Modifier.fillMaxWidth().heightIn(min = 140.dp)
                )
                Text(stringResource(S.string.tpl_insert), style = MaterialTheme.typography.bodySmall)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    TemplateFill.KEYS.forEach { k ->
                        FilterChip(selected = false, onClick = {
                            val token = "{$k}"
                            val sel = body.selection
                            val txt = body.text.replaceRange(sel.min, sel.max, token)
                            body = TextFieldValue(txt, TextRange(sel.min + token.length))
                        }, label = { Text("{$k}") })
                    }
                }
                TemplateFill.openBrace(body.text)?.let {
                    Text(stringResource(S.string.tpl_err_brace, it), color = At.colors.danger.fg)
                }
                TemplateFill.unknown(body.text).forEach {
                    Text(stringResource(S.string.tpl_warn_unknown, "{$it}"), color = At.colors.ok.fg)
                }
                Text(stringResource(S.string.tpl_preview), style = MaterialTheme.typography.titleSmall)
                Surface(color = At.colors.surfaceMuted, shape = MaterialTheme.shapes.small) {
                    Text(
                        TemplateFill.fill(body.text, SAMPLE).text,
                        Modifier.padding(10.dp).fillMaxWidth(),
                        style = MaterialTheme.typography.bodySmall
                    )
                }
                Text(stringResource(S.string.tpl_send_by), style = MaterialTheme.typography.titleSmall)
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf(
                        setOf("whatsapp", "sms") to S.string.tpl_by_both,
                        setOf("whatsapp") to S.string.tpl_by_wa,
                        setOf("sms") to S.string.tpl_by_sms,
                        setOf("email") to S.string.tpl_by_email
                    ).forEach { (set, label) ->
                        FilterChip(selected = channels == set, onClick = { channels = set }, label = { Text(stringResource(label)) })
                    }
                }
                if ("email" in channels) {
                    OutlinedTextField(
                        subject,
                        { subject = it.take(150) },
                        label = { Text(stringResource(S.string.em_subject)) },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                }
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    FilterChip(selected = lang == "bn", onClick = { lang = "bn" }, label = { Text("বাংলা") })
                    FilterChip(selected = lang == "en", onClick = { lang = "en" }, label = { Text("English") })
                }
                Text(stringResource(S.string.tpl_category), style = MaterialTheme.typography.titleSmall)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    TEMPLATE_CATEGORIES.forEach { c ->
                        FilterChip(selected = category == c, onClick = {
                            category = c
                        }, label = { Text(stringResource(tplCategoryLabel(c))) })
                    }
                }
                if (lookups.courses.isNotEmpty()) {
                    Text(stringResource(S.string.tpl_courses), style = MaterialTheme.typography.titleSmall)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        lookups.courses.forEach { c ->
                            FilterChip(selected = c.id in courses, onClick = {
                                courses = if (c.id in courses) courses - c.id else courses + c.id
                            }, label = { Text(c.displayName()) })
                        }
                    }
                }
                if (canShare) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(stringResource(S.string.tpl_shared_switch), Modifier.weight(1f))
                        Switch(checked = shared, onCheckedChange = { shared = it })
                    }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(stringResource(S.string.tpl_in_use))
                        Text(stringResource(S.string.tpl_in_use_hint), style = MaterialTheme.typography.bodySmall)
                    }
                    Switch(checked = active, onCheckedChange = { active = it })
                }
                error?.let { Text(it, color = At.colors.danger.fg) }
                Button(enabled = !busy, onClick = {
                    error = when {
                        name.isBlank() -> errName
                        body.text.isBlank() -> errBody
                        else -> null
                    }
                    if (error != null) return@Button
                    busy = true
                    val row = buildJsonObject {
                        put("name", name.trim())
                        put("body", body.text.trim())
                        put("lang", lang)
                        put("channels", buildJsonArray { channels.forEach { add(JsonPrimitive(it)) } })
                        put("category", category)
                        put("course_ids", buildJsonArray { courses.forEach { add(JsonPrimitive(it)) } })
                        put("is_shared", shared)
                        put("is_active", active)
                    }
                    scope.launch {
                        repo.templateSave(t.id.ifEmpty { null }, row, if (isNew) null else t.version)
                            .onSuccess { id ->
                                if ("email" in channels && subject.trim() != t.subject.orEmpty()) {
                                    repo.templateSetSubject(id, subject.trim().ifEmpty { null }).onFailure { error = it.message }
                                }
                                if (error == null) onDone()
                            }.onFailure { error = it.message }
                        busy = false
                    }
                }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.tpl_save)) }
                if (!isNew && (t.mine || canShare)) {
                    TextButton(onClick = {
                        confirmDelete = true
                    }) { Text(stringResource(S.string.tpl_delete), color = At.colors.danger.fg) }
                }
            }
        }
    }
}
