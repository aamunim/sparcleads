package com.sparcleads.atracker.feature.leads

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.FacebookLeads
import com.sparcleads.atracker.core.model.FbForm
import com.sparcleads.atracker.core.model.FbOption
import com.sparcleads.atracker.core.model.FbPage
import com.sparcleads.atracker.core.model.FbPageChoice
import com.sparcleads.atracker.core.model.latinDigits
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
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject

// Settings → Facebook leads (§2.36, D325): connect a Page, choose its forms, and which question goes where.

@Composable
fun FacebookLeadsScreen(repo: LeadRepository, zone: ZoneId, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val context = LocalContext.current
    var data by remember { mutableStateOf<FacebookLeads?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var reload by remember { mutableIntStateOf(0) }
    // the browser is opened over the app, so this has to survive the app being closed behind it
    var asking by rememberSaveable { mutableStateOf(false) }
    var code by rememberSaveable { mutableStateOf("") }
    var choices by remember { mutableStateOf<List<FbPageChoice>?>(null) }
    var form by remember { mutableStateOf<FbForm?>(null) }
    var removing by remember { mutableStateOf<FbPage?>(null) }
    val scope = rememberCoroutineScope()
    val wrong = stringResource(S.string.fb_code_wrong)
    val noBrowser = stringResource(S.string.fb_no_browser)
    LaunchedEffect(reload) {
        repo.facebookLeads().onSuccess { data = it }.onFailure { error = it.message }
        // Facebook answers in a few seconds: look again while a Page is being set up
        var left = LOOKS
        while (left-- > 0 && data?.pages?.any { it.state == "working" || it.state == "removing" } == true) {
            delay(LOOK_MS)
            repo.facebookLeads().onSuccess { data = it }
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
    fun start() = act {
        repo.facebookConnectUrl().map { url ->
            code = ""
            choices = null
            asking = true
            runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }.onFailure { error = noBrowser }
            Unit
        }
    }
    AtScreen(stringResource(S.string.fb_title), onBack = onBack, subtitle = stringResource(S.string.fb_sub)) {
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
            if (asking) {
                CapText(stringResource(S.string.fb_code_title))
                Text(stringResource(S.string.fb_code_hint), style = At.type.bodySmall, color = At.colors.textMuted)
                OutlinedTextField(
                    code,
                    { v -> code = v.latinDigits().filter { it.isDigit() }.take(CODE) },
                    label = { Text(stringResource(S.string.fb_code)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    modifier = Modifier.fillMaxWidth()
                )
                val list = choices
                if (list == null) {
                    AtButton(
                        stringResource(S.string.fb_code_go),
                        {
                            act {
                                repo.facebookCode(code).map { found ->
                                    choices = found
                                    if (found == null) error = wrong
                                }
                            }
                        },
                        Modifier.fillMaxWidth(),
                        enabled = !busy && code.length == CODE
                    )
                } else {
                    FbPageChoices(list) { page ->
                        act {
                            repo.facebookPageConnect(code, page).onSuccess {
                                asking = false
                                choices = null
                            }
                        }
                    }
                }
            }
            if (d.pages.isEmpty() && !asking) Banner(stringResource(S.string.fb_none), At.colors.info, icon = AtIcons.Info)
            d.pages.forEach { p ->
                FbPageCard(p, zone, onForm = { form = it })
                if (p.state != "removing") {
                    FbPageButtons(!busy, onMissed = { act { repo.facebookPageDo(p.id, "missed") } }, onRemove = { removing = p })
                }
            }
            AtButton(
                stringResource(if (d.pages.isEmpty()) S.string.fb_connect else S.string.fb_connect_again),
                ::start,
                Modifier.fillMaxWidth(),
                kind = if (d.pages.isEmpty() && !asking) ButtonKind.Primary else ButtonKind.Outline,
                icon = AtIcons.Link,
                enabled = !busy
            )
            Text(stringResource(S.string.fb_connect_hint), style = At.type.bodySmall, color = At.colors.textMuted)
        }
    }
    form?.let { f ->
        val d = data ?: return@let
        FbFormSheet(f, d, onDismiss = { form = null }) { row ->
            form = null
            act { repo.facebookFormSave(f.id, row) }
        }
    }
    removing?.let { p ->
        AtSheet(
            stringResource(S.string.fb_remove_title, p.name),
            onDismiss = { removing = null },
            buttons = {
                AtButton(
                    stringResource(S.string.fb_remove),
                    {
                        removing = null
                        act { repo.facebookPageDo(p.id, "remove") }
                    },
                    Modifier.fillMaxWidth(),
                    kind = ButtonKind.Danger
                )
            }
        ) {
            Text(stringResource(S.string.fb_remove_hint), style = At.type.body, color = At.colors.text)
        }
    }
}

private const val CODE = 6
private const val LOOKS = 6
private const val LOOK_MS = 4000L

@Composable
internal fun FbPageChoices(list: List<FbPageChoice>, onPick: (String) -> Unit) {
    CapText(stringResource(S.string.fb_pick))
    RowGroup(
        rows = list.map<_, @Composable () -> Unit> { p ->
            {
                ListLine(
                    title = p.name,
                    sub = if (p.taken) stringResource(S.string.fb_taken) else null,
                    onClick = if (p.taken) null else ({ onPick(p.id) })
                )
            }
        }
    )
}

@Composable
internal fun FbPageCard(p: FbPage, zone: ZoneId, onForm: (FbForm) -> Unit) {
    val c = At.colors
    if (p.state == "broken") Banner(stringResource(S.string.fb_broken) + "\n" + p.error.orEmpty(), c.danger, icon = AtIcons.TriangleAlert)
    val head: @Composable () -> Unit = {
        ListLine(
            title = p.name,
            sub = listOfNotNull(
                LeadTime.dayTime(p.lastLeadAt, zone)?.let { stringResource(S.string.fb_last, it) } ?: stringResource(S.string.fb_no_lead),
                if (p.failed > 0) stringResource(S.string.fb_failed, p.failed) else null
            ).joinToString(" · ")
        ) {
            when (p.state) {
                "ready" -> Pill(stringResource(S.string.fb_ready), c.ok)
                "broken" -> Pill(stringResource(S.string.fb_stopped), c.danger)
                "removing" -> Pill(stringResource(S.string.fb_removing), c.neutral)
                else -> Pill(stringResource(S.string.fb_working), c.warn)
            }
        }
    }
    RowGroup(
        rows = listOf(head) + p.forms.map<_, @Composable () -> Unit> { f ->
            {
                ListLine(title = f.name, sub = stringResource(S.string.fb_week, f.leads7d), onClick = { onForm(f) }) {
                    Pill(stringResource(if (f.on) S.string.fb_form_on else S.string.fb_form_off), if (f.on) c.ok else c.neutral)
                }
            }
        }
    )
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun FbPageButtons(enabled: Boolean, onMissed: () -> Unit, onRemove: () -> Unit) {
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        AtButton(stringResource(S.string.fb_missed), onMissed, kind = ButtonKind.Tonal, enabled = enabled, compact = true)
        AtButton(stringResource(S.string.fb_remove), onRemove, kind = ButtonKind.Outline, enabled = enabled, compact = true)
    }
}

@Composable
private fun FbFormSheet(f: FbForm, d: FacebookLeads, onDismiss: () -> Unit, onSave: (JsonObject) -> Unit) {
    var on by remember(f) { mutableStateOf(f.on) }
    var course by remember(f) { mutableStateOf(f.courseId) }
    var campaign by remember(f) { mutableStateOf(f.campaignId) }
    val map = remember(f) { mutableStateMapOf<String, String>().apply { putAll(f.map) } }
    AtSheet(
        f.name,
        onDismiss = onDismiss,
        buttons = {
            AtButton(
                stringResource(S.string.common_save),
                {
                    onSave(
                        buildJsonObject {
                            put("on", on)
                            put("course_id", course)
                            put("campaign_id", campaign)
                            putJsonObject("map") { map.forEach { (k, v) -> put(k, v) } }
                        }
                    )
                },
                Modifier.fillMaxWidth(),
                icon = AtIcons.Save
            )
        }
    ) {
        Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(AtSpace.gap)) {
            RowGroup(rows = listOf { SwitchLine(stringResource(S.string.fb_take), stringResource(S.string.fb_take_hint), on) { on = it } })
            FbFormBody(f.copy(map = map.toMap()), onField = { key, field -> map[key] = field })
            OptionPick(stringResource(S.string.fb_course), stringResource(S.string.fb_course_none), d.courses, course) { course = it }
            OptionPick(stringResource(S.string.fb_campaign), stringResource(S.string.fb_campaign_ad), d.campaigns, campaign) {
                campaign = it
            }
        }
    }
}

/** The questions of a form, each with the lead field its answer goes to. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun FbFormBody(f: FbForm, onField: (String, String) -> Unit) {
    if (f.questions.isEmpty()) return
    CapText(stringResource(S.string.fb_questions))
    f.questions.forEach { q ->
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(q.label ?: q.key, style = At.type.body, color = At.colors.text)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                FbForm.FIELDS.forEach { x ->
                    FilterPill(stringResource(fbField(x)), selected = f.fieldOf(q) == x, onClick = { onField(q.key, x) })
                }
            }
        }
    }
}

internal fun fbField(key: String): Int = when (key) {
    "name" -> S.string.fb_f_name
    "phone" -> S.string.fb_f_phone
    "alt_phone" -> S.string.fb_f_alt_phone
    "email" -> S.string.fb_f_email
    "area" -> S.string.fb_f_area
    "guardian_name" -> S.string.fb_f_guardian
    "guardian_phone" -> S.string.fb_f_guardian_phone
    "skip" -> S.string.fb_f_skip
    else -> S.string.fb_f_note
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun OptionPick(title: String, none: String, options: List<FbOption>, picked: String?, onPick: (String?) -> Unit) {
    CapText(title)
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        FilterPill(none, selected = picked == null, onClick = { onPick(null) })
        options.forEach { o -> FilterPill(o.name, selected = picked == o.id, onClick = { onPick(o.id) }) }
    }
}
