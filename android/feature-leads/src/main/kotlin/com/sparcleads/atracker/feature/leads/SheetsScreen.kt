package com.sparcleads.atracker.feature.leads

import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.SheetLink
import com.sparcleads.atracker.core.model.SheetLinks
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject

// Settings → Google Sheets (§2.13, D326): sheets that bring leads (Google Forms answers), and sheets that leads are written to.

@Composable
fun SheetsScreen(repo: LeadRepository, zone: ZoneId, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val context = LocalContext.current
    var data by remember { mutableStateOf<SheetLinks?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var reload by remember { mutableIntStateOf(0) }
    var link by rememberSaveable { mutableStateOf("") }
    var out by rememberSaveable { mutableStateOf(false) }
    var openId by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val copied = stringResource(S.string.int_copied)
    LaunchedEffect(reload) {
        repo.sheets().onSuccess { data = it }.onFailure { error = it.message }
        // the worker opens a new sheet in a few seconds
        var left = LOOKS
        while (left-- > 0 && data?.links?.any { it.working || it.state == "opening" } == true) {
            delay(LOOK_MS)
            repo.sheets().onSuccess { data = it }
        }
    }
    fun act(block: suspend () -> Result<Unit>) {
        busy = true
        error = null
        scope.launch {
            block().onSuccess { reload++ }.onFailure { error = it.message }
            busy = false
        }
    }
    AtScreen(stringResource(S.string.gs_title), onBack = onBack, subtitle = stringResource(S.string.gs_sub)) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            error?.let { Banner(it, At.colors.danger, icon = AtIcons.TriangleAlert) }
            val d = data
            if (d == null) {
                if (error == null) Loading()
                return@Column
            }
            SheetList(d, zone) { openId = it.id }
            val email = d.email
            if (email == null) {
                Banner(stringResource(S.string.gs_not_ready), At.colors.info, icon = AtIcons.Info)
                return@Column
            }
            CapText(stringResource(S.string.gs_add))
            Text(stringResource(S.string.gs_share, email), style = At.type.bodySmall, color = At.colors.textMuted)
            AtButton(
                stringResource(S.string.gs_copy_email),
                {
                    copyText(context, email)
                    Toast.makeText(context, copied, Toast.LENGTH_SHORT).show()
                },
                kind = ButtonKind.Tonal,
                compact = true
            )
            if (d.canExport) SheetDirection(out) { out = it }
            OutlinedTextField(
                link,
                { link = it.trim().take(MAX_LINK) },
                label = { Text(stringResource(S.string.gs_link)) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
            AtButton(
                stringResource(S.string.gs_add_go),
                { act { repo.sheetAdd(link, if (out) "out" else "in").onSuccess { link = "" } } },
                Modifier.fillMaxWidth(),
                icon = AtIcons.Link,
                enabled = !busy && link.isNotEmpty()
            )
        }
    }
    val d = data
    val open = d?.links?.firstOrNull { it.id == openId }
    if (d != null && open != null) {
        SheetEditor(
            open,
            d,
            onDismiss = { openId = null },
            onDo = { what ->
                openId = null
                act { repo.sheetDo(open.id, what) }
            },
            onSave = { row ->
                openId = null
                act { repo.sheetSave(open.id, row) }
            }
        )
    }
}

private const val MAX_LINK = 300
private const val LOOKS = 6
private const val LOOK_MS = 4000L

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SheetDirection(out: Boolean, onChange: (Boolean) -> Unit) {
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        FilterPill(stringResource(S.string.gs_in), selected = !out, onClick = { onChange(false) })
        FilterPill(stringResource(S.string.gs_out), selected = out, onClick = { onChange(true) })
    }
}

