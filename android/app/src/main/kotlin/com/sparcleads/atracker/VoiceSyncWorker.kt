package com.sparcleads.atracker

import android.content.Context
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.sparcleads.atracker.core.data.VoiceStore
import io.github.jan.supabase.auth.auth
import java.util.concurrent.TimeUnit

/** Sends voice notes from the phone, once there is internet (§2.44, D369). */
class VoiceSyncWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val container = (applicationContext as AdmissionTrackerApp).container
        val store = VoiceStore.get(applicationContext)
        if (store.waiting.value.none { it.error == null }) return Result.success()
        container.supabase.auth.awaitInitialization()
        // no session yet (its refresh needs internet too): try again later
        val me = container.currentUserId() ?: return Result.retry()
        return if (store.send(container.leadRepository, me)) Result.success() else Result.retry()
    }

    companion object {
        private const val NAME = "voice-sync"

        fun wake(context: Context) {
            val request = OneTimeWorkRequestBuilder<VoiceSyncWorker>()
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .setBackoffCriteria(BackoffPolicy.LINEAR, 30, TimeUnit.SECONDS)
                .build()
            WorkManager.getInstance(context).enqueueUniqueWork(NAME, ExistingWorkPolicy.APPEND_OR_REPLACE, request)
        }
    }
}
