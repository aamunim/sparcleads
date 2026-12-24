package com.sparcleads.atracker

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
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
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ConsentText
import com.sparcleads.atracker.core.model.FieldCondition
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.model.FieldMode
import com.sparcleads.atracker.core.model.FormProtection
import com.sparcleads.atracker.core.model.FormRules
import com.sparcleads.atracker.core.model.FormSection
import com.sparcleads.atracker.core.model.FormSettings
import com.sparcleads.atracker.core.model.FormSummary
import com.sparcleads.atracker.core.model.FormTestResult
import com.sparcleads.atracker.core.model.LookupItem
import com.sparcleads.atracker.core.model.RECORD_FORMS
import com.sparcleads.atracker.core.model.formTexts
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.NavRow
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.core.ui.TextButton
import com.sparcleads.atracker.feature.leads.LeadFieldLabels
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive

// Settings → Forms (D230): which fields the lead forms and the public forms show, hide or require; the
// public forms' protection settings and texts.

private val APP_FORMS = listOf("add_lead", "edit_lead")
private val WEB_FORMS = listOf("public_apply", "public_refer")

/** The form on the applicant's own page (D316): only fields, no junk protection or texts. */
private const val SELF_FORM = "self_form"
private val TEXT_KEYS = listOf("thanks_bn", "thanks_en", "intro_bn", "intro_en")

private fun formName(key: String): Int = when (key) {
    "add_lead" -> S.string.fl_add_lead
    "edit_lead" -> S.string.fl_edit_lead
    "admission" -> S.string.fl_admission
    "guardian" -> S.string.fl_guardian
    "payment" -> S.string.fl_payment
    "public_apply" -> S.string.fl_public_apply
    SELF_FORM -> S.string.fl_self_form
    else -> S.string.fl_public_refer
}

/** Labels of built-in fields: the record forms', the public page's, or the lead form's. */
private fun builtinLabel(formKey: String, key: String): Int? = if (formKey in RECORD_FORMS) {
    when (key) {
        "course" -> S.string.admit_course
        "admitted_at" -> S.string.fl_f_admitted_at
        "note" -> S.string.fl_f_note
        "relation" -> S.string.gd_relation
        "name" -> S.string.gd_name
        "phone" -> S.string.gd_phone
        "whatsapp" -> S.string.fl_f_whatsapp
        "occupation" -> S.string.gd_occupation
        "nid" -> S.string.fl_f_nid
        "amount" -> S.string.fl_f_amount
        "method" -> S.string.fl_f_method
        "paid_at" -> S.string.fl_f_paid_at
        else -> null
    }
} else if (formKey.startsWith("public")) {
    when (key) {
        "name" -> S.string.fl_pb_name
        "phone" -> S.string.fl_pb_phone
        "branch" -> S.string.lead_branch
        "course" -> S.string.fl_pb_course
        "education" -> S.string.fl_pb_education
        "call_time" -> S.string.fl_pb_call_time
        "area" -> S.string.fl_pb_area
        "note" -> S.string.fl_pb_note
        else -> null
    }
} else if (formKey == SELF_FORM) {
    when (key) {
        "name" -> S.string.fl_pb_name
        "whatsapp" -> S.string.fl_f_whatsapp
        "guardian_name" -> S.string.gd_name
        "guardian_relation" -> S.string.gd_relation
        "guardian_phone" -> S.string.gd_phone
        else -> LeadFieldLabels.res(key)
    }
} else {
    LeadFieldLabels.res(key)
}

private fun reasonText(r: String): Int = when (r) {
    "bad_name" -> S.string.fl_r_bad_name
    "blocked_word" -> S.string.fl_r_blocked_word
    "link_in_note" -> S.string.fl_r_link_in_note
    "busy_device" -> S.string.fl_r_busy_device
    "number_other_name" -> S.string.fl_r_number_other_name
    "disposable_email" -> S.string.fl_r_disposable_email
    "too_fast" -> S.string.fl_r_too_fast
    "blocked" -> S.string.fl_r_blocked
    else -> S.string.fl_r_other
}

// ------------------------------------------------------------------------------------------- Form list

@Composable
fun FormsScreen(leads: LeadRepository, onBack: () -> Unit) {
    var rows by remember { mutableStateOf<List<FormSummary>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var open by remember { mutableStateOf<String?>(null) }
    var tries by remember { mutableIntStateOf(0) }
    LaunchedEffect(tries) {
        leads.formsOverview().onSuccess {
            rows = it
            error = null
        }.onFailure { error = it.message }
    }
    val key = open
    if (key != null) {
        val back: () -> Unit = {
            open = null
            tries++
        }
        BackHandler(onBack = back)
        FormEditScreen(leads, key, onBack = back)
        return
    }
    BackHandler(onBack = onBack)
    FormsBody(rows, error, onOpen = { open = it }, onRetry = { tries++ }, onBack = onBack)
}

@Composable
internal fun FormsBody(rows: List<FormSummary>?, error: String?, onOpen: (String) -> Unit, onRetry: () -> Unit, onBack: () -> Unit) {
    val c = At.colors
    AtScreen(stringResource(S.string.fl_title), onBack = onBack, subtitle = stringResource(S.string.fl_sub)) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (error != null) SetLoadFailed(error, onRetry)
            if (rows == null && error == null) SetLoading()
            if (rows != null) {
                CapText(stringResource(S.string.fl_app_forms))
                FormGroup(rows.filter { it.formKey in APP_FORMS }, onOpen)
                CapText(stringResource(S.string.fl_record_forms))
                FormGroup(rows.filter { it.formKey in RECORD_FORMS }, onOpen)
                CapText(stringResource(S.string.fl_web_forms))
                FormGroup(rows.filter { it.formKey in WEB_FORMS || it.formKey == SELF_FORM }, onOpen)
                Text(stringResource(S.string.fl_later), style = At.type.bodySmall, color = c.textMuted)
            }
        }
    }
}

