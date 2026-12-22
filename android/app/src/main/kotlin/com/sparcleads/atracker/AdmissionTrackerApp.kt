package com.sparcleads.atracker

import android.app.Application
import com.sparcleads.atracker.core.data.AppContainer
import com.sparcleads.atracker.core.data.CrashReporter
import com.sparcleads.atracker.core.data.EventStore

class AdmissionTrackerApp : Application() {
    val container: AppContainer by lazy { AppContainer(this) }

    override fun onCreate() {
        super.onCreate()
        val version = runCatching { packageManager.getPackageInfo(packageName, 0).versionName }.getOrNull() ?: "?"
        CrashReporter.install(this, version)
        Push.init(this)
        EventStore.wake = EventSyncWorker::wake
    }
}
