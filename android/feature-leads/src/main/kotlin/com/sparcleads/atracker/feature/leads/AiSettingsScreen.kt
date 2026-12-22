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
import androidx.compose.foundation.rememberScrollState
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
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.AiAdmin
import com.sparcleads.atracker.core.model.AiKeys
import com.sparcleads.atracker.core.model.AiProvider
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Tone
import java.time.ZoneId
import java.util.Locale
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * Settings → AI (§7.1): each institution brings its own Claude and (optional, free) Gemini key.
 * The key is sent once and never shown again, only its hint; a test runs in the background.
 * Also the provider switches, the Gemini model and the monthly Claude budget.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun AiSettingsScreen(repo: LeadRepository, onBack: () -> Unit) {
    var data by remember { mutableStateOf<AiAdmin?>(null) }
    var cfg by remember { mutableStateOf<JsonObject?>(null) }
    var version by remember { mutableIntStateOf(0) }
    var dirty by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var confirm by remember { mutableStateOf<Pair<String, suspend () -> Result<Unit>>?>(null) }
    val scope = rememberCoroutineScope()
    BackHandler(onBack = onBack)
    LaunchedEffect(reload) {
        repo.aiGet().onSuccess { data = it }.onFailure { error = it.message }
        if (cfg == null || !dirty) {
            repo.settings().onSuccess { all ->
                val (v, ver) = all["ai"] ?: (JsonObject(emptyMap()) to 0)
                cfg = v
                version = ver
                dirty = false
            }
        }
    }
    // While a key test is waiting or running, look again every few seconds.
    val testing = data?.let { it.claude.testing || it.gemini.testing } == true
    LaunchedEffect(testing, reload) {
        if (testing) {
            delay(4000)
            reload++
        }
    }
    fun act(block: suspend () -> Result<*>) {
        error = null
        scope.launch { block().onSuccess { reload++ }.onFailure { error = it.message } }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.ai_title), onBack = onBack)
        val d = data
        val a = cfg
        if (d == null || a == null) {
            error?.let { Banner(it, c.danger, Modifier.padding(16.dp), icon = AtIcons.TriangleAlert) }
                ?: Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Column
        }
        val providers = a["providers"] as? JsonObject ?: JsonObject(emptyMap())
        fun prov(p: String) = providers[p] as? JsonObject ?: JsonObject(emptyMap())
        fun on(p: String) = (prov(p)["on"] as? JsonPrimitive)?.content?.toBooleanStrictOrNull() ?: (p == "claude")
        fun editProv(p: String, k: String, v: JsonPrimitive) {
            cfg = JsonObject(a + ("providers" to JsonObject(providers + (p to JsonObject(prov(p) + (k to v))))))
            dirty = true
        }
        val budget = (a["monthly_budget"] as? JsonPrimitive)?.content?.toDoubleOrNull()?.toInt() ?: 80
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            if (!d.moduleOn) Banner(stringResource(S.string.ai_module_off), c.warn, icon = AtIcons.Info)
            if (!d.worker) Banner(stringResource(S.string.ai_no_worker), c.danger, icon = AtIcons.TriangleAlert)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            Text(stringResource(S.string.ai_intro), style = At.type.bodySmall, color = c.textMuted)

            val platform = d.platform.available && (a["use_platform"] as? JsonPrimitive)?.content == "true"
            PlatformServiceCard(sms = false, p = d.platform, on = platform) {
                cfg = JsonObject(a + ("use_platform" to JsonPrimitive(it)))
                dirty = true
            }
            // with the platform's AI there is no own key and no dollar budget
            if (!platform) {
                ProviderCard(
                    provider = "claude",
                    name = stringResource(S.string.ai_claude),
                    about = stringResource(S.string.ai_claude_d),
                    p = d.claude,
                    on = on("claude"),
                    onSwitch = { editProv("claude", "on", JsonPrimitive(it)) },
                    onSaveKey = { key -> act { repo.aiKeySet("claude", key) } },
                    onTest = { act { repo.aiKeyTest("claude") } },
                    onRemove = { confirm = it to { repo.aiKeyRemove("claude") } }
                )
                ProviderCard(
                    provider = "gemini",
                    name = stringResource(S.string.ai_gemini),
                    about = stringResource(S.string.ai_gemini_d),
                    p = d.gemini,
                    on = on("gemini"),
                    onSwitch = { editProv("gemini", "on", JsonPrimitive(it)) },
                    onSaveKey = { key -> act { repo.aiKeySet("gemini", key) } },
                    onTest = { act { repo.aiKeyTest("gemini") } },
                    onRemove = { confirm = it to { repo.aiKeyRemove("gemini") } }
                ) {
                    if (d.gemini.models.isNotEmpty()) {
                        val chosen = (prov("gemini")["model"] as? JsonPrimitive)?.content.orEmpty()
                        CapText(stringResource(S.string.ai_gemini_model))
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            FilterPill(stringResource(S.string.ai_model_auto), selected = chosen.isEmpty(), onClick = {
                                editProv("gemini", "model", JsonPrimitive(""))
                            })
                            d.gemini.models.forEach { m ->
                                FilterPill(m, selected = chosen == m, onClick = { editProv("gemini", "model", JsonPrimitive(m)) })
                            }
                        }
                        d.gemini.model?.let {
                            Text(stringResource(S.string.ai_model_in_use, it), style = At.type.bodySmall, color = c.textMuted)
                        }
                    }
                    Text(stringResource(S.string.ai_gemini_data), style = At.type.bodySmall, color = c.warn.fg)
                }

                CapText(stringResource(S.string.ai_budget))
                Text(
                    stringResource(S.string.ai_budget_d),
                    style = At.type.bodySmall,
                    color = c.textMuted
                )
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    AiKeys.budgets.forEach { b ->
                        FilterPill(
                            if (b == 0) stringResource(S.string.ai_no_limit) else "$$b",
                            selected = budget == b,
                            onClick = {
                                cfg = JsonObject(a + ("monthly_budget" to JsonPrimitive(b)))
                                dirty = true
                            }
                        )
                    }
                }
                Text(
                    if (d.budget > 0) {
                        stringResource(S.string.ai_spent_of, money(d.monthSpent), money(d.budget))
                    } else {
                        stringResource(S.string.ai_spent, money(d.monthSpent))
                    },
                    style = At.type.body,
                    color = if (d.budgetOk) c.text else c.danger.fg
                )
                if (!d.budgetOk) Banner(stringResource(S.string.ai_budget_over), c.danger, icon = AtIcons.TriangleAlert)
            }
            Button(
                onClick = {
                    act {
                        repo.setSetting("ai", JsonObject(a), version).onSuccess {
                            version += 1
                            dirty = false
                        }
                    }
                },
                enabled = dirty,
                modifier = Modifier.fillMaxWidth()
            ) { Text(stringResource(S.string.common_save)) }
            ChanceSettingsSection(repo)
            CreditSettingsSection(repo)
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
                }) { Text(stringResource(S.string.ai_remove)) }
            },
            dismissButton = { TextButton(onClick = { confirm = null }) { Text(stringResource(S.string.common_close)) } }
        )
    }
}

