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
import com.sparcleads.atracker.core.model.DriveLink
import com.sparcleads.atracker.core.model.FilesConfig
import com.sparcleads.atracker.core.model.MemberRow
import com.sparcleads.atracker.core.model.RoleChoice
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
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private const val CODE = 6
private const val LOOKS = 8
private const val LOOK_MS = 3000L

/** Settings → Google Drive (§2.45, D371): the institution's own Drive, connected with Google's page and a code. */
@Composable
fun DriveScreen(repo: LeadRepository, zone: ZoneId, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var data by remember { mutableStateOf<DriveLink?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var reload by remember { mutableIntStateOf(0) }
    // the browser is opened over the app, so this has to survive the app being closed behind it
    var asking by rememberSaveable { mutableStateOf(false) }
    var code by rememberSaveable { mutableStateOf("") }
    var removing by remember { mutableStateOf(false) }
    val s = rememberSetting(repo, "files", FilesConfig::from) { it.toJson() }
    val (roles, people) = rememberChoices(repo)
    val wrong = stringResource(S.string.fb_code_wrong)
    val noBrowser = stringResource(S.string.fb_no_browser)
    LaunchedEffect(reload) {
        repo.drive().onSuccess { data = it }.onFailure { error = it.message }
        var left = LOOKS
        while (left-- > 0 && data?.busy == true) {
            delay(LOOK_MS)
            repo.drive().onSuccess { data = it }
        }
    }
    fun open(url: String) {
        runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }.onFailure { error = noBrowser }
    }
    fun act(block: suspend () -> Result<Unit>) {
        busy = true
        error = null
        scope.launch {
            block().onSuccess { reload++ }.onFailure { error = it.message }
            busy = false
        }
    }
    val cfg = s.draft
    AtScreen(
        stringResource(S.string.drv_title),
        onBack = onBack,
        subtitle = stringResource(S.string.drv_sub),
        bottomBar = if (cfg != null && data?.connected == true) {
            { SettingsSaveBar(s.saved, whoProblem(cfg.problem()), cfg != s.loaded && !s.busy, s.save) }
        } else {
            null
        }
    ) {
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
                Text(stringResource(S.string.drv_code_hint), style = At.type.bodySmall, color = At.colors.textMuted)
                OutlinedTextField(
                    code,
                    { v -> code = v.latinDigits().filter { it.isDigit() }.take(CODE) },
                    label = { Text(stringResource(S.string.fb_code)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    modifier = Modifier.fillMaxWidth()
                )
                AtButton(
                    stringResource(S.string.drv_code_go),
                    {
                        act {
                            repo.driveCode(code).map { ok ->
                                if (ok) asking = false else error = wrong
                            }
                        }
                    },
                    Modifier.fillMaxWidth(),
                    enabled = !busy && code.length == CODE
                )
            }
            DriveBody(
                d = d,
                zone = zone,
                enabled = !busy,
                asking = asking,
                onConnect = {
                    act {
                        repo.driveConnectUrl().map { url ->
                            code = ""
                            asking = true
                            open(url)
                        }
                    }
                },
                onOpen = ::open,
                onTest = { act { repo.driveDo("test") } },
                onRemove = { removing = true }
            )
            if (d.connected) {
                s.loadError?.let { LoadFailed(it) { s.tries++ } }
                s.error?.let { Banner(it, At.colors.danger, icon = AtIcons.TriangleAlert) }
                s.draft?.let { FilesSettings(it, roles, people) { x -> s.edit(x) } }
            }
        }
    }
    if (removing) {
        AtSheet(
            stringResource(S.string.drv_remove_title),
            onDismiss = { removing = false },
            buttons = {
                AtButton(
                    stringResource(S.string.drv_remove),
                    {
                        removing = false
                        act { repo.driveDo("remove") }
                    },
                    Modifier.fillMaxWidth(),
                    kind = ButtonKind.Danger
                )
            }
        ) {
            Text(stringResource(S.string.drv_remove_hint), style = At.type.body, color = At.colors.text)
        }
    }
}

/** The connection and its buttons, without loading. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun DriveBody(
    d: DriveLink,
    zone: ZoneId,
    enabled: Boolean,
    asking: Boolean,
    onConnect: () -> Unit,
    onOpen: (String) -> Unit,
    onTest: () -> Unit,
    onRemove: () -> Unit
) {
    val c = At.colors
    when (d.state) {
        "none" -> if (!asking) Banner(stringResource(S.string.drv_none), c.info, icon = AtIcons.Info)
        "broken" -> Banner(stringResource(S.string.drv_broken), c.danger, icon = AtIcons.TriangleAlert)
        "full" -> Banner(stringResource(S.string.drv_full, d.email), c.warn, icon = AtIcons.TriangleAlert)
        else -> d.error?.let { Banner(it, c.warn, icon = AtIcons.TriangleAlert) }
    }
    if (d.connected) {
        RowGroup(
            rows = listOf {
                ListLine(
                    title = d.email,
                    sub = listOfNotNull(d.by, LeadTime.dayTime(d.at, zone)).joinToString(" · ")
                ) {
                    when (d.state) {
                        "ready" -> Pill(stringResource(S.string.drv_ready), c.ok)
                        "broken" -> Pill(stringResource(S.string.drv_stopped), c.danger)
                        "full" -> Pill(stringResource(S.string.drv_full_pill), c.warn)
                        "removing" -> Pill(stringResource(S.string.drv_removing), c.neutral)
                        else -> Pill(stringResource(S.string.drv_working), c.warn)
                    }
                }
            }
        )
        if (d.state != "removing") {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                d.folder?.let { url ->
                    AtButton(stringResource(S.string.drv_open), { onOpen(url) }, kind = ButtonKind.Tonal, compact = true)
                }
                AtButton(stringResource(S.string.drv_test), onTest, kind = ButtonKind.Tonal, enabled = enabled, compact = true)
                AtButton(stringResource(S.string.drv_remove), onRemove, kind = ButtonKind.Outline, enabled = enabled, compact = true)
            }
        }
    }
    val again = d.connected || asking
    AtButton(
        stringResource(if (again) S.string.drv_connect_again else S.string.drv_connect),
        onConnect,
        Modifier.fillMaxWidth(),
        kind = if (d.state == "broken" || !again) ButtonKind.Primary else ButtonKind.Outline,
        icon = AtIcons.Link,
        enabled = enabled && d.state != "removing"
    )
    Text(stringResource(S.string.drv_hint), style = At.type.bodySmall, color = c.textMuted)
}

/** Files on leads: on or off, and who sees the files that others added (D372). */
@Composable
internal fun FilesSettings(cfg: FilesConfig, roles: List<RoleChoice>, people: List<MemberRow>, onChange: (FilesConfig) -> Unit) {
    RowGroup(
        rows = listOf {
            SwitchLine(stringResource(S.string.drv_files), stringResource(S.string.drv_files_d), cfg.on) { onChange(cfg.copy(on = it)) }
        }
    )
    if (cfg.on) {
        CapText(stringResource(S.string.drv_who))
        WhoAccessPicker(cfg.who, roles, people) { onChange(cfg.copy(who = it)) }
        Text(stringResource(S.string.drv_who_d), style = At.type.bodySmall, color = At.colors.textMuted)
    }
}
