package com.sparcleads.atracker

import android.Manifest
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.CallSync
import com.sparcleads.atracker.core.data.CallSyncState
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.RowGroup
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.launch

/**
 * More → Call log sync (§5.7 of the calls area): not allowed, permission (with the Google Play
 * disclosure first), and the settings view with status and Sync now.
 */
@Composable
fun CallSyncScreen(sync: CallSync, onBack: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var allowed by remember { mutableStateOf<Boolean?>(null) }
    var granted by remember { mutableStateOf(sync.permissionGranted()) }
    var state by remember { mutableStateOf(CallSyncState()) }
    var directorySize by remember { mutableIntStateOf(0) }
    var disclosure by remember { mutableStateOf(false) }
    var asked by remember { mutableStateOf(false) }
    var syncing by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = onBack)

    suspend fun reload() {
        state = sync.state()
        directorySize = sync.directory().size
    }

    fun syncNow() {
        syncing = true
        scope.launch {
            val info = context.packageManager.getPackageInfo(context.packageName, 0)
            message = sync.syncNow(info.versionName ?: "", "${Build.MANUFACTURER} ${Build.MODEL}".trim()).fold(
                { r ->
                    if (r.added + r.matched == 0) {
                        context.getString(S.string.callsync_nothing_new)
                    } else {
                        context.getString(S.string.callsync_result, r.added, r.matched)
                    }
                },
                { context.getString(S.string.callsync_kept) }
            )
            reload()
            syncing = false
        }
    }

    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        granted = ok
        asked = true
        if (ok) {
            scope.launch {
                sync.setEnabled(true)
                CallSyncWorker.schedule(context)
                reload()
                syncNow()
            }
        }
    }

    LaunchedEffect(Unit) {
        allowed = sync.allowed().getOrDefault(false)
        // the admin turned it off for this person: capture stops on this phone too
        if (allowed == false && sync.state().enabled) {
            sync.setEnabled(false)
            CallSyncWorker.cancel(context)
        }
        reload()
    }

    if (disclosure) {
        AlertDialog(
            onDismissRequest = { disclosure = false },
            title = { Text(stringResource(S.string.callsync_disclosure_title)) },
            text = { Text(stringResource(S.string.callsync_disclosure_body)) },
            confirmButton = {
                Button(onClick = {
                    disclosure = false
                    ask.launch(Manifest.permission.READ_CALL_LOG)
                }) { Text(stringResource(S.string.callsync_allow)) }
            },
            dismissButton = { OutlinedButton(onClick = { disclosure = false }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }

    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.callsync_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            when {
                allowed == null -> Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator()
                }
                allowed == false -> EmptyState(
                    stringResource(S.string.callsync_not_allowed_title),
                    body = stringResource(S.string.callsync_not_allowed_body),
                    icon = AtIcons.Lock
                )
                !granted -> {
                    Banner(
                        stringResource(S.string.callsync_intro_body),
                        c.info,
                        icon = AtIcons.PhoneCall,
                        title = stringResource(S.string.callsync_intro_title)
                    )
                    RowGroup(
                        rows = listOf<@Composable () -> Unit>(
                            {
                                StepLine(
                                    1,
                                    stringResource(S.string.callsync_allow_access),
                                    stringResource(S.string.callsync_privacy),
                                    done = false
                                )
                            }
                        )
                    )
                    if (asked) {
                        // denied: Android may not ask again, so offer the app's settings
                        Banner(stringResource(S.string.callsync_blocked), c.warn, icon = AtIcons.TriangleAlert)
                    }
                }
                else -> {
                    RowGroup(
                        rows = listOf<@Composable () -> Unit>(
                            { StepLine(1, stringResource(S.string.callsync_allow_access), null, done = true) }
                        )
                    )
                    RowGroup(
                        rows = buildList<@Composable () -> Unit> {
                            add {
                                ListLine(
                                    stringResource(S.string.callsync_switch),
                                    stringResource(if (state.enabled) S.string.callsync_on else S.string.callsync_off)
                                ) {
                                    Switch(state.enabled, onCheckedChange = { on ->
                                        scope.launch {
                                            sync.setEnabled(on)
                                            if (on) {
                                                CallSyncWorker.schedule(context)
                                                reload()
                                                syncNow()
                                            } else {
                                                CallSyncWorker.cancel(context)
                                                reload()
                                            }
                                        }
                                    })
                                }
                            }
                            if (state.enabled) {
                                add { InfoLine(stringResource(S.string.callsync_last_sync_label), lastSyncText(state.lastSyncAt)) }
                                add { InfoLine(stringResource(S.string.callsync_waiting_label), "${state.queue.size}") }
                                add { InfoLine(stringResource(S.string.callsync_directory_label), "$directorySize") }
                            }
                        }
                    )
                    if (state.enabled) (message ?: state.lastError)?.let { Banner(it, c.neutral, icon = AtIcons.RefreshCw) }
                    Text(stringResource(S.string.callsync_privacy), style = At.type.bodySmall, color = c.textMuted)
                }
            }
        }
        when {
            allowed == true && !granted -> BottomActionBar {
                if (asked) {
                    AtButton(stringResource(S.string.callsync_turned_on), {
                        granted = sync.permissionGranted()
                    }, Modifier.weight(1f), kind = ButtonKind.Outline)
                    AtButton(
                        stringResource(S.string.callsync_open_settings),
                        {
                            context.startActivity(
                                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + context.packageName))
                            )
                        },
                        Modifier.weight(1f)
                    )
                } else {
                    AtButton(stringResource(S.string.callsync_allow_access), { disclosure = true }, Modifier.weight(1f))
                }
            }
            allowed == true && state.enabled -> BottomActionBar {
                AtButton(
                    stringResource(if (syncing) S.string.callsync_syncing else S.string.callsync_now),
                    ::syncNow,
                    Modifier.weight(1f),
                    icon = AtIcons.RefreshCw,
                    enabled = !syncing
                )
            }
        }
    }
}

@Composable
private fun StepLine(n: Int, title: String, sub: String?, done: Boolean) {
    val c = At.colors
    ListLine(
        title = title,
        sub = sub ?: if (done) stringResource(S.string.callsync_done) else null,
        leading = {
            Box(
                Modifier.size(26.dp).clip(CircleShape)
                    .background(if (done) c.ok.fg else c.surface)
                    .border(2.dp, if (done) c.ok.fg else c.warn.strong, CircleShape),
                contentAlignment = Alignment.Center
            ) {
                if (done) {
                    Icon(AtIcons.Check, contentDescription = null, tint = Color.White, modifier = Modifier.size(14.dp))
                } else {
                    Text("$n", style = At.type.cap, color = c.warn.fg)
                }
            }
        }
    )
}

@Composable
private fun InfoLine(label: String, value: String) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(label, style = At.type.body, color = At.colors.textBody, modifier = Modifier.weight(1f))
        Text(value, style = At.type.name, color = At.colors.text)
    }
}

@Composable
private fun lastSyncText(at: String?): String {
    val t = at?.let { runCatching { Instant.parse(it) }.getOrNull() } ?: return stringResource(S.string.callsync_never)
    val min = Duration.between(t, Instant.now()).toMinutes()
    return when {
        min < 1 -> stringResource(S.string.ago_just_now)
        min < 60 -> stringResource(S.string.ago_minutes, min.toInt())
        else -> stringResource(S.string.callsync_hours_ago, (min / 60).toInt())
    }
}