@Composable
internal fun SheetList(d: SheetLinks, zone: ZoneId, onOpen: (SheetLink) -> Unit) {
    val c = At.colors
    if (d.links.isEmpty()) {
        Banner(stringResource(S.string.gs_none), c.info, icon = AtIcons.Info)
        return
    }
    RowGroup(
        rows = d.links.map<_, @Composable () -> Unit> { k ->
            {
                ListLine(
                    title = k.title ?: stringResource(S.string.gs_opening),
                    sub = listOfNotNull(
                        stringResource(if (k.isIn) S.string.gs_in else S.string.gs_out),
                        LeadTime.dayTime(k.lastRunAt, zone)?.let { stringResource(S.string.gs_last, it) },
                        if (k.isIn && k.leads7d > 0) stringResource(S.string.fb_week, k.leads7d) else null,
                        if (!k.isIn && k.lastCount != null) stringResource(S.string.gs_written, k.lastCount ?: 0) else null,
                        if (k.waiting > 0) stringResource(S.string.gs_waiting, k.waiting) else null,
                        k.error
                    ).joinToString(" · "),
                    onClick = { onOpen(k) }
                ) {
                    when (k.state) {
                        "error" -> Pill(stringResource(S.string.gs_problem), c.danger)
                        "opening" -> Pill(stringResource(S.string.fb_working), c.warn)
                        "on" -> Pill(stringResource(S.string.fb_form_on), c.ok)
                        else -> Pill(stringResource(S.string.fb_form_off), c.neutral)
                    }
                }
            }
        }
    )
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SheetEditor(k: SheetLink, d: SheetLinks, onDismiss: () -> Unit, onDo: (String) -> Unit, onSave: (JsonObject) -> Unit) {
    var on by remember(k.id) { mutableStateOf(k.on || k.lastRunAt == null) }
    var fields by remember(k.id) { mutableStateOf(k.fields) }
    var course by remember(k.id) { mutableStateOf(k.courseId) }
    var source by remember(k.id) { mutableStateOf(if (k.isIn) k.sourceId else k.filters.sourceId) }
    var stage by remember(k.id) { mutableStateOf(k.filters.stageId) }
    var view by remember(k.id) { mutableStateOf(k.filters.viewId) }
    var takeOld by remember(k.id) { mutableStateOf(!k.skipOld) }
    var columns by remember(k.id) { mutableStateOf(k.columns) }
    var every by remember(k.id) { mutableStateOf(k.every) }
    fun row() = buildJsonObject {
        put("on", on)
        if (k.isIn) {
            put("fields", buildJsonArray { fields.forEach { add(JsonPrimitive(it)) } })
            put("course_id", course)
            put("source_id", source)
            put("take_old", takeOld)
        } else {
            put("columns", buildJsonArray { columns.forEach { add(JsonPrimitive(it)) } })
            put("every", every)
            putJsonObject("filters") {
                put("view_id", view)
                put("stage_id", stage.takeIf { view == null })
                put("source_id", source.takeIf { view == null })
            }
        }
    }
    val ready = k.title != null
    AtSheet(
        k.title ?: stringResource(S.string.gs_opening),
        onDismiss = onDismiss,
        subtitle = stringResource(if (k.isIn) S.string.gs_in else S.string.gs_out),
        buttons = {
            if (ready) {
                AtButton(
                    stringResource(S.string.common_save),
                    { onSave(row()) },
                    Modifier.fillMaxWidth(),
                    icon = AtIcons.Save,
                    enabled = if (k.isIn) !on || "phone" in fields else columns.isNotEmpty()
                )
            }
        }
    ) {
        Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(AtSpace.gap)) {
            k.error?.let { Banner(it, At.colors.danger, icon = AtIcons.TriangleAlert) }
            if (ready) {
                RowGroup(
                    rows = listOf {
                        SwitchLine(
                            stringResource(if (k.isIn) S.string.gs_on_in else S.string.gs_on_out),
                            stringResource(if (k.isIn) S.string.gs_on_in_hint else S.string.gs_on_out_hint),
                            on
                        ) { on = it }
                    }
                )
                if (k.isIn) {
                    if (k.tabs.size > 1) {
                        CapText(stringResource(S.string.gs_tab))
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            k.tabs.forEach { t ->
                                FilterPill(t, selected = t == k.tab, onClick = {
                                    if (t !=
                                        k.tab
                                    ) {
                                        onSave(buildJsonObject { put("tab", t) })
                                    }
                                })
                            }
                        }
                    }
                    SheetFields(k.headers, fields) { i, f -> fields = fields.mapIndexed { n, x -> if (n == i) f else x } }
                    if (k.lastRunAt == null) {
                        RowGroup(
                            rows = listOf {
                                SwitchLine(stringResource(S.string.gs_old), stringResource(S.string.gs_old_hint), takeOld) { takeOld = it }
                            }
                        )
                    }
                    OptionPick(stringResource(S.string.fb_course), stringResource(S.string.fb_course_none), d.courses, course) {
                        course = it
                    }
                    OptionPick(stringResource(S.string.gs_source), stringResource(S.string.gs_source_web), d.sources, source) {
                        source = it
                    }
                } else {
                    SheetColumns(d.columns, columns) { x -> columns = if (x in columns) columns - x else columns + x }
                    CapText(stringResource(S.string.gs_every))
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        FilterPill(stringResource(S.string.gs_hour), selected = every == "hour", onClick = { every = "hour" })
                        FilterPill(stringResource(S.string.gs_day), selected = every == "day", onClick = { every = "day" })
                    }
                    SheetWhich(d, view, stage, source, onView = { view = it }, onStage = { stage = it }, onSource = { source = it })
                }
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                AtButton(stringResource(S.string.gs_open_again), { onDo("open") }, kind = ButtonKind.Tonal, compact = true)
                if (k.on) AtButton(stringResource(S.string.gs_run), { onDo("run") }, kind = ButtonKind.Tonal, compact = true)
                AtButton(stringResource(S.string.fb_remove), { onDo("remove") }, kind = ButtonKind.Outline, compact = true)
            }
            Text(stringResource(S.string.gs_remove_hint), style = At.type.bodySmall, color = At.colors.textMuted)
        }
    }
}