@Composable
private fun FormGroup(rows: List<FormSummary>, onOpen: (String) -> Unit) {
    val c = At.colors
    RowGroup(
        rows = rows.map<FormSummary, @Composable () -> Unit> { f ->
            {
                val sub = buildList {
                    if (f.version == 0) {
                        add(stringResource(if (f.formKey == "edit_lead") S.string.fl_like_add else S.string.fl_default))
                    } else {
                        add(stringResource(S.string.fl_version, f.version))
                        if (f.hidden > 0) add(stringResource(S.string.fl_n_hidden, f.hidden))
                    }
                    f.protection?.let { p ->
                        val a = p["doubtful_action"]?.jsonPrimitive?.contentOrNull
                        add(stringResource(if (a == "accept") S.string.fl_prot_accepts else S.string.fl_prot_holds))
                    }
                }
                NavRow(
                    stringResource(formName(f.formKey)),
                    subtitle = sub.joinToString(" · "),
                    icon = if (f.formKey in WEB_FORMS || f.formKey == SELF_FORM) AtIcons.Globe else AtIcons.FileText,
                    tone = if (f.formKey in WEB_FORMS || f.formKey == SELF_FORM) c.ok else c.info,
                    onClick = { onOpen(f.formKey) }
                )
            }
        }
    )
}

// ------------------------------------------------------------------------------------------- One form

/** What the editor holds while a form is being changed. */
internal data class FormDraft(
    val modes: Map<String, FieldMode>,
    val customOrder: List<String>,
    val protection: FormProtection,
    val texts: Map<String, String>,
    val conditions: Map<String, FieldCondition> = emptyMap(),
    val sections: Map<String, FormSection> = emptyMap(),
    val clearHidden: Boolean = false
) {
    /** Sets [key]'s mode; hiding a field also drops its own condition and takes it out of the others'. */
    fun withMode(key: String, m: FieldMode): FormDraft = copy(
        modes = modes + (key to m),
        conditions = if (m ==
            FieldMode.HIDDEN
        ) {
            (conditions - key).mapNotNull { (k, c) -> c.without(key)?.let { k to it } }.toMap()
        } else {
            conditions
        }
    )

    /** Fields whose condition uses [key]. */
    fun dependents(key: String): List<String> = conditions.filterValues { c -> c.parts.any { it.key == key } }.keys.toList()
}

internal fun formDraftOf(s: FormSettings, defs: List<FieldDef>): FormDraft {
    val rules = FormRules.from(s.layout)
    val pos = rules.order.withIndex().associate { it.value to it.index }
    val custom = defs.filter { !it.archived && it.editable }.sortedWith(compareBy({ pos[it.key] ?: Int.MAX_VALUE }, { it.sort }))
    val modes = buildMap {
        s.builtinFields.forEach { put(it, rules.mode(it)) }
        // a public form starts without the custom fields; the lead forms show them
        custom.forEach {
            put(
                it.key,
                rules.modes[it.key] ?: if (s.isPublic ||
                    s.formKey == SELF_FORM
                ) {
                    FieldMode.HIDDEN
                } else {
                    FieldMode.SHOW
                }
            )
        }
    }
    val keys = custom.map { it.key }.toSet()
    return FormDraft(
        modes,
        custom.map { it.key },
        FormProtection.from(s.protection),
        TEXT_KEYS.associateWith { s.text(it) },
        conditions = rules.conditions.filterKeys { it in keys },
        sections = rules.sections.filterKeys { it in keys },
        clearHidden = rules.clearHidden
    )
}

/** The layout to publish: fields, and for a public form its protection and texts. */
internal fun FormDraft.toLayout(s: FormSettings): JsonObject {
    val keys = s.builtinFields + customOrder
    var layout = FormRules(modes, keys, conditions, sections, clearHidden).toLayout(keys)
    if (s.isPublic) {
        layout = JsonObject(layout + mapOf("protection" to protection.toJson(), "texts" to formTexts(texts)))
    }
    return layout
}

@Composable
fun FormEditScreen(leads: LeadRepository, formKey: String, onBack: () -> Unit) {
    var settings by remember { mutableStateOf<FormSettings?>(null) }
    var defs by remember { mutableStateOf<List<FieldDef>>(emptyList()) }
    var choices by remember { mutableStateOf<Map<String, List<LookupItem>>>(emptyMap()) }
    var loaded by remember { mutableStateOf<FormDraft?>(null) }
    var draft by remember { mutableStateOf<FormDraft?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var saved by remember { mutableStateOf(false) }
    var test by remember { mutableStateOf<FormTestResult?>(null) }
    var tries by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tries) {
        val entity = when (formKey) {
            "admission" -> "student"
            "guardian", "payment" -> formKey
            else -> "lead"
        }
        val f = leads.fieldsList(entity).getOrNull().orEmpty()
        choices = conditionChoices(leads, formKey)
        leads.formSettings(formKey).onSuccess { s ->
            defs = f
            settings = s
            formDraftOf(s, f).let {
                loaded = it
                draft = it
            }
            error = null
        }.onFailure { error = it.message }
    }
    FormEditBody(
        formKey = formKey,
        settings = settings,
        defs = defs,
        draft = draft,
        changed = draft != loaded,
        busy = busy,
        saved = saved,
        error = error,
        test = test,
        onChange = {
            draft = it
            saved = false
        },
        onReset = { draft = loaded },
        onTest = { fields ->
            val d = draft ?: return@FormEditBody
            scope.launch {
                leads.formProtectionTest(formKey, fields, d.protection.toJson())
                    .onSuccess { test = it }
                    .onFailure { error = it.message }
            }
        },
        onPublish = {
            val s = settings ?: return@FormEditBody
            val d = draft ?: return@FormEditBody
            busy = true
            error = null
            scope.launch {
                leads.publishForm(formKey, d.toLayout(s), s.version).onSuccess { v ->
                    settings = s.copy(version = v)
                    loaded = d
                    saved = true
                }.onFailure { error = it.message }
                busy = false
            }
        },
        onRetry = { tries++ },
        onBack = onBack,
        consent = if (formKey == "public_apply") {
            { ConsentTextCard(leads) }
        } else {
            null
        },
        choices = choices
    )
}

