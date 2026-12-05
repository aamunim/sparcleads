package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.SupRuleStat
import com.sparcleads.atracker.core.model.SupText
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
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Settings → Supervisor (§7.3 7.9): working hours, brief and day-end, AI parts, the golden score and each rule. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SupervisorSettingsScreen(repo: LeadRepository, onBack: () -> Unit) {
    var cfg by remember { mutableStateOf<JsonObject?>(null) }
    var version by remember { mutableIntStateOf(0) }
    var dirty by remember { mutableStateOf(false) }
    var saved by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var note by remember { mutableStateOf<String?>(null) }
    var stats by remember { mutableStateOf<List<SupRuleStat>>(emptyList()) }
    val scope = rememberCoroutineScope()
    BackHandler(onBack = onBack)
    LaunchedEffect(Unit) {
        // the clamped value shows every field; the stored one gives the version to save against
        val clamped = repo.supervisorSetting().onFailure { error = it.message }.getOrNull()
        repo.settings().onSuccess { all ->
            version = all["supervisor"]?.second ?: 0
            // the AI's mode, model and effort are kept as stored (the clamped value leaves them out)
            val rawAi = all["supervisor"]?.first?.get("ai") as? JsonObject
            if (clamped != null) {
                val ai = (clamped["ai"] as? JsonObject).orEmpty() + rawAi.orEmpty().filterKeys { it in listOf("mode", "model", "effort") }
                cfg = JsonObject(clamped + ("ai" to JsonObject(ai)))
            }
        }.onFailure { if (clamped != null) cfg = clamped }
        repo.supervisorRuleStats(30).onSuccess { stats = it }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.sup_settings), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            // never save over a value that did not load
            val a = cfg ?: return@Column
            fun prim(o: JsonObject, k: String) = (o[k] as? JsonPrimitive)?.content
            fun bool(o: JsonObject, k: String) = prim(o, k)?.toBooleanStrictOrNull() ?: true
            fun num(o: JsonObject, k: String, def: Double) = prim(o, k)?.toDoubleOrNull() ?: def
            fun obj(o: JsonObject, k: String) = o[k] as? JsonObject ?: JsonObject(emptyMap())
            fun set(next: JsonObject) {
                cfg = next
                dirty = true
                saved = false
            }
            fun edit(k: String, v: JsonElement) = set(JsonObject(a + (k to v)))
            fun editAi(k: String, v: JsonElement) = edit("ai", JsonObject(obj(a, "ai") + (k to v)))
            fun editRule(rule: String, k: String, v: JsonElement) {
                val rules = obj(a, "rules")
                edit("rules", JsonObject(rules + (rule to JsonObject(obj(rules, rule) + (k to v)))))
            }

            AtCard(Modifier.fillMaxWidth()) {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    ListLine("🧑‍💼 " + stringResource(S.string.sup_on), stringResource(S.string.sup_on_d)) {
                        Switch(checked = bool(a, "enabled"), onCheckedChange = { edit("enabled", JsonPrimitive(it)) })
                    }
                    val start = num(a, "start_hour", 9.0).toInt()
                    val end = num(a, "end_hour", 21.0).toInt()
                    Stepper(stringResource(S.string.sup_start), SupText.hour(start), onMinus = {
                        if (start > 0) edit("start_hour", JsonPrimitive(start - 1))
                    }, onPlus = {
                        if (start < end - 1) edit("start_hour", JsonPrimitive(start + 1))
                    })
                    Stepper(stringResource(S.string.sup_end), SupText.hour(end), onMinus = {
                        if (end > start + 1) edit("end_hour", JsonPrimitive(end - 1))
                    }, onPlus = {
                        if (end < 23) edit("end_hour", JsonPrimitive(end + 1))
                    })
                    Text(stringResource(S.string.sup_off_days), style = At.type.name, color = c.text)
                    val off = (a["off_days"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.content?.toIntOrNull() } ?: emptyList()
                    val days = listOf(
                        S.string.sup_d0,
                        S.string.sup_d1,
                        S.string.sup_d2,
                        S.string.sup_d3,
                        S.string.sup_d4,
                        S.string.sup_d5,
                        S.string.sup_d6
                    )
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        days.forEachIndexed { i, label ->
                            FilterPill(stringResource(label), i in off, {
                                val next = if (i in off) off - i else (off + i).sorted()
                                edit("off_days", JsonArray(next.map { JsonPrimitive(it) }))
                            })
                        }
                    }
                    ListLine("🌅 " + stringResource(S.string.sup_brief), stringResource(S.string.sup_brief_d)) {
                        Switch(checked = bool(a, "brief"), onCheckedChange = { edit("brief", JsonPrimitive(it)) })
                    }
                    ListLine("🌙 " + stringResource(S.string.sup_day_end), stringResource(S.string.sup_day_end_d)) {
                        Switch(checked = bool(a, "day_end"), onCheckedChange = { edit("day_end", JsonPrimitive(it)) })
                    }
                    if (bool(a, "day_end")) {
                        ListLine(stringResource(S.string.sup_day_end_tl), null) {
                            Switch(checked = bool(a, "day_end_team_lead"), onCheckedChange = {
                                edit("day_end_team_lead", JsonPrimitive(it))
                            })
                        }
                        ListLine(stringResource(S.string.sup_day_end_admins), null) {
                            Switch(checked = bool(a, "day_end_admins"), onCheckedChange = { edit("day_end_admins", JsonPrimitive(it)) })
                        }
                    }
                    val golden = num(a, "golden_score", 60.0).toInt()
                    Stepper(stringResource(S.string.sup_golden), golden.toString(), onMinus = {
                        edit("golden_score", JsonPrimitive((golden - 5).coerceAtLeast(0)))
                    }, onPlus = {
                        edit("golden_score", JsonPrimitive((golden + 5).coerceAtMost(100)))
                    })
                }
            }

            // AI parts (they work once the AI module and a key are set up)
            val ai = obj(a, "ai")
            CapText("🤖 " + stringResource(S.string.sup_ai))
            AtCard(Modifier.fillMaxWidth()) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    ListLine(stringResource(S.string.sup_ai_on), stringResource(S.string.sup_ai_on_d)) {
                        Switch(checked = bool(ai, "enabled"), onCheckedChange = { editAi("enabled", JsonPrimitive(it)) })
                    }
                    if (bool(ai, "enabled")) {
                        val notes = num(ai, "notes_daily", 200.0).toInt()
                        Stepper(stringResource(S.string.sup_ai_notes), notes.toString(), onMinus = {
                            editAi("notes_daily", JsonPrimitive((notes - 50).coerceAtLeast(0)))
                        }, onPlus = {
                            editAi("notes_daily", JsonPrimitive((notes + 50).coerceAtMost(2000)))
                        })
                        Text(stringResource(S.string.sup_ai_mode), style = At.type.label, color = c.textMuted)
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            val mode = prim(ai, "mode") ?: "claude"
                            listOf(
                                "claude" to S.string.sup_ai_mode_claude,
                                "gemini" to S.string.sup_ai_mode_gemini,
                                "gemini_then_claude" to S.string.sup_ai_mode_both,
                                "compare" to S.string.sup_ai_mode_compare
                            ).forEach { (k, label) ->
                                FilterPill(stringResource(label), mode == k, { editAi("mode", JsonPrimitive(k)) })
                            }
                        }
                        Text(stringResource(S.string.sup_ai_model), style = At.type.label, color = c.textMuted)
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            val model = prim(ai, "model") ?: "claude-sonnet-5-5"
                            listOf(
                                "claude-sonnet-5-5" to S.string.sup_ai_model_better,
                                "claude-haiku-5-5" to S.string.sup_ai_model_cheaper
                            ).forEach { (k, label) ->
                                FilterPill(stringResource(label), model == k, { editAi("model", JsonPrimitive(k)) })
                            }
                        }
                        if (bool(ai, "reports")) {
                            val wd = num(ai, "weekly_day", 6.0).toInt()
                            Stepper(stringResource(S.string.sup_ai_weekly_day), weekdayName(wd), onMinus = {
                                editAi("weekly_day", JsonPrimitive((wd + 6) % 7))
                            }, onPlus = {
                                editAi("weekly_day", JsonPrimitive((wd + 1) % 7))
                            })
                        }
                        listOf(
                            "reports" to S.string.sup_ai_reports,
                            "coach" to S.string.sup_ai_coach,
                            "ask" to S.string.sup_ai_ask,
                            "chat" to S.string.sup_ai_chat
                        ).forEach { (k, label) ->
                            ListLine(stringResource(label), null) {
                                Switch(checked = bool(ai, k), onCheckedChange = { editAi(k, JsonPrimitive(it)) })
                            }
                        }
                        if (bool(ai, "chat")) {
                            val chat = num(ai, "chat_daily", 50.0).toInt()
                            Stepper(stringResource(S.string.sup_ai_chat_daily), chat.toString(), onMinus = {
                                editAi("chat_daily", JsonPrimitive((chat - 10).coerceAtLeast(1)))
                            }, onPlus = {
                                editAi("chat_daily", JsonPrimitive((chat + 10).coerceAtMost(500)))
                            })
                        }
                    }
                }
            }

            // the rules
            val rules = obj(a, "rules")
            CapText(stringResource(S.string.sup_rules))
            SupText.RULES.forEach { (rule, fields) ->
                val r = obj(rules, rule)
                val stat = stats.firstOrNull { it.rule == rule }
                AtCard(Modifier.fillMaxWidth()) {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        ListLine(
                            SupText.icon(rule) + " " + ruleName(rule),
                            stat?.let { s ->
                                stringResource(S.string.sup_rule_stat, s.raised.toString(), s.rightPct?.let { "$it%" } ?: "—")
                            }
                        ) {
                            Switch(checked = bool(r, "on"), onCheckedChange = { editRule(rule, "on", JsonPrimitive(it)) })
                        }
                        if (bool(r, "on")) {
                            fields.forEach { f ->
                                val key = "$rule.$f"
                                val now = num(r, f, SupText.RANGES[key]?.first ?: 0.0)
                                Stepper(fieldName(f), SupText.number(now), onMinus = {
                                    editRule(rule, f, JsonPrimitive(SupText.step(key, now, -1)))
                                }, onPlus = {
                                    editRule(rule, f, JsonPrimitive(SupText.step(key, now, 1)))
                                })
                            }
                        }
                    }
                }
            }
            Button(
                onClick = {
                    error = null
                    scope.launch {
                        repo.setSetting("supervisor", a, version).onSuccess {
                            version += 1
                            dirty = false
                            saved = true
                        }.onFailure { error = it.message }
                    }
                },
                enabled = dirty,
                modifier = Modifier.fillMaxWidth()
            ) { Text(stringResource(if (saved) S.string.sup_saved else S.string.common_save)) }
            OutlinedButton(onClick = {
                note = null
                scope.launch {
                    repo.supervisorCheckNow().onSuccess { r ->
                        note = "+${r.new} · ✓${r.fixed} · ${r.open}"
                    }.onFailure { error = it.message }
                }
            }, modifier = Modifier.fillMaxWidth()) { Text("🔍 " + stringResource(S.string.sup_check_now)) }
            note?.let { Text(stringResource(S.string.sup_check_result, it), style = At.type.bodySmall, color = c.textMuted) }
        }
    }
}

