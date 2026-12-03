package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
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
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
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
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.HandoverPerson
import com.sparcleads.atracker.core.ui.BackButton
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.TextButton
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
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(title)
            hint?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
        }
        Switch(checked = checked, enabled = enabled, onCheckedChange = onChange)
    }
}

/**
 * Settings → Lead assignment (§2.15.1): the main switch, who sees which leads, the automatic rules,
 * Team Leads, and the speed-to-lead reminders (§2.15.3).
 */
@OptIn(ExperimentalLayoutApi::class)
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
                TextButton(onClick = {
                    confirmOff = false
                    a = a?.with("enabled" to false)
                    saved = false
                }) { Text(stringResource(S.string.asg_off_confirm)) }
            },
            dismissButton = { TextButton(onClick = { confirmOff = false }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }

    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                BackButton(onBack)
                Text(stringResource(S.string.asg_title), style = MaterialTheme.typography.titleLarge)
            }
            val cfg = a
            val speed = sp
            if (cfg == null || speed == null) {
                error?.let { Text(it, color = MaterialTheme.colorScheme.error, modifier = Modifier.padding(16.dp)) }
                    ?: CircularProgressIndicator(Modifier.padding(24.dp))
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
                Modifier.padding(horizontal = 16.dp).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                SwitchRow(
                    stringResource(S.string.asg_main),
                    on,
                    stringResource(if (on) S.string.asg_main_on else S.string.asg_main_off)
                ) { v -> if (v) edit("enabled" to true) else confirmOff = true }
                if (on) {
                    Text(stringResource(S.string.asg_who_sees), style = MaterialTheme.typography.titleSmall)
                    val vis = (cfg["visibility"] as? JsonPrimitive)?.contentOrNull ?: "assigned"
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        RadioButton(selected = vis == "assigned", onClick = { edit("visibility" to "assigned") })
                        Text(stringResource(S.string.asg_assigned_only))
                    }
                    if (vis == "assigned") {
                        SwitchRow(
                            stringResource(S.string.asg_see_unassigned),
                            cfg.flag("see_unassigned", false),
                            stringResource(
                                if (cfg.flag("see_unassigned", false)) S.string.asg_see_unassigned_on else S.string.asg_see_unassigned_off
                            )
                        ) { edit("see_unassigned" to it) }
                    }
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        RadioButton(selected = vis == "everyone", onClick = { edit("visibility" to "everyone") })
                        Text(stringResource(S.string.asg_everyone))
                    }

                    Text(stringResource(S.string.asg_auto), style = MaterialTheme.typography.titleSmall)
                    SwitchRow(stringResource(S.string.asg_admin_auto), adminAuto) { edit("admin_auto" to it) }
                    if (adminAuto) {
                        ChoiceButton(
                            label = stringResource(S.string.asg_admin_auto_user),
                            options = people.map { it.userId to it.name },
                            selected = adminUser,
                            none = stringResource(S.string.asg_choose_user)
                        ) { edit("admin_auto_user_id" to it) }
                        if (missingUser) Text(stringResource(S.string.asg_admin_auto_missing), color = MaterialTheme.colorScheme.error)
                    }
                    SwitchRow(stringResource(S.string.asg_caller_self), cfg.flag("caller_self", true)) { edit("caller_self" to it) }

                    Text(stringResource(S.string.asg_team_leads), style = MaterialTheme.typography.titleSmall)
                    SwitchRow(stringResource(S.string.asg_tl_assign), cfg.flag("team_lead_assign", true)) { edit("team_lead_assign" to it) }
                    SwitchRow(stringResource(S.string.asg_tl_self), cfg.flag("team_lead_self", true)) { edit("team_lead_self" to it) }

                    Text(stringResource(S.string.asg_speed), style = MaterialTheme.typography.titleSmall)
                    SwitchRow(
                        stringResource(S.string.asg_speed_on),
                        speed.flag("enabled", true),
                        stringResource(S.string.asg_speed_hint)
                    ) { editSpeed("enabled" to it) }
                    if (speed.flag("enabled", true)) {
                        Text(stringResource(S.string.asg_speed_owner), style = MaterialTheme.typography.bodyMedium)
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            listOf(10, 15, 30, 60).forEach { m ->
                                FilterChip(selected = speed.number("minutes", 15) == m, onClick = { editSpeed("minutes" to m) }, label = {
                                    Text(stringResource(S.string.asg_minutes, m))
                                })
                            }
                        }
                        Text(stringResource(S.string.asg_speed_tl), style = MaterialTheme.typography.bodyMedium)
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            listOf(null, 2, 4, 8).forEach { h ->
                                FilterChip(selected = speed.number("team_lead_hours", 4) == h, onClick = {
                                    editSpeed("team_lead_hours" to h)
                                }, label = {
                                    Text(if (h == null) stringResource(S.string.asg_never) else stringResource(S.string.asg_hours, h))
                                })
                            }
                        }
                        Text(stringResource(S.string.asg_speed_admin), style = MaterialTheme.typography.bodyMedium)
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            listOf(null, 12, 24, 48).forEach { h ->
                                FilterChip(selected = speed.number("admin_hours", 24) == h, onClick = {
                                    editSpeed("admin_hours" to h)
                                }, label = {
                                    Text(if (h == null) stringResource(S.string.asg_never) else stringResource(S.string.asg_hours, h))
                                })
                            }
                        }
                    }
                }
                Text(stringResource(S.string.asg_note_manual), style = MaterialTheme.typography.bodySmall)
                Text(stringResource(S.string.asg_note_creator), style = MaterialTheme.typography.bodySmall)
                error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
                if (saved) Text(stringResource(S.string.asg_saved), color = MaterialTheme.colorScheme.primary)
                Button(enabled = !busy && !missingUser, onClick = {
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
                }) { Text(stringResource(S.string.common_save)) }
            }
        }
    }
}