@Composable
internal fun FormEditBody(
    formKey: String,
    settings: FormSettings?,
    defs: List<FieldDef>,
    draft: FormDraft?,
    changed: Boolean,
    busy: Boolean,
    saved: Boolean,
    error: String?,
    test: FormTestResult?,
    onChange: (FormDraft) -> Unit,
    onReset: () -> Unit,
    onTest: (JsonObject) -> Unit,
    onPublish: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit,
    startTab: String? = null,
    consent: (@Composable () -> Unit)? = null,
    /** What a condition can pick in the form's built-in fields (D384), by field key. */
    choices: Map<String, List<LookupItem>> = emptyMap()
) {
    val c = At.colors
    val isPublic = formKey in WEB_FORMS
    val tabs = buildList {
        if (formKey != "public_refer") add("fields" to stringResource(S.string.fl_tab_fields))
        if (isPublic) {
            add("protect" to stringResource(S.string.fl_tab_protect))
            add("texts" to stringResource(S.string.fl_tab_texts))
        }
    }
    var tab by remember { mutableStateOf(startTab ?: tabs.first().first) }
    val problem = draft?.protection?.problem()
    val sub = settings?.let { s ->
        listOfNotNull(
            if (isPublic) s.slug?.let { "sparc.app/i/$it" } else null,
            if (s.version > 0) stringResource(S.string.fl_version, s.version) else stringResource(S.string.fl_default)
        ).joinToString(" · ")
    }
    AtScreen(
        stringResource(formName(formKey)),
        onBack = onBack,
        subtitle = sub,
        bottomBar = {
            if (draft != null) {
                BottomActionBar {
                    if (saved && !changed) {
                        Text(
                            stringResource(S.string.fl_published),
                            style = At.type.bodySmall,
                            color = c.ok.fg,
                            modifier = Modifier.weight(1f).padding(vertical = 12.dp)
                        )
                    } else {
                        AtButton(
                            stringResource(S.string.fl_reset),
                            onReset,
                            Modifier.weight(1f),
                            kind = ButtonKind.Outline,
                            enabled = changed && !busy
                        )
                    }
                    AtButton(
                        stringResource(S.string.fl_publish),
                        onPublish,
                        Modifier.weight(1f),
                        enabled = changed && !busy && problem == null
                    )
                }
            }
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (error != null && settings == null) SetLoadFailed(error, onRetry)
            if (settings == null || draft == null) {
                if (error == null) SetLoading()
                return@Column
            }
            if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
            if (tabs.size > 1) Segmented(tabs, tab, { tab = it })
            when (tab) {
                "fields" -> FieldsTab(formKey, settings, defs, draft, choices, onChange)
                "protect" -> ProtectTab(settings, draft, problem, test, onChange, onTest)
                else -> TextsTab(draft, onChange, consent)
            }
        }
    }
}

// ------------------------------------------------------------------------------------------- Fields tab