/** Dollars with cents, e.g. $1.30. */
internal fun money(v: Double): String = "$" + String.format(Locale.ENGLISH, "%.2f", v)

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ProviderCard(
    provider: String,
    name: String,
    about: String,
    p: AiProvider,
    on: Boolean,
    onSwitch: (Boolean) -> Unit,
    onSaveKey: (String) -> Unit,
    onTest: () -> Unit,
    onRemove: (String) -> Unit,
    extra: @Composable () -> Unit = {}
) {
    val c = At.colors
    var editing by remember(p.keySet) { mutableStateOf(!p.keySet) }
    var key by remember { mutableStateOf("") }
    val zone = remember { ZoneId.systemDefault() }
    val removeQ = stringResource(S.string.ai_remove_q, name)
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            RowGroup(
                rows = listOf(
                    { ListLine(title = name, sub = about) { Switch(checked = on, onCheckedChange = onSwitch) } }
                )
            )
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                val (label, tone) = stateLabel(p)
                Pill(label, tone)
                if (p.keySet) Text(p.keyHint ?: "…", style = At.type.bodySmall, color = c.textMuted)
            }
            p.lastOkAt?.let {
                Text(stringResource(S.string.ai_last_ok, LeadTime.dayTime(it, zone) ?: it), style = At.type.bodySmall, color = c.textMuted)
            }
            val problem = p.lastProblem
            if (problem != null && p.state != "ready") {
                Text(problemText(problem), style = At.type.bodySmall, color = c.danger.fg)
                p.lastError?.let { Text(it, style = At.type.bodySmall, color = c.textFaint, maxLines = 3) }
            }
            if (editing) {
                val looksRight = AiKeys.looksRight(provider, key)
                OutlinedTextField(
                    value = key,
                    onValueChange = { key = it.trim() },
                    label = { Text(stringResource(if (provider == "claude") S.string.ai_key_claude else S.string.ai_key_gemini)) },
                    singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
                    isError = key.isNotEmpty() && !looksRight,
                    modifier = Modifier.fillMaxWidth()
                )
                if (key.isNotEmpty() && !looksRight) {
                    Text(stringResource(S.string.ai_key_shape), style = At.type.bodySmall, color = c.danger.fg)
                }
                Text(stringResource(S.string.ai_key_note), style = At.type.bodySmall, color = c.textMuted)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Button(onClick = {
                        onSaveKey(key)
                        key = ""
                    }, enabled = looksRight) { Text(stringResource(S.string.ai_save_key)) }
                    if (p.keySet) TextButton(onClick = { editing = false }) { Text(stringResource(S.string.common_close)) }
                }
            } else {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    OutlinedButton(onClick = onTest, enabled = !p.testing) { Text(stringResource(S.string.ai_test)) }
                    OutlinedButton(onClick = { editing = true }) { Text(stringResource(S.string.ai_change_key)) }
                    TextButton(onClick = { onRemove(removeQ) }) { Text(stringResource(S.string.ai_remove)) }
                }
            }
            extra()
            if (p.month.runs > 0 || p.today > 0) {
                Text(
                    stringResource(S.string.ai_month_use, p.month.runs.toString(), p.today.toString(), money(p.month.cost)),
                    style = At.type.bodySmall,
                    color = c.textMuted
                )
            }
        }
    }
}