@Composable
private fun Stepper(label: String, value: String, onMinus: () -> Unit, onPlus: () -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(label, style = At.type.body, color = At.colors.text, modifier = Modifier.weight(1f))
        TextButton(onClick = onMinus) { Text("−") }
        Text(value, style = At.type.name, color = At.colors.text)
        TextButton(onClick = onPlus) { Text("+") }
    }
}

@Composable
private fun ruleName(rule: String): String = stringResource(
    when (rule) {
        "new_lead" -> S.string.sup_rule_new_lead
        "followup_late" -> S.string.sup_rule_followup_late
        "hot_idle" -> S.string.sup_rule_hot_idle
        "stuck" -> S.string.sup_rule_stuck
        "no_note" -> S.string.sup_rule_no_note
        "fee_due" -> S.string.sup_rule_fee_due
        "no_calls" -> S.string.sup_rule_no_calls
        "short_calls" -> S.string.sup_rule_short_calls
        "not_now_high" -> S.string.sup_rule_not_now_high
        "workload" -> S.string.sup_rule_workload
        "unassigned" -> S.string.sup_rule_unassigned
        "discount_wait" -> S.string.sup_rule_discount_wait
        "bank_return" -> S.string.sup_rule_bank_return
        "promise" -> S.string.sup_rule_promise
        "interest_down" -> S.string.sup_rule_interest_down
        "thin_notes" -> S.string.sup_rule_thin_notes
        else -> S.string.sup_rule_bank_pull
    }
)

/** 0 = Sunday … 6 = Saturday, in the phone's language. */
internal fun weekdayName(d: Int): String =
    java.time.DayOfWeek.of(if (d == 0) 7 else d).getDisplayName(java.time.format.TextStyle.FULL, java.util.Locale.getDefault())

@Composable
private fun fieldName(f: String): String = stringResource(
    when (f) {
        "minutes" -> S.string.sup_f_minutes
        "hours" -> S.string.sup_f_hours
        "days" -> S.string.sup_f_days
        "calls" -> S.string.sup_f_calls
        "hour" -> S.string.sup_f_hour
        "seconds" -> S.string.sup_f_seconds
        "count" -> S.string.sup_f_count
        "ratio" -> S.string.sup_f_ratio
        "min" -> S.string.sup_f_min
        "notes" -> S.string.sup_f_notes
        else -> S.string.sup_f_leads
    }
)
