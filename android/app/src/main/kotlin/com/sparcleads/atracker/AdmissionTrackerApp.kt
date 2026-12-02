package com.sparcleads.atracker

import android.app.Application
import com.sparcleads.atracker.core.data.AppContainer

class AdmissionTrackerApp : Application() {
    val container: AppContainer by lazy { AppContainer(this) }

    override fun onCreate() {
        super.onCreate()
        Push.init(this)
    }
}