@Composable
private fun FieldsTab(
    formKey: String,
    s: FormSettings,
    defs: List<FieldDef>,
    d: FormDraft,
    choices: Map<String, List<LookupItem>>,
    onChange: (FormDraft) -> Unit
) {
    val c = At.colors
    val bangla = java.util.Locale.getDefault().language == "bn"
    fun set(key: String, m: FieldMode) = onChange(d.withMode(key, m))
    Text(stringResource(S.string.fl_fields_note), style = At.type.bodySmall, color = c.textMuted)
    CapText(stringResource(S.string.fl_builtin))
    RowGroup(
        rows = s.builtinFields.map<String, @Composable () -> Unit> { key ->
            {
                ModeRow(
                    title = builtinLabel(formKey, key)?.let { stringResource(it) } ?: key,
                    sub = null,
                    locked = key in s.systemFields,
                    showOnly = key in s.showOnly,
                    mode = d.modes[key] ?: FieldMode.SHOW,
                    onMode = { set(key, it) }
                )
            }
        }
    )
    Text(
        stringResource(
            if (formKey ==
                SELF_FORM
            ) {
                S.string.fl_self_note
            } else {
                S.string.fl_builtin_note
            }
        ),
        style = At.type.caption,
        color = c.textMuted
    )
    if (s.isRecord) {
        // own fields for these records come later (D257); some fields follow other settings
        val note = when (formKey) {
            "admission" -> S.string.fl_rec_note_admission
            "payment" -> S.string.fl_rec_note_payment
            else -> S.string.fl_rec_note_guardian
        }
        Banner(stringResource(note), c.info, icon = AtIcons.Info)
    }
    val byKey = defs.associateBy { it.key }
    val custom = d.customOrder.mapNotNull { byKey[it] }
    var conditionFor by remember { mutableStateOf<String?>(null) }
    var sectionAt by remember { mutableStateOf<String?>(null) }
    CapText(stringResource(S.string.fl_custom))
    if (custom.isEmpty()) {
        Text(stringResource(S.string.fl_custom_none), style = At.type.bodySmall, color = c.textMuted)
    } else {
        // the fields split where a section starts (D255); the first group has no title
        val groups = mutableListOf<MutableList<IndexedValue<FieldDef>>>(mutableListOf())
        custom.withIndex().forEach { iv ->
            if (iv.value.key in d.sections && groups.last().isNotEmpty()) groups += mutableListOf<IndexedValue<FieldDef>>()
            groups.last() += iv
        }
        groups.forEach { group ->
            val start = group.firstOrNull()?.value?.key
            val sec = start?.let { d.sections[it] }
            if (sec != null) {
                SectionHeader(sec, bangla, onEdit = { sectionAt = start })
            }
            RowGroup(
                rows = group.map<IndexedValue<FieldDef>, @Composable () -> Unit> { (i, f) ->
                    {
                        val mode = d.modes[f.key] ?: FieldMode.SHOW
                        val cond = d.conditions[f.key]
                        ModeRow(
                            title = f.label(bangla),
                            sub = if (f.required) stringResource(S.string.fl_own_required) else null,
                            locked = false,
                            mode = mode,
                            onMode = { onChange(d.withMode(f.key, it)) },
                            onMove = { up ->
                                val list = d.customOrder.toMutableList()
                                val j = if (up) i - 1 else i + 1
                                if (j in list.indices) {
                                    list.add(j, list.removeAt(i))
                                    onChange(d.copy(customOrder = list))
                                }
                            },
                            first = i == 0,
                            last = i == custom.lastIndex,
                            extra = {
                                if (mode != FieldMode.HIDDEN) {
                                    FieldExtras(
                                        condition = cond?.let { conditionText(it, formKey, byKey, choices, bangla) },
                                        controls = d.dependents(f.key).isNotEmpty(),
                                        sectionStart = f.key in d.sections,
                                        onCondition = { conditionFor = f.key },
                                        onSection = { sectionAt = f.key }
                                    )
                                }
                            }
                        )
                    }
                }
            )
        }
        Text(
            stringResource(if (s.isPublic || s.formKey == SELF_FORM) S.string.fl_custom_note_public else S.string.fl_custom_note),
            style = At.type.caption,
            color = c.textMuted
        )
        if (d.conditions.isNotEmpty()) {
            RowGroup(
                rows = listOf<@Composable () -> Unit>({
                    SetSwitchLine(
                        stringResource(S.string.fl_clear_hidden),
                        stringResource(if (s.isRecord) S.string.fl_clear_hidden_sub_rec else S.string.fl_clear_hidden_sub),
                        d.clearHidden
                    ) { onChange(d.copy(clearHidden = it)) }
                })
            )
        }
    }
    conditionFor?.let { key ->
        val f = byKey[key]
        if (f != null) {
            ConditionSheet(
                field = f,
                current = d.conditions[key],
                controllers = conditionControllers(formKey, key, d, custom, choices),
                bangla = bangla,
                onSave = { cond ->
                    onChange(d.copy(conditions = if (cond == null) d.conditions - key else d.conditions + (key to cond)))
                    conditionFor = null
                },
                onDismiss = { conditionFor = null }
            )
        }
    }
    sectionAt?.let { key ->
        SectionSheet(
            current = d.sections[key],
            onSave = { sec ->
                onChange(d.copy(sections = if (sec == null) d.sections - key else d.sections + (key to sec)))
                sectionAt = null
            },
            onDismiss = { sectionAt = null }
        )
    }
    Banner(stringResource(S.string.fl_hidden_kept), c.info, icon = AtIcons.Info)
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ModeRow(
    title: String,
    sub: String?,
    locked: Boolean,
    mode: FieldMode,
    onMode: (FieldMode) -> Unit,
    showOnly: Boolean = false,
    onMove: ((Boolean) -> Unit)? = null,
    first: Boolean = false,
    last: Boolean = false,
    extra: (@Composable () -> Unit)? = null
) {
    val c = At.colors
    Row(
        Modifier.fillMaxWidth().padding(start = 14.dp, end = 4.dp, top = 8.dp, bottom = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(title, style = At.type.name, color = if (mode == FieldMode.HIDDEN) c.textFaint else c.text)
                if (locked) Icon(AtIcons.Lock, stringResource(S.string.fl_locked), Modifier.padding(top = 1.dp), tint = c.textFaint)
            }
            if (sub != null) Text(sub, style = At.type.caption, color = c.textMuted)
            if (locked) {
                Pill(stringResource(S.string.fl_m_required), c.info)
            } else {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOfNotNull(
                        FieldMode.SHOW to S.string.fl_m_show,
                        if (showOnly) null else FieldMode.REQUIRED to S.string.fl_m_required,
                        FieldMode.HIDDEN to S.string.fl_m_hidden
                    ).forEach { (m, label) -> FilterPill(stringResource(label), mode == m, { onMode(m) }) }
                }
            }
            extra?.invoke()
        }
        if (onMove != null) {
            Column {
                IconButton(onClick = { onMove(true) }, enabled = !first) {
                    Icon(AtIcons.ChevronUp, stringResource(S.string.ff_move_up), tint = if (first) c.outline else c.textMuted)
                }
                IconButton(onClick = { onMove(false) }, enabled = !last) {
                    Icon(AtIcons.ChevronDown, stringResource(S.string.ff_move_down), tint = if (last) c.outline else c.textMuted)
                }
            }
        }
    }
}

// ------------------------------------------------------------------------------------------- Sections and conditions (D255)

@Composable
private fun SectionHeader(sec: FormSection, bangla: Boolean, onEdit: () -> Unit) {
    val c = At.colors
    Row(Modifier.fillMaxWidth().padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(sec.title(bangla), style = At.type.name, color = c.text)
            Text(
                stringResource(if (sec.collapsed) S.string.fl_sec_folded else S.string.fl_sec_open),
                style = At.type.caption,
                color = c.textMuted
            )
        }
        TextButton(onClick = onEdit) { Text(stringResource(S.string.fl_sec_edit)) }
    }
}

