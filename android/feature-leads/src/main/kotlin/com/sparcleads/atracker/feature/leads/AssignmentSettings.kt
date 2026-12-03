package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.RadioButton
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
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.HandoverPerson
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Segmented
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull

private fun JsonObject.flag(key: String, default: Boolean) = (this[key] as? JsonPrimitive)?.booleanOrNull ?: default

private fun JsonObject.number(key: String, default: Int?): Int? =
    if (containsKey(key)) (this[key] as? JsonPrimitive)?.takeUnless { it is JsonNull }?.intOrNull else default

private fun JsonObject.with(vararg pairs: Pair<String, Any?>): JsonObject = JsonObject(
    this + pairs.associate { (k, v) ->
        k to when (v) {
            null -> JsonNull
            is Boolean -> JsonPrimitive(v)
            is Int -> JsonPrimitive(v)
            is String -> JsonPrimitive(v)
            else -> v as JsonElement
        }
    }
)

@Composable
private fun SwitchRow(title: String, checked: Boolean, hint: String? = null, enabled: Boolean = true, onChange: (Boolean) -> Unit) {
    ListLine(title = title, sub = hint, onClick = if (enabled) ({ onChange(!checked) }) else null) {
        Switch(checked = checked, enabled = enabled, onCheckedChange = onChange)
    }
}

@Composable
private fun RadioLine(title: String, selected: Boolean, onClick: () -> Unit) {
    ListLine(title = title, sub = null, onClick = onClick) {
        RadioButton(selected = selected, onClick = onClick)
    }
}

/** One labelled group of rows: a small caps heading and a bordered [RowGroup]. */
@Composable
private fun Group(title: String, rows: List<@Composable () -> Unit>) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        CapText(title)
        RowGroup(rows = rows)
    }
}