@Composable
private fun stateLabel(p: AiProvider): Pair<String, Tone> {
    val c = At.colors
    if (p.testing) return stringResource(S.string.ai_testing) to c.info
    return when (p.state) {
        "ready" -> stringResource(S.string.ai_state_ready) to c.ok
        "module_off" -> stringResource(S.string.ai_state_module_off) to c.neutral
        "off" -> stringResource(S.string.ai_state_off) to c.neutral
        "no_key" -> stringResource(S.string.ai_state_no_key) to c.warn
        "refused" -> stringResource(S.string.ai_state_refused) to c.danger
        "no_credit" -> stringResource(S.string.ai_state_no_credit) to c.danger
        "credit_used" -> stringResource(S.string.ai_state_no_credit) to c.danger
        "resting" -> stringResource(S.string.ai_state_resting) to c.warn
        "no_model" -> stringResource(S.string.ai_state_no_model) to c.warn
        else -> p.state to c.neutral
    }
}

@Composable
private fun problemText(problem: String): String = stringResource(
    when (problem) {
        "key_refused" -> S.string.ai_p_key_refused
        "no_credit" -> S.string.ai_p_no_credit
        "busy" -> S.string.ai_p_busy
        "quota" -> S.string.ai_p_quota
        else -> S.string.ai_p_error
    }
)
