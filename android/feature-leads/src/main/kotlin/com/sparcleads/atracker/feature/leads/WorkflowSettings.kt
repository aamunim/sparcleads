package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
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
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.CourseAdmissionFee
import com.sparcleads.atracker.core.model.WfPreset
import com.sparcleads.atracker.core.model.latinDigits
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.TextButton
import kotlin.math.roundToLong
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull

private fun JsonObject.ws(key: String): String? = (this[key] as? JsonPrimitive)?.takeUnless { it is JsonNull }?.contentOrNull

/**
 * Settings → Admission steps (§3.8 6.3–6.5): on/off, who the Admission Officer is, the preset (its
 * steps are shown), the default admission fee and each course's own admission fee.
 */
@Composable
fun WorkflowSettingsScreen(repo: LeadRepository, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var cfg by remember { mutableStateOf<JsonObject?>(null) }
    var version by remember { mutableIntStateOf(0) }
    var presets by remember { mutableStateOf<List<WfPreset>>(emptyList()) }
    var courses by remember { mutableStateOf<List<CourseAdmissionFee>>(emptyList()) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var reload by remember { mutableIntStateOf(0) }
    var usePreset by remember { mutableStateOf<WfPreset?>(null) }
    var courseFee by remember { mutableStateOf<CourseAdmissionFee?>(null) }
    BackHandler(onBack = onBack)
    LaunchedEffect(reload) {
        repo.settings().onSuccess { all ->
            all["workflow"]?.let { (v, ver) ->
                cfg = v
                version = ver
            } ?: run { cfg = JsonObject(emptyMap()) }
        }.onFailure { error = it.message }
        repo.workflowPresets().onSuccess { presets = it }
        repo.courseAdmissionFees().onSuccess { list -> courses = list.filter { it.isActive } }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.wfs_title), onBack = onBack)
        val a = cfg
        if (a == null) {
            error?.let { Banner(it, c.danger, Modifier.padding(16.dp), icon = AtIcons.TriangleAlert) }
                ?: Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Column
        }
        fun edit(key: String, value: JsonElement) {
            cfg = JsonObject(a + (key to value))
            saved = false
        }
        val on = (a["enabled"] as? JsonPrimitive)?.booleanOrNull ?: true
        val defaultFee = (a["default_admission_fee"] as? JsonPrimitive)?.doubleOrNull ?: 1000.0
        val current = a.ws("preset") ?: "generic"
        val steps = (a["steps"] as? JsonArray)?.mapNotNull { it as? JsonObject }.orEmpty()
        val who = listOf(
            "all" to stringResource(S.string.adm_who_all),
            "leads" to stringResource(S.string.adm_who_leads),
            "admins" to stringResource(S.string.adm_who_admins)
        )
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            Text(stringResource(S.string.wfs_intro), style = At.type.bodySmall, color = c.textMuted)
            RowGroup(
                rows = listOf<@Composable () -> Unit>(
                    {
                        Toggle(
                            stringResource(S.string.wfs_switch),
                            on,
                            stringResource(if (on) S.string.wfs_switch_on else S.string.wfs_switch_off)
                        ) { edit("enabled", JsonPrimitive(it)) }
                    },
                    {
                        Picker(
                            stringResource(S.string.wfs_officer),
                            who,
                            whoKey((a["officer"] as? JsonObject)?.takeIf { it.isNotEmpty() } ?: whoRule("admins"))
                        ) { edit("officer", whoRule(it)) }
                    }
                )
            )
            CapText(stringResource(S.string.wfs_steps))
            RowGroup(
                rows = steps.mapIndexed<JsonObject, @Composable () -> Unit> { i, s ->
                    {
                        ListLine(
                            title =
                            "${i + 1}. " +
                                listOfNotNull(s.ws("icon"), localName(s.ws("label").orEmpty(), s.ws("label_bn"))).joinToString(" "),
                            sub = null
                        )
                    }
                }
            )
            CapText(stringResource(S.string.wfs_presets))
            RowGroup(
                rows = presets.map<WfPreset, @Composable () -> Unit> { p ->
                    {
                        ListLine(
                            title = localName(p.name, p.nameBn),
                            sub = p.steps.map { localName(it.label, it.labelBn) }.joinToString(" → "),
                            onClick = if (!busy) ({ usePreset = p }) else null
                        ) {
                            if (p.key == current) Pill(stringResource(S.string.wfs_in_use), c.ok)
                        }
                    }
                }
            )
            Text(stringResource(S.string.wfs_presets_hint), style = At.type.bodySmall, color = c.textMuted)
            CapText(stringResource(S.string.wfs_fee))
            OutlinedTextField(
                value = defaultFee.roundToLong().toString(),
                onValueChange = { t ->
                    edit("default_admission_fee", JsonPrimitive(t.latinDigits().filter { it.isDigit() }.take(9).toLongOrNull() ?: 0L))
                },
                label = { Text(stringResource(S.string.wfs_default_fee)) },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                modifier = Modifier.fillMaxWidth()
            )
            if (courses.isNotEmpty()) {
                RowGroup(
                    rows = courses.map<CourseAdmissionFee, @Composable () -> Unit> { course ->
                        {
                            ListLine(
                                title = localName(course.name, course.nameBn),
                                sub = if (course.admissionFee == null) stringResource(S.string.wfs_uses_default) else null,
                                onClick = if (!busy) ({ courseFee = course }) else null
                            ) { Text(taka(course.admissionFee ?: defaultFee), style = At.type.name) }
                        }
                    }
                )
            }
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            if (saved) Banner(stringResource(S.string.fs_saved), c.ok, icon = AtIcons.CircleCheck)
        }
        BottomActionBar {
            AtButton(
                stringResource(S.string.common_save),
                {
                    busy = true
                    error = null
                    scope.launch {
                        repo.setSetting("workflow", a, version).onSuccess {
                            saved = true
                            reload++
                        }.onFailure { error = it.message }
                        busy = false
                    }
                },
                Modifier.weight(1f),
                enabled = !busy
            )
        }
    }

    usePreset?.let { p ->
        AlertDialog(
            onDismissRequest = { usePreset = null },
            title = { Text(stringResource(S.string.wfs_use_title, localName(p.name, p.nameBn))) },
            text = { Text(stringResource(S.string.wfs_use_text)) },
            confirmButton = {
                TextButton(onClick = {
                    usePreset = null
                    busy = true
                    error = null
                    scope.launch {
                        repo.workflowUsePreset(p.key).onSuccess {
                            saved = true
                            reload++
                        }.onFailure { error = it.message }
                        busy = false
                    }
                }) { Text(stringResource(S.string.wfs_use_button)) }
            },
            dismissButton = { TextButton(onClick = { usePreset = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
    courseFee?.let { course ->
        CourseAdmissionFeeSheet(course, busy, onSave = { amount ->
            busy = true
            error = null
            scope.launch {
                repo.setCourseAdmissionFee(course.id, amount).onSuccess {
                    courseFee = null
                    reload++
                }.onFailure { error = it.message }
                busy = false
            }
        }, onDismiss = { courseFee = null })
    }
}

@Composable
private fun CourseAdmissionFeeSheet(course: CourseAdmissionFee, busy: Boolean, onSave: (Double?) -> Unit, onDismiss: () -> Unit) {
    var text by remember { mutableStateOf(course.admissionFee?.roundToLong()?.toString().orEmpty()) }
    AtSheet(
        title = localName(course.name, course.nameBn),
        onDismiss = onDismiss,
        buttons = {
            if (course.admissionFee != null) {
                OutlinedButton(enabled = !busy, onClick = { onSave(null) }) { Text(stringResource(S.string.wfs_use_default)) }
            } else {
                OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            }
            Button(enabled = !busy && text.isNotBlank(), onClick = { onSave(text.toDoubleOrNull()) }) {
                Text(stringResource(S.string.common_save))
            }
        }
    ) {
        OutlinedTextField(
            value = text,
            onValueChange = { t -> text = t.latinDigits().filter { it.isDigit() }.take(9) },
            label = { Text(stringResource(S.string.wfs_course_fee)) },
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
            modifier = Modifier.fillMaxWidth()
        )
    }
}
