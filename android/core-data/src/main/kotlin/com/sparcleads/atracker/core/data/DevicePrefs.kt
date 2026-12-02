package com.sparcleads.atracker.core.data

import android.content.Context
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import java.util.UUID
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map

private val Context.devicePrefs by preferencesDataStore(name = "device")

/** Per-device memory: the last institution (§1.29.5), the install id and the push token (§1.15 §3.6). */
class DevicePrefs(private val context: Context) {
    private val lastInstitution = stringPreferencesKey("last_institution_id")
    private val deviceIdKey = stringPreferencesKey("device_id")
    private val pushTokenKey = stringPreferencesKey("push_token")

    /** A random id for this install, used for push and "signed-in devices" (§1.15 §3.9). */
    suspend fun deviceId(): String {
        context.devicePrefs.data.map { it[deviceIdKey] }.first()?.let { return it }
        val id = UUID.randomUUID().toString()
        context.devicePrefs.edit { it[deviceIdKey] = id }
        return id
    }

    suspend fun pushToken(): String? = context.devicePrefs.data.map { it[pushTokenKey] }.first()

    suspend fun setPushToken(token: String?) {
        context.devicePrefs.edit { if (token == null) it.remove(pushTokenKey) else it[pushTokenKey] = token }
    }

    suspend fun lastInstitutionId(): String? = context.devicePrefs.data.map { it[lastInstitution] }.first()

    suspend fun setLastInstitutionId(id: String?) {
        context.devicePrefs.edit { if (id == null) it.remove(lastInstitution) else it[lastInstitution] = id }
    }
}
