package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.AlertDialog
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
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.AiCredit
import com.sparcleads.atracker.core.model.CreditOverview
import com.sparcleads.atracker.core.model.CreditText
import com.sparcleads.atracker.core.model.RoleChoice
import com.sparcleads.atracker.core.model.ShareText
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.RowGroup
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * The AI part of a student's contribution page (§7.1 6.3): what decided the admission, how sure the AI is,
 * the other AI's split in compare mode, and "work out again with AI" for admins. Shown only when the AI
 * module is on for this institution; [onChanged] reloads the shares once the AI has answered.
 */
@Composable
internal fun AiCreditPart(repo: LeadRepository, leadId: String, onChanged: () -> Unit) {
    var data by remember { mutableStateOf<AiCredit?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var poll by remember { mutableIntStateOf(0) }
    var confirm by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(leadId, poll) {
        repo.aiCreditGet(leadId).onSuccess { next ->
            val was = data
            data = next
            if (was != null && was.queued && !next.queued) onChanged()
        }
        val now = data
        if (now != null && now.queued && poll < 40) {
            delay(5000)
            poll++
        }
    }
    val d = data ?: return
    if (!d.ready && d.status == "none") return
    val c = At.colors
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("✨ " + stringResource(S.string.credit_title), style = At.type.name, color = c.text)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            when {
                d.queued -> Text(stringResource(S.string.credit_working), style = At.type.bodySmall, color = c.textMuted)
                d.status == "failed" -> Text(
                    stringResource(S.string.credit_failed) + (d.error?.let { " $it" } ?: ""),
                    style = At.type.bodySmall,
                    color = c.danger.fg,
                    maxLines = 3
                )
                d.status == "none" -> Text(stringResource(S.string.credit_none), style = At.type.bodySmall, color = c.textMuted)
            }
            if (d.status == "done") {
                d.decisive?.takeIf { it.isNotBlank() }?.let {
                    Text(stringResource(S.string.credit_decisive), style = At.type.label, color = c.textMuted)
                    Text(it, style = At.type.body, color = c.text)
                }
                d.confidence?.let { conf ->
                    val label = when (conf) {
                        "high" -> S.string.credit_conf_high
                        "low" -> S.string.credit_conf_low
                        else -> S.string.credit_conf_medium
                    }
                    Text(
                        "${CreditText.confidenceIcon(conf)}  " + stringResource(label),
                        style = At.type.bodySmall,
                        color = c.textMuted
                    )
                }
                if (d.manual) Text(stringResource(S.string.credit_manual_kept), style = At.type.bodySmall, color = c.textMuted)
                d.sideNote?.let { Text(it, style = At.type.bodySmall, color = c.textMuted) }
                // compare mode: the other AI's split, for a second opinion
                val others = d.answers.filter { it.provider != d.provider }
                others.forEach { a ->
                    Text(
                        stringResource(S.string.credit_other_ai, if (a.provider == "gemini") "Gemini" else "Claude"),
                        style = At.type.label,
                        color = c.textMuted
                    )
                    a.shares.forEach { s ->
                        Row {
                            Text(s.name, style = At.type.bodySmall, modifier = Modifier.weight(1f))
                            Text(ShareText.pct(s.share / 100.0), style = At.type.bodySmall)
                        }
                    }
                }
            }
            if (d.canRedo && !d.queued) {
                TextButton(onClick = { confirm = true }) { Text(stringResource(S.string.credit_redo)) }
            }
        }
    }
    if (confirm) {
        AlertDialog(
            onDismissRequest = { confirm = false },
            text = { Text(stringResource(if (d.manual) S.string.credit_redo_warn_manual else S.string.credit_redo_warn)) },
            confirmButton = {
                TextButton(onClick = {
                    confirm = false
                    error = null
                    scope.launch {
                        repo.aiCreditRedo(leadId).onSuccess {
                            data = it
                            onChanged()
                            poll++
                        }.onFailure { error = it.message }
                    }
                }) { Text(stringResource(S.string.credit_redo)) }
            },
            dismissButton = { TextButton(onClick = { confirm = false }) { Text(stringResource(S.string.common_close)) } }
        )
    }
}