/** Under a shown own field: its condition and its section start. */
@Composable
private fun FieldExtras(condition: String?, controls: Boolean, sectionStart: Boolean, onCondition: () -> Unit, onSection: () -> Unit) {
    val c = At.colors
    if (condition != null) {
        Row(
            Modifier.fillMaxWidth().clickable(onClick = onCondition),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            Icon(AtIcons.Eye, null, tint = c.info.fg)
            Text(condition, style = At.type.bodySmall, color = c.info.fg)
        }
    }
    Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        if (condition == null && !controls) {
            TextButton(onClick = onCondition) { Text(stringResource(S.string.fl_cond_add), style = At.type.bodySmall) }
        }
        if (!sectionStart) {
            TextButton(onClick = onSection) { Text(stringResource(S.string.fl_sec_add), style = At.type.bodySmall) }
        }
    }
    if (controls) Text(stringResource(S.string.fl_cond_controls), style = At.type.caption, color = c.textMuted)
}

/** What a condition can pick in the built-in fields of [formKey], by field key (D384); branches only when there are two or more. */
private suspend fun conditionChoices(leads: LeadRepository, formKey: String): Map<String, List<LookupItem>> {
    val drivers = FormRules.DRIVERS[formKey].orEmpty()
    val out = mutableMapOf<String, List<LookupItem>>()
    if ("course" in drivers || "source" in drivers) {
        leads.lookups().onSuccess {
            out["course"] = it.courses
            out["source"] = it.sources
        }
    }
    if ("branch" in drivers) {
        leads.structure().onSuccess { s ->
            if (s.asksBranch) out["branch"] = s.branches.map { LookupItem(id = it.id, name = it.name, isActive = it.active) }
        }
    }
    if ("method" in drivers) {
        val pay = leads.settings().getOrNull()?.get("fees")?.first?.get("payments") as? JsonObject
        out["method"] = (pay?.get("methods") as? JsonArray).orEmpty()
            .mapNotNull { m -> ((m as? JsonObject)?.get("name") as? JsonPrimitive)?.contentOrNull }
            .map { LookupItem(id = it, name = it) }
    }
    return out.filterKeys { it in drivers }
}

/** A field a condition can use: a built-in one of [FormRules.DRIVERS], or a shown own choice / yes-no field without a condition. */
internal data class Controller(val key: String, val label: String, val options: List<Pair<String, String>>)

@Composable
private fun conditionControllers(
    formKey: String,
    self: String,
    d: FormDraft,
    custom: List<FieldDef>,
    choices: Map<String, List<LookupItem>>
): List<Controller> {
    val bangla = java.util.Locale.getDefault().language == "bn"
    val yes = stringResource(S.string.cf_yes)
    val no = stringResource(S.string.cf_no)
    val out = mutableListOf<Controller>()
    FormRules.DRIVERS[formKey].orEmpty().filter { d.modes[it] != FieldMode.HIDDEN }.forEach { key ->
        val options = if (key == "rating") {
            listOf(
                "hot" to stringResource(S.string.rating_hot),
                "warm" to stringResource(S.string.rating_warm),
                "cold" to stringResource(S.string.rating_cold)
            )
        } else {
            // one that is switched off stays while a condition uses it, so saving again does not lose it
            val used = d.conditions[self]?.parts?.firstOrNull { it.key == key }?.values.orEmpty()
            choices[key].orEmpty().filter { it.isActive || it.id in used }.map { it.id to it.label(bangla) }
        }
        if (options.isNotEmpty()) out += Controller(key, builtinLabel(formKey, key)?.let { stringResource(it) } ?: key, options)
    }
    custom.filter {
        it.key != self && it.type in FormRules.CONDITION_TYPES && d.modes[it.key] != FieldMode.HIDDEN && it.key !in d.conditions
    }.forEach { f ->
        out += Controller(
            f.key,
            f.label(bangla),
            if (f.type == "yes_no") listOf("true" to yes, "false" to no) else f.options.map { it.key to it.label(bangla) }
        )
    }
    return out
}

private fun LookupItem.label(bangla: Boolean) = if (bangla) nameBn?.takeIf { it.isNotBlank() } ?: name else name

@Composable
private fun conditionText(
    cond: FieldCondition,
    formKey: String,
    byKey: Map<String, FieldDef>,
    choices: Map<String, List<LookupItem>>,
    bangla: Boolean
): String {
    val parts = cond.parts.map { conditionPart(it, formKey, byKey, choices, bangla) }
    var line = stringResource(S.string.fl_cond_line, parts[0].first, parts[0].second)
    parts.drop(1).forEach { (name, values) ->
        line = stringResource(if (cond.any) S.string.fl_cond_line_or else S.string.fl_cond_line_and, line, name, values)
    }
    return line
}

/** The field and the answers of one condition, in words. */
@Composable
private fun conditionPart(
    cond: FieldCondition,
    formKey: String,
    byKey: Map<String, FieldDef>,
    choices: Map<String, List<LookupItem>>,
    bangla: Boolean
): Pair<String, String> {
    val f = byKey[cond.key]
    val builtIn = cond.key in FormRules.DRIVERS[formKey].orEmpty()
    val name = if (builtIn) {
        builtinLabel(formKey, cond.key)?.let { stringResource(it) } ?: cond.key
    } else {
        f?.label(bangla) ?: cond.key
    }
    val yes = stringResource(S.string.cf_yes)
    val no = stringResource(S.string.cf_no)
    val ratings = mapOf(
        "hot" to stringResource(S.string.rating_hot),
        "warm" to stringResource(S.string.rating_warm),
        "cold" to stringResource(S.string.rating_cold)
    )
    val opts = f?.options?.associate { it.key to it.label(bangla) }.orEmpty()
    val values = cond.values.map { v ->
        when {
            builtIn && cond.key == "rating" -> ratings[v] ?: v
            builtIn -> choices[cond.key].orEmpty().firstOrNull { it.id == v }?.label(bangla) ?: "—"
            f?.type == "yes_no" -> if (v == "true") yes else no
            else -> opts[v] ?: v
        }
    }
    return name to values.joinToString(", ")
}

