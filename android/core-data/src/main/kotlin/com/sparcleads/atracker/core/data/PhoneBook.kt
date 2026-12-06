package com.sparcleads.atracker.core.data

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.provider.CallLog
import android.provider.ContactsContract
import androidx.core.content.ContextCompat
import com.sparcleads.atracker.core.model.LogCall
import com.sparcleads.atracker.core.model.PhoneEntry
import com.sparcleads.atracker.core.model.PhoneNumbers
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Reads numbers for the Import numbers screen (D224): the call log of the last 30 days and the
 * phonebook. Nothing read here leaves the phone unless the user picks a number and saves it.
 */
class PhoneBook(context: Context) {
    private val context = context.applicationContext

    fun canReadCalls(): Boolean = granted(Manifest.permission.READ_CALL_LOG)

    fun canReadContacts(): Boolean = granted(Manifest.permission.READ_CONTACTS)

    private fun granted(p: String) = ContextCompat.checkSelfPermission(context, p) == PackageManager.PERMISSION_GRANTED

    suspend fun calls(days: Int = 30, max: Int = 2000): List<PhoneEntry> = withContext(Dispatchers.IO) {
        if (!canReadCalls()) return@withContext emptyList()
        val since = System.currentTimeMillis() - days * 24L * 60 * 60 * 1000
        val out = mutableListOf<LogCall>()
        runCatching {
            context.contentResolver.query(
                CallLog.Calls.CONTENT_URI,
                arrayOf(CallLog.Calls.NUMBER, CallLog.Calls.CACHED_NAME, CallLog.Calls.TYPE, CallLog.Calls.DATE, CallLog.Calls.DURATION),
                "${CallLog.Calls.DATE} >= ?",
                arrayOf(since.toString()),
                "${CallLog.Calls.DATE} DESC"
            )?.use { c ->
                while (c.moveToNext() && out.size < max) {
                    out += LogCall(c.getString(0), c.getString(1), c.getInt(2), c.getLong(3), c.getLong(4))
                }
            }
        }
        PhoneNumbers.fromCalls(out)
    }

    suspend fun contacts(max: Int = 5000): List<PhoneEntry> = withContext(Dispatchers.IO) {
        if (!canReadContacts()) return@withContext emptyList()
        val out = mutableListOf<Pair<String, String?>>()
        runCatching {
            context.contentResolver.query(
                ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                arrayOf(ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME, ContactsContract.CommonDataKinds.Phone.NUMBER),
                null,
                null,
                null
            )?.use { c ->
                while (c.moveToNext() && out.size < max) out += (c.getString(0).orEmpty() to c.getString(1))
            }
        }
        PhoneNumbers.fromContacts(out)
    }
}
