package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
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
import com.sparcleads.atracker.core.model.ChanceCounts
import com.sparcleads.atracker.core.model.ChanceLevels
import com.sparcleads.atracker.core.model.RoleChoice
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
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Settings → AI → 🔮 Chance of admission (§7.1 6.5 item 4): the `ai_chance` setting, numbers, groups and Stop. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun ChanceSettingsSection(repo: LeadRepository) {
    var cfg by remember { mutableStateOf<JsonObject?>(null) }
    var version by remember { mutableIntStateOf(0) }
    var dirty by remember { mutableStateOf(false) }
    var counts by remember { mutableStateOf<ChanceCounts?>(null) }
    var roles by remember { mutableStateOf<List<RoleChoice>>(emptyList()) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var confirmToday by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(reload) {
        repo.aiChanceCounts().onSuccess { counts = it }
        if (cfg == null || !dirty) {
            repo.settings().onSuccess { all ->
                val (v, ver) = all["ai_chance"] ?: (JsonObject(emptyMap()) to 0)
                cfg = v
                version = ver
                dirty = false
            }
        }
        if (roles.isEmpty()) repo.roleChoices().onSuccess { roles = it }
    }
    val a = cfg ?: return
    val n = counts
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

    CapText(stringResource(S.string.chance_settings))
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            val enabled = bool(a, "enabled", true)
            RowGroup(
                rows = listOf(
                    {
                        ListLine(stringResource(S.string.chance_on), stringResource(S.string.chance_on_d)) {
                            Switch(checked = enabled, onCheckedChange = { edit("enabled", JsonPrimitive(it)) })
                        }
                    },
                    {
                        ListLine(stringResource(S.string.chance_auto), stringResource(S.string.chance_auto_d)) {
                            Switch(checked = bool(a, "auto", true), onCheckedChange = { edit("auto", JsonPrimitive(it)) })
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

            // the daily run
            val run = obj("daily_run")
            RowGroup(
                rows = listOf(
                    {
                        ListLine(stringResource(S.string.chance_daily), stringResource(S.string.chance_daily_d)) {
                            Switch(checked = bool(run, "on", true), onCheckedChange = { editIn("daily_run", "on", JsonPrimitive(it)) })
                        }
                    }
                )
            )
            if (bool(run, "on", true)) {
                val hour = int(run, "hour", 7)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf(6, 7, 8, 9, 10, 12, 14, 17, 20).forEach { h ->
                        FilterPill(hourLabel(h), hour == h, { editIn("daily_run", "hour", JsonPrimitive(h)) })
                    }
                }
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    FilterPill(stringResource(S.string.chance_g_changed), bool(run, "changed", true), {
                        editIn("daily_run", "changed", JsonPrimitive(!bool(run, "changed", true)))
                    })
                    FilterPill(stringResource(S.string.chance_g_never), bool(run, "never", false), {
                        editIn("daily_run", "never", JsonPrimitive(!bool(run, "never", false)))
                    })
                    val od = int(run, "older_days", 15)
                    FilterPill(stringResource(S.string.chance_g_older, od.toString()), bool(run, "older", false), {
                        editIn("daily_run", "older", JsonPrimitive(!bool(run, "older", false)))
                    })
                }
                if (bool(run, "older", false)) {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        listOf(7, 15, 30).forEach { d ->
                            FilterPill(stringResource(S.string.chance_days, d.toString()), int(run, "older_days", 15) == d, {
                                editIn("daily_run", "older_days", JsonPrimitive(d))
                            })
                        }
                    }
                }
            }
            Text(stringResource(S.string.chance_limit), style = At.type.name, color = c.text)
            val limit = int(a, "daily_auto_limit", 100)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(50, 100, 300, 500, 1000).forEach { l ->
                    val cost = ChanceLevels.cost(l, n?.avgCost ?: 0.03)
                    FilterPill(if (cost.isEmpty()) "$l" else "$l · $cost", limit == l, { edit("daily_auto_limit", JsonPrimitive(l)) })
                }
            }
            Text(stringResource(S.string.chance_window), style = At.type.name, color = c.text)
            val win = int(a, "window_days", 180)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(60, 90, 180, 365).forEach { d ->
                    FilterPill(stringResource(S.string.chance_days, d.toString()), win == d, { edit("window_days", JsonPrimitive(d)) })
                }
            }

            // who sees the chance
            val view = obj("view")
            val viewRoles = (view["roles"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.content } ?: emptyList()
            RowGroup(
                rows = listOf(
                    {
                        ListLine(stringResource(S.string.chance_view_all), stringResource(S.string.chance_view_d)) {
                            Switch(checked = bool(view, "all", true), onCheckedChange = { editIn("view", "all", JsonPrimitive(it)) })
                        }
                    }
                )
            )
            if (!bool(view, "all", true)) {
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
                label = { Text(stringResource(S.string.chance_guidance)) },
                minLines = 3,
                modifier = Modifier.fillMaxWidth()
            )
            Button(
                onClick = {
                    act({
                        repo.setSetting("ai_chance", JsonObject(a), version).onSuccess {
                            version += 1
                            dirty = false
                        }
                    })
                },
                enabled = dirty,
                modifier = Modifier.fillMaxWidth()
            ) { Text(stringResource(S.string.common_save)) }

            // numbers and groups
            if (n != null) {
                Text(
                    stringResource(
                        S.string.chance_stats,
                        n.done.toString(),
                        (n.waiting + n.working).toString(),
                        n.doneToday.toString(),
                        n.failed.toString()
                    ),
                    style = At.type.bodySmall,
                    color = c.textMuted
                )
                n.lastError?.let { Text(it, style = At.type.bodySmall, color = c.danger.fg, maxLines = 2) }
                if (!n.budgetOk) Text(stringResource(S.string.ai_budget_over), style = At.type.bodySmall, color = c.danger.fg)
                if (n.accuracy.isNotEmpty()) {
                    Text(
                        stringResource(S.string.chance_accuracy) + " " + listOf("hot", "warm", "cold").mapNotNull { l ->
                            n.accuracy[l]?.let { "${ChanceLevels.icon(l)} ${it.admitted}/${it.admitted + it.lost}" }
                        }.joinToString("  "),
                        style = At.type.bodySmall,
                        color = c.textMuted
                    )
                }
                if (n.ready) {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        listOf(
                            Triple("never", S.string.chance_q_never, n.never),
                            Triple("changed", S.string.chance_q_changed, n.changed),
                            Triple("older", S.string.chance_q_older, n.older)
                        ).forEach { (kind, label, count) ->
                            val cost = ChanceLevels.cost(count, n.avgCost)
                            OutlinedButton(onClick = {
                                act({ repo.aiChanceQueue(kind, now = false) })
                            }, enabled = count > 0) {
                                Text(stringResource(label, count.toString()) + if (cost.isEmpty() || count == 0) "" else " · $cost")
                            }
                        }
                        OutlinedButton(onClick = { confirmToday = true }, enabled = n.today > 0) {
                            Text(stringResource(S.string.chance_q_today, n.today.toString()))
                        }
                        if (n.waiting > 0) {
                            TextButton(onClick = { act({ repo.aiChanceStop() }) }) { Text(stringResource(S.string.chance_stop)) }
                        }
                    }
                }
            }
        }
    }
    if (confirmToday) {
        AlertDialog(
            onDismissRequest = { confirmToday = false },
            text = { Text(stringResource(S.string.chance_q_today_warn)) },
            confirmButton = {
                TextButton(onClick = {
                    confirmToday = false
                    act({ repo.aiChanceQueue("today", now = false) })
                }) { Text(stringResource(S.string.chance_check_anyway)) }
            },
            dismissButton = { TextButton(onClick = { confirmToday = false }) { Text(stringResource(S.string.common_close)) } }
        )
    }
}

private fun hourLabel(h: Int): String = when {
    h == 12 -> "12 pm"
    h > 12 -> "${h - 12} pm"
    else -> "$h am"
}