/** One line of the condition editor: a field, or none picked yet, and the answers ticked. */
private data class ConditionPick(val key: String? = null, val values: Set<String> = emptySet())

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun ConditionSheet(
    field: FieldDef,
    current: FieldCondition?,
    controllers: List<Controller>,
    bangla: Boolean,
    onSave: (FieldCondition?) -> Unit,
    onDismiss: () -> Unit
) {
    val c = At.colors
    var picks by remember {
        mutableStateOf(
            current?.parts?.map {
                ConditionPick(it.key, it.values.toSet())
            } ?: listOf(ConditionPick(controllers.firstOrNull()?.key))
        )
    }
    var any by remember { mutableStateOf(current?.any ?: false) }
    // the answers in the order of the field's list; null while a line is not finished
    val parts = picks.map { p ->
        val options = controllers.firstOrNull { it.key == p.key }?.options.orEmpty().map { it.first }.filter { it in p.values }
        if (p.key == null || options.isEmpty()) null else FieldCondition(p.key, options)
    }
    fun change(i: Int, p: ConditionPick) {
        picks = picks.toMutableList().also { it[i] = p }
    }
    AtSheet(
        stringResource(S.string.fl_cond_title, field.label(bangla)),
        onDismiss = onDismiss,
        buttons = {
            if (current != null) AtButton(stringResource(S.string.fl_cond_remove), { onSave(null) }, kind = ButtonKind.Outline)
            AtButton(
                stringResource(S.string.fl_cond_save),
                { onSave(FieldCondition.of(parts.filterNotNull(), any)) },
                enabled = parts.none { it == null }
            )
        }
    ) {
        if (controllers.isEmpty()) {
            Text(stringResource(S.string.fl_cond_none), style = At.type.bodySmall, color = c.textMuted)
            return@AtSheet
        }
        if (picks.size > 1) {
            Segmented(
                listOf("all" to stringResource(S.string.fl_cond_all), "any" to stringResource(S.string.fl_cond_any)),
                if (any) "any" else "all",
                { any = it == "any" }
            )
        }
        picks.forEachIndexed { i, p ->
            val ctl = controllers.firstOrNull { it.key == p.key }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    if (i == 0) {
                        stringResource(S.string.fl_cond_when)
                    } else {
                        stringResource(if (any) S.string.fl_cond_or_when else S.string.fl_cond_and_when)
                    },
                    style = At.type.label,
                    color = c.text,
                    modifier = Modifier.weight(1f)
                )
                if (picks.size > 1) {
                    IconButton(onClick = { picks = picks.filterIndexed { j, _ -> j != i } }) {
                        Icon(AtIcons.Trash2, stringResource(S.string.fl_cond_drop), tint = c.textMuted)
                    }
                }
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                // a field is used once
                controllers.filter { o -> o.key == p.key || picks.none { it.key == o.key } }.forEach { o ->
                    FilterPill(o.label, p.key == o.key, { if (p.key != o.key) change(i, ConditionPick(o.key)) })
                }
            }
            if (ctl != null) {
                Text(stringResource(S.string.fl_cond_is), style = At.type.label, color = c.text)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    ctl.options.forEach { (v, label) ->
                        FilterPill(label, v in p.values, { change(i, p.copy(values = if (v in p.values) p.values - v else p.values + v)) })
                    }
                }
            }
        }
        if (parts.none { it == null } && picks.size < minOf(FieldCondition.MAX, controllers.size)) {
            TextButton(onClick = { picks = picks + ConditionPick() }) { Text(stringResource(S.string.fl_cond_more)) }
        }
        Text(stringResource(S.string.fl_cond_note), style = At.type.caption, color = c.textMuted)
    }
}

@Composable
internal fun SectionSheet(current: FormSection?, onSave: (FormSection?) -> Unit, onDismiss: () -> Unit) {
    var bn by remember { mutableStateOf(current?.titleBn.orEmpty()) }
    var en by remember { mutableStateOf(current?.titleEn.orEmpty()) }
    var folded by remember { mutableStateOf(current?.collapsed ?: false) }
    AtSheet(
        stringResource(if (current == null) S.string.fl_sec_new else S.string.fl_sec_edit_title),
        onDismiss = onDismiss,
        subtitle = stringResource(S.string.fl_sec_sub),
        buttons = {
            if (current != null) AtButton(stringResource(S.string.fl_sec_remove), { onSave(null) }, kind = ButtonKind.Outline)
            AtButton(
                stringResource(S.string.fl_cond_save),
                { onSave(FormSection(bn.trim(), en.trim(), folded)) },
                enabled = bn.isNotBlank() || en.isNotBlank()
            )
        }
    ) {
        SetField(stringResource(S.string.fl_sec_title_bn), bn, { bn = it.take(60) })
        SetField(stringResource(S.string.fl_sec_title_en), en, { en = it.take(60) })
        SetSwitchLine(stringResource(S.string.fl_sec_fold), stringResource(S.string.fl_sec_fold_sub), folded) { folded = it }
    }
}

// ------------------------------------------------------------------------------------------- Protection tab