/** Settings → AI → ✨ Admission credit (§7.1 6.5): the `ai_credit` setting, numbers and "work out past admissions". */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun CreditSettingsSection(repo: LeadRepository) {
    var cfg by remember { mutableStateOf<JsonObject?>(null) }
    var version by remember { mutableIntStateOf(0) }
    var dirty by remember { mutableStateOf(false) }
    var info by remember { mutableStateOf<CreditOverview?>(null) }
    var roles by remember { mutableStateOf<List<RoleChoice>>(emptyList()) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var confirmAll by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(reload) {
        repo.aiCreditOverview().onSuccess { info = it }
        if (cfg == null || !dirty) {
            repo.settings().onSuccess { all ->
                val (v, ver) = all["ai_credit"] ?: (JsonObject(emptyMap()) to 0)
                cfg = v
                version = ver
                dirty = false
            }
        }
        if (roles.isEmpty()) repo.roleChoices().onSuccess { roles = it }
    }
    val a = cfg ?: return
    val n = info
    val c = At.colors
    fun prim(o: JsonObject, k: String) = (o[k] as? JsonPrimitive)?.content
    fun bool(o: JsonObject, k: String, def: Boolean) = prim(o, k)?.toBooleanStrictOrNull() ?: def
    fun int(o: JsonObject, k: String, def: Int) = prim(o, k)?.toIntOrNull() ?: def
    fun obj(k: String) = a[k] as? JsonObject ?: JsonObject(emptyMap())
    fun edit(k: String, v: JsonElement) {
        cfg = JsonObject(a + (k to v))
        dirty = true
    }
    fun editIn(parent: String, k: String, v: JsonElement) = edit(parent, JsonObject(obj(parent) + (k to v)))
    fun act(block: suspend () -> Result<*>) {
        error = null
        scope.launch { block().onSuccess { reload++ }.onFailure { error = it.message } }
    }

    CapText(stringResource(S.string.credit_settings))
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            RowGroup(
                rows = listOf(
                    {
                        ListLine(stringResource(S.string.credit_on), stringResource(S.string.credit_on_d)) {
                            Switch(checked = bool(a, "enabled", true), onCheckedChange = { edit("enabled", JsonPrimitive(it)) })
                        }
                    }
                )
            )
            Text(stringResource(S.string.chance_mode), style = At.type.name, color = c.text)
            val mode = prim(a, "mode") ?: "claude"
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(
                    "claude" to S.string.chance_mode_claude,
                    "gemini" to S.string.chance_mode_gemini,
                    "gemini_then_claude" to S.string.chance_mode_fallback,
                    "compare" to S.string.chance_mode_compare
                ).forEach { (k, label) -> FilterPill(stringResource(label), mode == k, { edit("mode", JsonPrimitive(k)) }) }
            }
            if (mode != "gemini") {
                Text(stringResource(S.string.chance_model), style = At.type.name, color = c.text)
                val model = prim(a, "model") ?: "claude-sonnet-5-5"
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    FilterPill(stringResource(S.string.chance_model_sonnet), model == "claude-sonnet-5-5", {
                        edit("model", JsonPrimitive("claude-sonnet-5-5"))
                    })
                    FilterPill(stringResource(S.string.chance_model_haiku), model == "claude-haiku-5-5", {
                        edit("model", JsonPrimitive("claude-haiku-5-5"))
                    })
                }
            }
            Text(stringResource(S.string.chance_window), style = At.type.name, color = c.text)
            val win = int(a, "window_days", 180)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(60, 90, 180, 365).forEach { d ->
                    FilterPill(stringResource(S.string.chance_days, d.toString()), win == d, { edit("window_days", JsonPrimitive(d)) })
                }
            }

            // who sees the shares besides admins and people who see every lead
            val view = obj("view")
            val viewRoles = (view["roles"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.content } ?: emptyList()
            RowGroup(
                rows = listOf(
                    {
                        ListLine(stringResource(S.string.credit_view_all), stringResource(S.string.credit_view_d)) {
                            Switch(checked = bool(view, "all", false), onCheckedChange = { editIn("view", "all", JsonPrimitive(it)) })
                        }
                    }
                )
            )
            if (!bool(view, "all", false)) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    roles.forEach { r ->
                        val picked = r.key in viewRoles
                        FilterPill(localName(r.name, r.nameBn), picked, {
                            val next = if (picked) viewRoles - r.key else viewRoles + r.key
                            editIn("view", "roles", JsonArray(next.map { JsonPrimitive(it) }))
                        })
                    }
                }
            }
            var guidance by remember(a) { mutableStateOf(prim(a, "guidance").orEmpty()) }
            OutlinedTextField(
                value = guidance,
                onValueChange = {
                    guidance = it.take(2000)
                    edit("guidance", JsonPrimitive(guidance))
                },
                label = { Text(stringResource(S.string.credit_guidance)) },
                minLines = 3,
                modifier = Modifier.fillMaxWidth()
            )
            Button(
                onClick = {
                    act({
                        repo.setSetting("ai_credit", JsonObject(a), version).onSuccess {
                            version += 1
                            dirty = false
                        }
                    })
                },
                enabled = dirty,
                modifier = Modifier.fillMaxWidth()
            ) { Text(stringResource(S.string.common_save)) }

            if (n != null) {
                Text(
                    stringResource(
                        S.string.credit_stats,
                        n.done.toString(),
                        n.pending.toString(),
                        n.manual.toString(),
                        n.failed.toString()
                    ),
                    style = At.type.bodySmall,
                    color = c.textMuted
                )
                n.lastError?.let { Text(it, style = At.type.bodySmall, color = c.danger.fg, maxLines = 2) }
                if (!n.budgetOk) Text(stringResource(S.string.ai_budget_over), style = At.type.bodySmall, color = c.danger.fg)
                if (n.ready && n.notQueued > 0) {
                    OutlinedButton(onClick = { confirmAll = true }) {
                        Text(stringResource(S.string.credit_queue_all, n.notQueued.toString()))
                    }
                }
            }
        }
    }
    if (confirmAll) {
        AlertDialog(
            onDismissRequest = { confirmAll = false },
            text = { Text(stringResource(S.string.credit_queue_all_warn)) },
            confirmButton = {
                TextButton(onClick = {
                    confirmAll = false
                    act({ repo.aiCreditQueueAll() })
                }) { Text(stringResource(S.string.credit_queue_go)) }
            },
            dismissButton = { TextButton(onClick = { confirmAll = false }) { Text(stringResource(S.string.common_close)) } }
        )
    }
}
