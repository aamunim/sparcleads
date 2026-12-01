package com.sparcleads.atracker.core.data

import android.content.Context
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map

private val Context.devicePrefs by preferencesDataStore(name = "device")

/** Per-device memory (§1.29.5): the last institution, so the app opens there. */
@Singleton
class DevicePrefs @Inject constructor(@ApplicationContext private val context: Context) {
    private val lastInstitution = stringPreferencesKey("last_institution_id")

    suspend fun lastInstitutionId(): String? = context.devicePrefs.data.map { it[lastInstitution] }.first()

    suspend fun setLastInstitutionId(id: String?) {
        context.devicePrefs.edit { if (id == null) it.remove(lastInstitution) else it[lastInstitution] = id }
    }
}
