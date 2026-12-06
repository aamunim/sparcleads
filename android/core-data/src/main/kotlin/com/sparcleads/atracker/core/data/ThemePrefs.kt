package com.sparcleads.atracker.core.data

import android.content.Context
import android.content.res.Configuration
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Light, dark or the phone's setting, chosen on this phone (D223). Read synchronously so the
 * window gets the right background before the first frame; a change applies at once, no restart.
 */
object ThemePrefs {
    const val SYSTEM = "system"
    const val LIGHT = "light"
    const val DARK = "dark"

    private const val FILE = "theme"
    private const val MODE = "mode"
    private var state: MutableStateFlow<String>? = null

    /** The saved choice, [SYSTEM] when none. */
    fun mode(context: Context): StateFlow<String> = flow(context).asStateFlow()

    fun save(context: Context, mode: String) {
        val m = if (mode == LIGHT || mode == DARK) mode else SYSTEM
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE).edit().putString(MODE, m).apply()
        flow(context).value = m
    }

    /** Whether the app draws dark now, for [mode] and the phone's own night mode. */
    fun isDark(context: Context, mode: String = flow(context).value): Boolean = when (mode) {
        DARK -> true
        LIGHT -> false
        else -> (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
    }

    @Synchronized
    private fun flow(context: Context): MutableStateFlow<String> = state ?: MutableStateFlow(
        context.applicationContext.getSharedPreferences(FILE, Context.MODE_PRIVATE).getString(MODE, null) ?: SYSTEM
    ).also { state = it }
}