/** Which leads the sheet gets: a saved view of the Leads list, or a stage and a source (D336). */
@Composable
internal fun SheetWhich(
    d: SheetLinks,
    view: String?,
    stage: String?,
    source: String?,
    onView: (String?) -> Unit,
    onStage: (String?) -> Unit,
    onSource: (String?) -> Unit
) {
    if (d.views.isNotEmpty()) {
        OptionPick(stringResource(S.string.gs_view), stringResource(S.string.gs_view_none), d.views, view, onView)
        Text(
            stringResource(if (view != null) S.string.gs_view_on else S.string.gs_view_hint),
            style = At.type.bodySmall,
            color = At.colors.textMuted
        )
    }
    if (view == null) {
        OptionPick(stringResource(S.string.gs_stage), stringResource(S.string.gs_all), d.stages, stage, onStage)
        OptionPick(stringResource(S.string.gs_source), stringResource(S.string.gs_all), d.sources, source, onSource)
    }
}

/** Each column of the sheet, and the lead field its cells go to. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun SheetFields(headers: List<String>, fields: List<String>, onPick: (Int, String) -> Unit) {
    CapText(stringResource(S.string.gs_fields))
    headers.forEachIndexed { i, h ->
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(h.ifBlank { "—" }, style = At.type.body, color = At.colors.text)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                SheetLink.FIELDS.forEach { f ->
                    FilterPill(
                        stringResource(if (f == "course") S.string.fb_course else fbField(f)),
                        selected = fields.getOrNull(i) == f,
                        onClick = { onPick(i, f) }
                    )
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun SheetColumns(all: List<String>, picked: List<String>, onToggle: (String) -> Unit) {
    CapText(stringResource(S.string.gs_columns))
    Text(stringResource(S.string.gs_columns_hint), style = At.type.bodySmall, color = At.colors.textMuted)
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        all.forEach { x -> FilterPill(stringResource(sheetColumn(x)), selected = x in picked, onClick = { onToggle(x) }) }
    }
}

private fun sheetColumn(key: String): Int = when (key) {
    "name" -> S.string.fb_f_name
    "phone" -> S.string.fb_f_phone
    "whatsapp" -> S.string.gs_c_whatsapp
    "whatsapp_username" -> S.string.gs_c_whatsapp_user
    "alt_phone" -> S.string.fb_f_alt_phone
    "email" -> S.string.fb_f_email
    "area" -> S.string.fb_f_area
    "guardian_name" -> S.string.fb_f_guardian
    "guardian_phone" -> S.string.fb_f_guardian_phone
    "guardian_relation" -> S.string.gs_c_relation
    "courses" -> S.string.fb_course
    "stage" -> S.string.gs_stage
    "rating" -> S.string.gs_c_rating
    "source" -> S.string.gs_source
    "campaign" -> S.string.fb_campaign
    "referred_by" -> S.string.gs_c_referred
    "lead_type" -> S.string.gs_c_type
    "tags" -> S.string.gs_c_tags
    "assigned_to" -> S.string.gs_c_assigned
    "created_at" -> S.string.gs_c_added
    "created_by" -> S.string.gs_c_added_by
    "next_follow_up" -> S.string.gs_c_next
    "last_contact" -> S.string.gs_c_last
    "visit" -> S.string.gs_c_visit
    "score" -> S.string.gs_c_score
    else -> S.string.fb_f_note
}
