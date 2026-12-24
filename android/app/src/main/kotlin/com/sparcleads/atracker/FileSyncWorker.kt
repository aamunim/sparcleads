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
import com.sparcleads.atracker.core.data.FileStore
import io.github.jan.supabase.auth.auth
import java.util.concurrent.TimeUnit

/** Sends files for leads from the phone once there is internet, also after the app was closed (§2.45, D375). */
class FileSyncWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val container = (applicationContext as AdmissionTrackerApp).container
        val store = FileStore.get(applicationContext)
        if (store.waiting.value.none { it.error == null }) return Result.success()
        container.supabase.auth.awaitInitialization()
        // no session yet (its refresh needs internet too): try again later
        val me = container.currentUserId() ?: return Result.retry()
        return if (store.send(container.leadRepository, me)) Result.success() else Result.retry()
    }

    companion object {
        private const val NAME = "file-sync"

        fun wake(context: Context) {
            val request = OneTimeWorkRequestBuilder<FileSyncWorker>()
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .setBackoffCriteria(BackoffPolicy.LINEAR, 30, TimeUnit.SECONDS)
                .build()
            // after a failed try the old job sleeps longer and longer: a new one starts at once, but never cuts off a file on its way
            val policy = if (FileStore.get(context).busy) ExistingWorkPolicy.APPEND_OR_REPLACE else ExistingWorkPolicy.REPLACE
            WorkManager.getInstance(context).enqueueUniqueWork(NAME, policy, request)
        }
    }
}
