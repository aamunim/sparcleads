package com.sparcleads.atracker.core.data

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.provider.CallLog
import com.sparcleads.atracker.core.model.PendingCall
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Keeps a placed call on the phone until its result is written (D276; from the list too, D281). */
object PendingCallStore {
    private const val FILE = "pending_call"

    private fun prefs(context: Context) = context.applicationContext.getSharedPreferences(FILE, Context.MODE_PRIVATE)

    fun start(context: Context, leadId: String, number: String?, source: String = PendingCall.SOURCE_LEAD) {
        prefs(context).edit()
            .putString("lead", leadId)
            .putString("source", source)
            .putString("number", number)
            .putLong("at", System.currentTimeMillis())
            .putBoolean("left", false)
            .apply()
    }

    /** The app went to the background while a call was pending. */
    fun markLeft(context: Context) {
        val p = prefs(context)
        if (p.contains("lead")) p.edit().putBoolean("left", true).apply()
    }

    fun get(context: Context): PendingCall? {
        val p = prefs(context)
        val lead = p.getString("lead", null) ?: return null
        val call = PendingCall(
            lead,
            p.getString("number", null),
            p.getLong("at", 0L),
            p.getBoolean("left", false),
            p.getString("source", null) ?: PendingCall.SOURCE_LEAD
        )
        if (call.expired(System.currentTimeMillis())) {
            clear(context)
            return null
        }
        return call
    }

    fun clear(context: Context) {
        prefs(context).edit().clear().apply()
    }

    /**
     * The real length of the call from the phone's call log, when the app may read it: the newest
     * outgoing call to the number since the call was placed. Null when unknown.
     */
    suspend fun loggedSeconds(context: Context, call: PendingCall): Int? = withContext(Dispatchers.IO) {
        if (context.checkSelfPermission(Manifest.permission.READ_CALL_LOG) != PackageManager.PERMISSION_GRANTED) return@withContext null
        try {
            context.contentResolver.query(
                CallLog.Calls.CONTENT_URI,
                arrayOf(CallLog.Calls.NUMBER, CallLog.Calls.DURATION, CallLog.Calls.TYPE),
                "${CallLog.Calls.DATE} >= ?",
                arrayOf((call.startedAt - 5_000).toString()),
                "${CallLog.Calls.DATE} DESC"
            )?.use { c ->
                while (c.moveToNext()) {
                    if (c.getInt(2) == CallLog.Calls.OUTGOING_TYPE && PendingCall.sameNumber(c.getString(0), call.number)) {
                        return@withContext c.getInt(1)
                    }
                }
            }
            null
        } catch (e: SecurityException) {
            null
        }
    }
}