@Composable
private fun HoursPick(title: String, options: List<Int?>, selected: Int?, label: @Composable (Int?) -> String, onPick: (Int?) -> Unit) {
    Column(Modifier.padding(horizontal = 14.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(title, style = At.type.body, color = At.colors.textBody)
        Segmented(
            options.map { (it?.toString() ?: "-") to label(it) },
            selected = selected?.toString() ?: "-",
            onSelect = { k -> onPick(k.toIntOrNull()) }
        )
    }
}

/**
 * Settings → Lead assignment (§2.15.1): the main switch, who sees which leads, the automatic rules,
 * Team Leads, and the speed-to-lead reminders (§2.15.3).
 */
@Composable
fun AssignmentSettingsScreen(repo: LeadRepository, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var a by remember { mutableStateOf<JsonObject?>(null) }
    var aVersion by remember { mutableIntStateOf(0) }
    var sp by remember { mutableStateOf<JsonObject?>(null) }
    var spVersion by remember { mutableIntStateOf(0) }
    var people by remember { mutableStateOf<List<HandoverPerson>>(emptyList()) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf(false) }
    var confirmOff by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var reload by remember { mutableIntStateOf(0) }
    BackHandler(onBack = onBack)
    LaunchedEffect(reload) {
        repo.settings().onSuccess { all ->
            all["assignment"]?.let { (v, ver) ->
                a = v
                aVersion = ver
            }
            all["speed_to_lead"]?.let { (v, ver) ->
                sp = v
                spVersion = ver
            }
        }.onFailure { error = it.message }
        repo.handoverPeople().onSuccess { people = it }
    }

    if (confirmOff) {
        AlertDialog(
            onDismissRequest = { confirmOff = false },
            title = { Text(stringResource(S.string.asg_off_title)) },
            text = { Text(stringResource(S.string.asg_off_body)) },
            confirmButton = {
                Button(danger = true, onClick = {
                    confirmOff = false
                    a = a?.with("enabled" to false)
                    saved = false
                }) { Text(stringResource(S.string.asg_off_confirm)) }
            },
            dismissButton = { OutlinedButton(onClick = { confirmOff = false }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }

    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.asg_title), onBack = onBack)
        val cfg = a
        val speed = sp
        if (cfg == null || speed == null) {
            error?.let { Banner(it, c.danger, Modifier.padding(16.dp), icon = AtIcons.TriangleAlert) }
                ?: Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Column
        }
        fun edit(vararg pairs: Pair<String, Any?>) {
            a = cfg.with(*pairs)
            saved = false
        }
        fun editSpeed(vararg pairs: Pair<String, Any?>) {
            sp = speed.with(*pairs)
            saved = false
        }
        val on = cfg.flag("enabled", true)
        val adminAuto = cfg.flag("admin_auto", false)
        val adminUser = (cfg["admin_auto_user_id"] as? JsonPrimitive)?.contentOrNull
        val missingUser = on && adminAuto && adminUser == null
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            RowGroup(
                rows = listOf<@Composable () -> Unit>({
                    SwitchRow(
                        stringResource(S.string.asg_main),
                        on,
                        stringResource(if (on) S.string.asg_main_on else S.string.asg_main_off)
                    ) { v -> if (v) edit("enabled" to true) else confirmOff = true }
                })
            )
            if (on) {
                val vis = (cfg["visibility"] as? JsonPrimitive)?.contentOrNull ?: "assigned"
                val seeUnassigned = cfg.flag("see_unassigned", false)
                Group(
                    stringResource(S.string.asg_who_sees),
                    buildList<@Composable () -> Unit> {
                        add {
                            RadioLine(stringResource(S.string.asg_assigned_only), vis == "assigned") { edit("visibility" to "assigned") }
                        }
                        if (vis == "assigned") {
                            add {
                                SwitchRow(
                                    stringResource(S.string.asg_see_unassigned),
                                    seeUnassigned,
                                    stringResource(if (seeUnassigned) S.string.asg_see_unassigned_on else S.string.asg_see_unassigned_off)
                                ) { edit("see_unassigned" to it) }
                            }
                        }
                        add { RadioLine(stringResource(S.string.asg_everyone), vis == "everyone") { edit("visibility" to "everyone") } }
                    }
                )
                Group(
                    stringResource(S.string.asg_auto),
                    buildList<@Composable () -> Unit> {
                        add { SwitchRow(stringResource(S.string.asg_admin_auto), adminAuto) { edit("admin_auto" to it) } }
                        if (adminAuto) {
                            add {
                                Column(
                                    Modifier.padding(horizontal = 14.dp, vertical = 12.dp),
                                    verticalArrangement = Arrangement.spacedBy(8.dp)
                                ) {
                                    ChoiceButton(
                                        label = stringResource(S.string.asg_admin_auto_user),
                                        options = people.map { it.userId to it.name },
                                        selected = adminUser,
                                        none = stringResource(S.string.asg_choose_user)
                                    ) { edit("admin_auto_user_id" to it) }
                                    if (missingUser) {
                                        Text(
                                            stringResource(S.string.asg_admin_auto_missing),
                                            style = At.type.bodySmall,
                                            color = c.danger.fg
                                        )
                                    }
                                }
                            }
                        }
                        add {
                            SwitchRow(stringResource(S.string.asg_caller_self), cfg.flag("caller_self", true)) { edit("caller_self" to it) }
                        }
                    }
                )
                Group(
                    stringResource(S.string.asg_team_leads),
                    listOf<@Composable () -> Unit>(
                        {
                            SwitchRow(stringResource(S.string.asg_tl_assign), cfg.flag("team_lead_assign", true)) {
                                edit("team_lead_assign" to it)
                            }
                        },
                        {
                            SwitchRow(stringResource(S.string.asg_tl_self), cfg.flag("team_lead_self", true)) {
                                edit("team_lead_self" to it)
                            }
                        }
                    )
                )
                val speedOn = speed.flag("enabled", true)
                Group(
                    stringResource(S.string.asg_speed),
                    buildList<@Composable () -> Unit> {
                        add {
                            SwitchRow(stringResource(S.string.asg_speed_on), speedOn, stringResource(S.string.asg_speed_hint)) {
                                editSpeed("enabled" to it)
                            }
                        }
                        if (speedOn) {
                            add {
                                HoursPick(
                                    stringResource(S.string.asg_speed_owner),
                                    listOf(10, 15, 30, 60),
                                    speed.number("minutes", 15),
                                    { stringResource(S.string.asg_minutes, it ?: 0) }
                                ) { editSpeed("minutes" to it) }
                            }
                            add {
                                HoursPick(
                                    stringResource(S.string.asg_speed_tl),
                                    listOf(null, 2, 4, 8),
                                    speed.number("team_lead_hours", 4),
                                    { if (it == null) stringResource(S.string.asg_never) else stringResource(S.string.asg_hours, it) }
                                ) { editSpeed("team_lead_hours" to it) }
                            }
                            add {
                                HoursPick(
                                    stringResource(S.string.asg_speed_admin),
                                    listOf(null, 12, 24, 48),
                                    speed.number("admin_hours", 24),
                                    { if (it == null) stringResource(S.string.asg_never) else stringResource(S.string.asg_hours, it) }
                                ) { editSpeed("admin_hours" to it) }
                            }
                        }
                    }
                )
            }
            Banner(stringResource(S.string.asg_note_manual), c.info, icon = AtIcons.Info, title = null)
            Text(stringResource(S.string.asg_note_creator), style = At.type.bodySmall, color = c.textMuted)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            if (saved) Banner(stringResource(S.string.asg_saved), c.ok, icon = AtIcons.CircleCheck)
        }
        BottomActionBar {
            AtButton(
                stringResource(S.string.common_save),
                {
                    busy = true
                    error = null
                    scope.launch {
                        val r1 = repo.setSetting("assignment", cfg, aVersion)
                        val r2 = if (r1.isSuccess) repo.setSetting("speed_to_lead", speed, spVersion) else r1
                        busy = false
                        r2.onSuccess {
                            saved = true
                            reload++
                        }.onFailure { error = it.message }
                    }
                },
                Modifier.weight(1f),
                enabled = !busy && !missingUser
            )
        }
    }
}
