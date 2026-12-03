package com.sparcleads.atracker

import android.Manifest
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.CallSync
import com.sparcleads.atracker.core.data.CallSyncState
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.ui.BackButton
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.TextButton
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
                TextButton(onClick = {
                    disclosure = false
                    ask.launch(Manifest.permission.READ_CALL_LOG)
                }) { Text(stringResource(S.string.callsync_allow)) }
            },
            dismissButton = { TextButton(onClick = { disclosure = false }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }

    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                BackButton(onBack)
                Text(stringResource(S.string.callsync_title), style = MaterialTheme.typography.titleLarge)
            }
            Column(Modifier.verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                when {
                    allowed == null -> CircularProgressIndicator()
                    allowed == false -> {
                        Text("🔒 " + stringResource(S.string.callsync_not_allowed_title), style = MaterialTheme.typography.titleMedium)
                        Text(stringResource(S.string.callsync_not_allowed_body))
                    }
                    !granted -> {
                        Text("📞 " + stringResource(S.string.callsync_intro_title), style = MaterialTheme.typography.titleMedium)
                        Text(stringResource(S.string.callsync_intro_body))
                        Text(stringResource(S.string.callsync_privacy), style = MaterialTheme.typography.bodySmall)
                        if (asked) {
                            // denied: Android may not ask again, so offer the app's settings
                            Text(stringResource(S.string.callsync_blocked))
                            OutlinedButton(onClick = {
                                context.startActivity(
                                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + context.packageName))
                                )
                            }) { Text(stringResource(S.string.callsync_open_settings)) }
                            TextButton(onClick = {
                                granted = sync.permissionGranted()
                            }) { Text(stringResource(S.string.callsync_turned_on)) }
                        } else {
                            Button(onClick = { disclosure = true }) { Text(stringResource(S.string.callsync_allow_access)) }
                        }
                    }
                    else -> {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text(stringResource(S.string.callsync_switch), style = MaterialTheme.typography.titleSmall)
                                Text(
                                    stringResource(if (state.enabled) S.string.callsync_on else S.string.callsync_off),
                                    style = MaterialTheme.typography.bodySmall
                                )
                            }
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
                        if (state.enabled) {
                            Text(stringResource(S.string.callsync_last_sync, lastSyncText(state.lastSyncAt)))
                            Text(stringResource(S.string.callsync_waiting, state.queue.size))
                            Text(stringResource(S.string.callsync_directory, directorySize))
                            (message ?: state.lastError)?.let { Text(it, style = MaterialTheme.typography.bodySmall) }
                            Button(enabled = !syncing, onClick = ::syncNow) {
                                Text(stringResource(if (syncing) S.string.callsync_syncing else S.string.callsync_now))
                            }
                        }
                        Text(stringResource(S.string.callsync_privacy), style = MaterialTheme.typography.bodySmall)
                    }
                }
            }
        }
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