@Composable
private fun ProtectTab(
    s: FormSettings,
    d: FormDraft,
    problem: FormProtection.Problem?,
    test: FormTestResult?,
    onChange: (FormDraft) -> Unit,
    onTest: (JsonObject) -> Unit
) {
    val c = At.colors
    val p = d.protection
    fun set(next: FormProtection) = onChange(d.copy(protection = next))
    CapText(stringResource(S.string.fl_check))
    AtCard {
        Text(stringResource(S.string.fl_sms_code), style = At.type.name, color = c.text)
        if (s.smsReady) {
            Segmented(
                listOf(
                    "off" to stringResource(S.string.fl_off),
                    "always" to stringResource(S.string.fl_always),
                    "doubtful" to stringResource(S.string.fl_when_doubtful)
                ),
                p.smsCode,
                { set(p.copy(smsCode = it)) }
            )
        } else {
            Text(stringResource(S.string.fl_sms_code_off), style = At.type.bodySmall, color = c.textMuted)
        }
        Text(stringResource(S.string.fl_captcha), style = At.type.name, color = c.text)
        Text(stringResource(S.string.fl_captcha_off), style = At.type.bodySmall, color = c.textMuted)
    }
    CapText(stringResource(S.string.fl_limits))
    RowGroup(
        rows = listOf<@Composable () -> Unit>(
            {
                StepLine(
                    stringResource(S.string.fl_min_fill),
                    stringResource(S.string.fl_min_fill_sub),
                    stringResource(S.string.fl_seconds, p.minFillSeconds),
                    p.minFillSeconds,
                    "min_fill_seconds",
                    1
                ) {
                    set(p.copy(minFillSeconds = it))
                }
            },
            {
                StepLine(
                    stringResource(S.string.fl_per_number),
                    stringResource(S.string.fl_per_hour),
                    stringResource(S.string.fl_num, p.perNumberHour),
                    p.perNumberHour,
                    "per_number_hour",
                    1
                ) { set(p.copy(perNumberHour = it)) }
            },
            {
                StepLine(
                    stringResource(S.string.fl_per_device),
                    stringResource(S.string.fl_per_device_sub),
                    stringResource(S.string.fl_num, p.perDeviceHour),
                    p.perDeviceHour,
                    "per_device_hour",
                    1
                ) { set(p.copy(perDeviceHour = it)) }
            },
            {
                StepLine(
                    stringResource(S.string.fl_per_form),
                    stringResource(S.string.fl_per_10min),
                    stringResource(S.string.fl_num, p.perForm10Min),
                    p.perForm10Min,
                    "per_form_10min",
                    10
                ) { set(p.copy(perForm10Min = it)) }
            }
        )
    )
    CapText(stringResource(S.string.fl_score))
    AtCard {
        StepLine(
            stringResource(S.string.fl_doubtful_from),
            stringResource(S.string.fl_score_above),
            stringResource(S.string.fl_num, p.doubtfulFrom),
            p.doubtfulFrom,
            "doubtful_from",
            5,
            inCard = true
        ) { set(p.copy(doubtfulFrom = it)) }
        Segmented(
            listOfNotNull(
                "hold" to stringResource(S.string.fl_hold),
                if (s.smsReady) "code" to stringResource(S.string.fl_ask_code) else null,
                "accept" to stringResource(S.string.fl_accept)
            ),
            p.doubtfulAction,
            { set(p.copy(doubtfulAction = it)) }
        )
        StepLine(
            stringResource(S.string.fl_junk_from),
            stringResource(S.string.fl_score_above),
            stringResource(S.string.fl_num, p.junkFrom),
            p.junkFrom,
            "junk_from",
            5,
            inCard = true
        ) { set(p.copy(junkFrom = it)) }
        Segmented(
            listOf("hold" to stringResource(S.string.fl_hold), "drop" to stringResource(S.string.fl_drop)),
            p.junkAction,
            { set(p.copy(junkAction = it)) }
        )
        if (problem != null) Text(stringResource(S.string.fl_err_junk), style = At.type.bodySmall, color = c.danger.fg)
        Text(stringResource(S.string.fl_score_note), style = At.type.bodySmall, color = c.textMuted)
    }
    TestCard(test, onTest)
}

