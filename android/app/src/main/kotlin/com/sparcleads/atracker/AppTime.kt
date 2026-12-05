package com.sparcleads.atracker

import android.os.Build
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.model.AppTimeCounter
import com.sparcleads.atracker.core.model.AppTimeReport
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch

/** The time of the newest touch anywhere in the app (MainActivity.dispatchTouchEvent). */
object TouchClock {
    val last = MutableStateFlow(0L)

    fun touch() {
        last.value = System.currentTimeMillis()
    }
}

/**
 * Counts app time while an institution is open (§4.1 4.2): reports at the start, every 5 minutes and at
 * the stop. Reports that fail wait in memory (newest per session, at most 50) and go with the next one.
 */
@Composable
fun TrackAppTime(institutionId: String, leads: LeadRepository) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val counter = remember(institutionId) { AppTimeCounter() }
    val waiting = remember(institutionId) { LinkedHashMap<String, AppTimeReport>() }
    val label = remember { "${Build.MANUFACTURER} ${Build.MODEL}".trim() }
    val version = remember {
        runCatching { context.packageManager.getPackageInfo(context.packageName, 0).versionName }.getOrNull().orEmpty()
    }

    fun send(r: AppTimeReport?) {
        if (r == null) return
        waiting.remove(r.id)
        waiting[r.id] = r
        while (waiting.size > 50) waiting.remove(waiting.keys.first())
        scope.launch {
            waiting.values.toList().forEach { x ->
                leads.reportAppTime(x, label, version).onSuccess { idle ->
                    if (waiting[x.id] == x) waiting.remove(x.id)
                    idle?.let { counter.idleMs = it * 60_000L }
                }
            }
        }
    }

    val lifecycle = LocalLifecycleOwner.current.lifecycle
    DisposableEffect(lifecycle, institutionId) {
        val observer = LifecycleEventObserver { _, event ->
            val now = System.currentTimeMillis()
            when (event) {
                Lifecycle.Event.ON_START -> send(counter.touch(now))
                Lifecycle.Event.ON_STOP -> send(counter.stop(now))
                else -> Unit
            }
        }
        lifecycle.addObserver(observer)
        onDispose {
            lifecycle.removeObserver(observer)
            send(counter.stop(System.currentTimeMillis()))
        }
    }
    // touches: a new session after an idle stop, else they keep the session alive
    LaunchedEffect(institutionId) {
        TouchClock.last.collect { t ->
            if (t > 0 && lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) send(counter.touch(t))
        }
    }
    // the 15-second tick and the 5-minute report
    LaunchedEffect(institutionId) {
        var sinceReport = 0
        while (true) {
            delay(15_000)
            val ended = counter.tick(System.currentTimeMillis())
            if (ended != null) {
                send(ended)
                sinceReport = 0
            } else if (counter.running && ++sinceReport >= 20) {
                send(counter.current())
                sinceReport = 0
            }
        }
    }
}
