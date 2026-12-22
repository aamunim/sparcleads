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
import com.sparcleads.atracker.core.data.EventStore
import io.github.jan.supabase.auth.auth
import java.util.concurrent.TimeUnit

/** Sends the leads captured at an event without internet, once there is internet (§6.5.4, D319). */
class EventSyncWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val container = (applicationContext as AdmissionTrackerApp).container
        val store = EventStore.get(applicationContext)
        if (store.box.value.waiting.isEmpty()) return Result.success()
        container.supabase.auth.awaitInitialization()
        // no session yet (its refresh needs internet too): try again later
        val me = container.currentUserId() ?: return Result.retry()
        return if (store.send(container.leadRepository, me)) Result.success() else Result.retry()
    }

    companion object {
        private const val NAME = "event-sync"

        fun wake(context: Context) {
            val request = OneTimeWorkRequestBuilder<EventSyncWorker>()
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .setBackoffCriteria(BackoffPolicy.LINEAR, 30, TimeUnit.SECONDS)
                .build()
            WorkManager.getInstance(context).enqueueUniqueWork(NAME, ExistingWorkPolicy.APPEND_OR_REPLACE, request)
        }
    }
}
