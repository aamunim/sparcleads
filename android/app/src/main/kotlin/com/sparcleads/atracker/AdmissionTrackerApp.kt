package com.sparcleads.atracker

import android.app.Application
import com.sparcleads.atracker.core.data.AppContainer
import com.sparcleads.atracker.core.data.CrashReporter
import com.sparcleads.atracker.core.data.ErrorTexts
import com.sparcleads.atracker.core.data.EventStore
import com.sparcleads.atracker.core.data.FileStore
import com.sparcleads.atracker.core.data.LocalePrefs
import com.sparcleads.atracker.core.data.VoiceStore
import com.sparcleads.atracker.core.i18n.R as S

class AdmissionTrackerApp : Application() {
    val container: AppContainer by lazy { AppContainer(this) }

    override fun onCreate() {
        super.onCreate()
        val version = runCatching { packageManager.getPackageInfo(packageName, 0).versionName }.getOrNull() ?: "?"
        CrashReporter.install(this, version)
        Push.init(this)
        EventStore.wake = EventSyncWorker::wake
        VoiceStore.wake = VoiceSyncWorker::wake
        FileStore.wake = FileSyncWorker::wake
        ErrorTexts.connection = { LocalePrefs.wrap(this).getString(S.string.error_connection) }
        ErrorTexts.unreadable = { LocalePrefs.wrap(this).getString(S.string.error_unreadable) }
    }
}