@Composable
private fun StepLine(
    title: String,
    sub: String?,
    shown: String,
    value: Int,
    rangeKey: String,
    step: Int,
    inCard: Boolean = false,
    onChange: (Int) -> Unit
) {
    val c = At.colors
    val range = FormProtection.RANGES.getValue(rangeKey)
    Row(
        Modifier.fillMaxWidth().padding(start = if (inCard) 0.dp else 14.dp, end = if (inCard) 0.dp else 6.dp, top = 4.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = At.type.name, color = c.text)
            if (sub != null) Text(sub, style = At.type.caption, color = c.textMuted)
        }
        IconButton(onClick = { onChange((value - step).coerceIn(range)) }, enabled = value > range.first) {
            Icon(AtIcons.Minus, stringResource(S.string.fl_less), tint = if (value > range.first) c.text else c.outline)
        }
        Text(
            shown,
            style = At.type.name.copy(fontSize = 16.sp),
            color = c.text,
            textAlign = TextAlign.Center,
            modifier = Modifier.width(56.dp)
        )
        IconButton(onClick = { onChange((value + step).coerceIn(range)) }, enabled = value < range.last) {
            Icon(AtIcons.Plus, stringResource(S.string.fl_more), tint = if (value < range.last) c.text else c.outline)
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun TestCard(test: FormTestResult?, onTest: (JsonObject) -> Unit) {
    val c = At.colors
    var name by remember { mutableStateOf("") }
    var note by remember { mutableStateOf("") }
    var phone by remember { mutableStateOf("") }
    CapText(stringResource(S.string.fl_test))
    AtCard {
        Text(stringResource(S.string.fl_test_note), style = At.type.bodySmall, color = c.textMuted)
        SetField(stringResource(S.string.fl_pb_name), name, { name = it.take(80) })
        SetField(stringResource(S.string.fl_pb_phone), phone, { phone = it.take(20) })
        SetField(stringResource(S.string.fl_pb_note), note, { note = it.take(500) }, single = false)
        AtButton(
            stringResource(S.string.fl_test_run),
            {
                onTest(JsonObject(mapOf("name" to JsonPrimitive(name), "phone" to JsonPrimitive(phone), "note" to JsonPrimitive(note))))
            },
            Modifier.fillMaxWidth(),
            kind = ButtonKind.Outline,
            icon = AtIcons.ShieldCheck,
            enabled = name.isNotBlank() || note.isNotBlank()
        )
        if (test != null) {
            val tone = when (test.verdict) {
                "ok" -> c.ok
                "doubtful" -> c.warn
                else -> c.danger
            }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(stringResource(S.string.fl_num, test.score), style = At.type.title.copy(fontSize = 28.sp), color = tone.fg)
                FlowRow(
                    Modifier.weight(1f),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    if (test.reasons.isEmpty()) Pill(stringResource(S.string.fl_r_none), c.ok)
                    test.reasons.forEach { Pill(stringResource(reasonText(it)), tone) }
                }
            }
            val verdict = when (test.verdict) {
                "ok" -> S.string.fl_v_ok
                "doubtful" -> when (test.action) {
                    "accept" -> S.string.fl_v_doubtful_accept
                    "code" -> S.string.fl_v_doubtful_code
                    else -> S.string.fl_v_doubtful_hold
                }
                "blocked" -> S.string.fl_v_blocked
                else -> if (test.action == "hold") S.string.fl_v_junk_hold else S.string.fl_v_junk_drop
            }
            Text(stringResource(verdict), style = At.type.bodySmall, color = tone.fg)
        }
    }
}

// ------------------------------------------------------------------------------------------- Texts tab

@Composable
private fun TextsTab(d: FormDraft, onChange: (FormDraft) -> Unit, consent: (@Composable () -> Unit)?) {
    val c = At.colors
    fun set(k: String, v: String) = onChange(d.copy(texts = d.texts + (k to v)))
    AtCard {
        SetField(
            stringResource(S.string.fl_thanks_bn),
            d.texts["thanks_bn"].orEmpty(),
            { set("thanks_bn", it.take(500)) },
            hint = stringResource(S.string.fl_thanks_hint),
            single = false
        )
        SetField(
            stringResource(S.string.fl_thanks_en),
            d.texts["thanks_en"].orEmpty(),
            { set("thanks_en", it.take(500)) },
            hint = stringResource(S.string.fl_en_hint),
            single = false
        )
        SetField(
            stringResource(S.string.fl_intro_bn),
            d.texts["intro_bn"].orEmpty(),
            { set("intro_bn", it.take(300)) },
            hint = stringResource(S.string.fl_intro_hint),
            single = false
        )
        SetField(
            stringResource(S.string.fl_intro_en),
            d.texts["intro_en"].orEmpty(),
            { set("intro_en", it.take(300)) },
            hint = stringResource(S.string.fl_en_hint),
            single = false
        )
    }
    if (consent != null) consent() else Text(stringResource(S.string.fl_consent_note), style = At.type.bodySmall, color = c.textMuted)
}

/** The apply form's agreement to SMS / WhatsApp / email, published as its own frozen version (D275). */
@Composable
private fun ConsentTextCard(leads: LeadRepository) {
    val scope = rememberCoroutineScope()
    var current by remember { mutableStateOf<ConsentText?>(null) }
    var loaded by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var saved by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(Unit) {
        leads.consentText("public_apply").onSuccess { current = it }.onFailure { error = it.message }
        loaded = true
    }
    if (!loaded) return
    ConsentTextBody(current, busy, saved, error) { en, bn, ch ->
        busy = true
        error = null
        scope.launch {
            leads.publishConsentText("public_apply", en, bn, ch).onSuccess { v ->
                current = ConsentText(current?.id ?: "", "public_apply", v, en, bn, ch)
                saved = true
            }.onFailure { error = it.message }
            busy = false
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun ConsentTextBody(
    current: ConsentText?,
    busy: Boolean,
    saved: Boolean,
    error: String?,
    onPublish: (String, String, List<String>) -> Unit
) {
    val c = At.colors
    var bn by remember(current) { mutableStateOf(current?.textBn ?: "") }
    var en by remember(current) { mutableStateOf(current?.textEn ?: "") }
    var channels by remember(current) { mutableStateOf(current?.channels?.toSet() ?: setOf("sms", "whatsapp")) }
    val changed = current == null || bn.trim() != current.textBn || en.trim() != current.textEn || channels != current.channels.toSet()
    val ready = bn.isNotBlank() && en.isNotBlank() && channels.isNotEmpty()
    CapText(stringResource(S.string.cns_text_cap))
    AtCard {
        Text(
            if (current == null) stringResource(S.string.cns_text_none) else stringResource(S.string.cns_text_version, current.version),
            style = At.type.bodySmall,
            color = c.textMuted
        )
        SetField(stringResource(S.string.cns_text_bn), bn, {
            bn = it.take(300)
        }, hint = stringResource(S.string.cns_text_hint), single = false)
        SetField(stringResource(S.string.cns_text_en), en, {
            en = it.take(300)
        }, hint = stringResource(S.string.cns_text_en_hint), single = false)
        CapText(stringResource(S.string.cns_text_channels))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf("sms" to S.string.cns_ch_sms, "whatsapp" to S.string.cns_ch_wa, "email" to S.string.cns_ch_email).forEach { (k, label) ->
                FilterPill(stringResource(label), selected = k in channels, onClick = {
                    channels =
                        if (k in channels) channels - k else channels + k
                })
            }
        }
        if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
        if (saved && !changed) {
            Text(stringResource(S.string.cns_text_published), style = At.type.bodySmall, color = c.ok.fg)
        }
        AtButton(
            stringResource(S.string.cns_text_publish),
            { onPublish(en.trim(), bn.trim(), listOf("sms", "whatsapp", "email").filter { it in channels }) },
            Modifier.fillMaxWidth(),
            kind = ButtonKind.Outline,
            enabled = changed && ready && !busy
        )
    }
    Text(stringResource(S.string.cns_text_note), style = At.type.bodySmall, color = c.textMuted)
}
