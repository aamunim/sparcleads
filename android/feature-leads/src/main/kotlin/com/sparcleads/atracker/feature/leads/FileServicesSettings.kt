package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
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
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.FileService
import com.sparcleads.atracker.core.model.FileServices
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.TextButton
import com.sparcleads.atracker.core.ui.Tone
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Settings → Team → File services (D253, §2.48): the institution's own iLovePDF (shrinks PDFs over their limit)
 * and remove.bg (photo backgrounds, for the passport editor) accounts. Keys are write-only: after saving, only
 * ••••1234 comes back; the server tests them.
 */
@Composable
fun FileServicesScreen(repo: LeadRepository, onBack: () -> Unit) {
    var data by remember { mutableStateOf<FileServices?>(null) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var tries by remember { mutableIntStateOf(0) }
    var looks by remember { mutableIntStateOf(0) }
    var removing by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tries) {
        repo.fileServices().onSuccess {
            data = it
            loadError = null
        }.onFailure { loadError = it.message }
    }
    // while a key is being tested, look again every few seconds (about two minutes)
    val testing = data?.services?.any { it.testing } == true
    LaunchedEffect(testing, tries) {
        if (testing && looks < 40) {
            delay(3000)
            looks++
            tries++
        }
    }
    fun act(call: suspend () -> Result<FileService>) {
        busy = true
        error = null
        scope.launch {
            call().onSuccess {
                looks = 0
                tries++
            }.onFailure { error = it.message }
            busy = false
        }
    }
    AtScreen(stringResource(S.string.fsv_title), onBack = onBack, subtitle = stringResource(S.string.ts_dc_sub)) {
        val d = data
        when {
            d == null && loadError != null -> LoadFailed(loadError.orEmpty()) { tries++ }
            d == null -> Loading()
            else -> FileServicesBody(
                d,
                busy,
                error,
                onSave = { service, key -> act { repo.fileServiceKeySet(service, key) } },
                onTest = { service -> act { repo.fileServiceTest(service) } },
                onRemove = { removing = it }
            )
        }
    }
    removing?.let { service ->
        AlertDialog(
            onDismissRequest = { removing = null },
            title = { Text(stringResource(S.string.fsv_remove_q, serviceName(service))) },
            text = { Text(stringResource(S.string.fsv_remove_text)) },
            confirmButton = {
                TextButton(onClick = {
                    removing = null
                    act { repo.fileServiceKeyRemove(service) }
                }) { Text(stringResource(S.string.fsv_remove), color = At.colors.danger.fg) }
            },
            dismissButton = { TextButton(onClick = { removing = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
}

private fun serviceName(service: String) = if (service == "ilovepdf") "iLovePDF" else "remove.bg"

@Composable
internal fun FileServicesBody(
    data: FileServices,
    busy: Boolean,
    error: String?,
    onSave: (String, String) -> Unit,
    onTest: (String) -> Unit,
    onRemove: (String) -> Unit
) {
    Column(
        Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(start = AtSpace.screen, end = AtSpace.screen, bottom = 24.dp),
        verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
    ) {
        Text(stringResource(S.string.fsv_intro), style = At.type.bodySmall, color = At.colors.textMuted)
        error?.let { Banner(it, At.colors.danger, icon = AtIcons.TriangleAlert) }
        FileService.SERVICES.forEach { service ->
            ServiceCard(data.of(service), busy, onSave = {
                onSave(service, it)
            }, onTest = { onTest(service) }, onRemove = { onRemove(service) })
        }
        Text(stringResource(S.string.fsv_keys_note), style = At.type.bodySmall, color = At.colors.textMuted)
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ServiceCard(s: FileService, busy: Boolean, onSave: (String) -> Unit, onTest: () -> Unit, onRemove: () -> Unit) {
    val c = At.colors
    var editing by remember(s.keySet) { mutableStateOf(!s.keySet) }
    var key by remember { mutableStateOf("") }
    val zone = remember { ZoneId.systemDefault() }
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(serviceName(s.service), style = At.type.name)
            Text(
                stringResource(if (s.service == "ilovepdf") S.string.fsv_ilovepdf_about else S.string.fsv_removebg_about),
                style = At.type.bodySmall,
                color = c.textMuted
            )
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                val (label, tone) = stateLabel(s.state)
                Pill(label, tone)
                s.keyHint?.let { Text(it, style = At.type.bodySmall, color = c.textMuted) }
            }
            s.credits?.let {
                Text(
                    stringResource(if (s.service == "ilovepdf") S.string.fsv_files_left else S.string.fsv_credits_left, it),
                    style = At.type.bodySmall,
                    color = c.textMuted
                )
            }
            s.lastOkAt?.let {
                Text(stringResource(S.string.fsv_last_ok, LeadTime.dayTime(it, zone) ?: it), style = At.type.bodySmall, color = c.textMuted)
            }
            if (s.state in setOf("refused", "no_credit", "failed")) {
                s.lastError?.let { Text(it, style = At.type.bodySmall, color = c.textFaint, maxLines = 3) }
            }
            if (editing) {
                val looksRight = FileService.looksRight(s.service, key)
                OutlinedTextField(
                    value = key,
                    onValueChange = { key = it.trim() },
                    label = {
                        Text(stringResource(if (s.service == "ilovepdf") S.string.fsv_key_ilovepdf else S.string.fsv_key_removebg))
                    },
                    singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
                    isError = key.isNotEmpty() && !looksRight,
                    modifier = Modifier.fillMaxWidth()
                )
                if (key.isNotEmpty() && !looksRight) {
                    Text(stringResource(S.string.fsv_key_shape), style = At.type.bodySmall, color = c.danger.fg)
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Button(onClick = {
                        onSave(key)
                        key = ""
                    }, enabled = looksRight && !busy) { Text(stringResource(S.string.fsv_save_key)) }
                    if (s.keySet) TextButton(onClick = { editing = false }) { Text(stringResource(S.string.common_close)) }
                }
            } else {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    OutlinedButton(onClick = onTest, enabled = !s.testing && !busy) { Text(stringResource(S.string.fsv_test)) }
                    OutlinedButton(onClick = { editing = true }) { Text(stringResource(S.string.fsv_change_key)) }
                    TextButton(onClick = onRemove, enabled = !busy) { Text(stringResource(S.string.fsv_remove)) }
                }
            }
        }
    }
}

@Composable
private fun stateLabel(state: String): Pair<String, Tone> {
    val c = At.colors
    return when (state) {
        "ok" -> stringResource(S.string.fsv_state_ok) to c.ok
        "testing" -> stringResource(S.string.fsv_state_testing) to c.info
        "refused" -> stringResource(S.string.fsv_state_refused) to c.danger
        "no_credit" -> stringResource(S.string.fsv_state_no_credit) to c.danger
        "failed" -> stringResource(S.string.fsv_state_failed) to c.warn
        else -> stringResource(S.string.fsv_state_no_key) to c.neutral
    }
}
