package com.sparcleads.atracker.core.data

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * How the Leads and Students lists look (§1.20 APP row, D227): "new" cards or "classic" dense rows.
 * The choice lives on the profile (`set_my_list_design`); this copy on the phone draws the first
 * frame without waiting, and is refreshed from `my_profile()`.
 */
object ListDesignPrefs {
    const val NEW = "new"
    const val CLASSIC = "classic"

    private const val FILE = "list_design"
    private const val KEY = "design"
    private var state: MutableStateFlow<String>? = null

    fun design(context: Context): StateFlow<String> = flow(context).asStateFlow()

    fun save(context: Context, design: String?) {
        val d = if (design == CLASSIC) CLASSIC else NEW
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE).edit().putString(KEY, d).apply()
        flow(context).value = d
    }

    @Synchronized
    private fun flow(context: Context): MutableStateFlow<String> = state ?: MutableStateFlow(
        context.applicationContext.getSharedPreferences(FILE, Context.MODE_PRIVATE).getString(KEY, null) ?: NEW
    ).also { state = it }
}
