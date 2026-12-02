package com.sparcleads.atracker

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.CallFormat
import com.sparcleads.atracker.core.model.DirectoryEntry
import com.sparcleads.atracker.core.model.QueuedCall
import java.util.concurrent.TimeUnit

/**
 * Call-log sync in the background (§5.2–5.3 of the calls area): a safety job every 15 minutes and
 * one on demand. It reads new calls (offline too), offers the after-call note for lead calls of the
 * last 15 minutes, then sends the waiting calls when there is internet.
 */
class CallSyncWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val app = applicationContext as AdmissionTrackerApp
        val sync = app.container.callSync
        if (!sync.state().enabled) return Result.success()
        sync.capture()
        notifyRecent(sync.recentLeadCalls())
        val info = applicationContext.packageManager.getPackageInfo(applicationContext.packageName, 0)
        return sync.syncNow(info.versionName ?: "", "${Build.MANUFACTURER} ${Build.MODEL}".trim())
            .fold({ Result.success() }, { if (runAttemptCount < 3) Result.retry() else Result.success() })
    }

    /** "📞 Rahim · 2m 15s — Tap to add a note" or "📵 Missed call: Rahim" (§5.2 after-call notification). */
    @SuppressLint("MissingPermission") // checked with Push.permissionGranted
    private fun notifyRecent(
        calls: List<Pair<com.sparcleads.atracker.core.model.QueuedCall, com.sparcleads.atracker.core.model.DirectoryEntry>>
    ) {
        if (!Push.permissionGranted(applicationContext)) return
        val ctx = applicationContext
        calls.forEach { (call, lead) ->
            val missed = call.direction == "missed" || call.direction == "rejected"
            val open = PendingIntent.getActivity(
                ctx,
                lead.leadId.hashCode(),
                Intent(ctx, MainActivity::class.java)
                    .putExtra(MainActivity.EXTRA_LEAD_ID, lead.leadId)
                    .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val title = if (missed) {
                ctx.getString(S.string.after_call_missed, lead.name)
            } else {
                "📞 " + lead.name + (CallFormat.duration(call.durationSec.takeIf { it > 0 })?.let { " · $it" } ?: "")
            }
            val text = ctx.getString(
                when {
                    missed -> S.string.after_call_missed_text
                    call.durationSec == 0 -> S.string.after_call_not_answered
                    else -> S.string.after_call_add_note
                }
            )
            val n = NotificationCompat.Builder(ctx, Push.CHANNEL_CALLS_AFTER)
                .setSmallIcon(android.R.drawable.sym_call_outgoing)
                .setContentTitle(title)
                .setContentText(text)
                .setSubText(listOfNotNull(lead.stage, lead.course).joinToString(" · ").ifBlank { null })
                .setAutoCancel(true)
                .setContentIntent(open)
                .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
                .build()
            runCatching { NotificationManagerCompat.from(ctx).notify(("call:" + call.id).hashCode(), n) }
        }
    }

    companion object {
        private const val PERIODIC = "call-sync-periodic"
        private const val NOW = "call-sync-now"

        /** Every 15 minutes while sync is on (the shortest period Android allows). */
        fun schedule(context: Context) {
            val request = PeriodicWorkRequestBuilder<CallSyncWorker>(15, TimeUnit.MINUTES).build()
            WorkManager.getInstance(context).enqueueUniquePeriodicWork(PERIODIC, ExistingPeriodicWorkPolicy.KEEP, request)
        }

        /** A run now, sent when there is internet. */
        fun runNow(context: Context) {
            val request = OneTimeWorkRequestBuilder<CallSyncWorker>()
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .build()
            WorkManager.getInstance(context).enqueueUniqueWork(NOW, ExistingWorkPolicy.REPLACE, request)
        }

        fun cancel(context: Context) {
            WorkManager.getInstance(context).cancelUniqueWork(PERIODIC)
            WorkManager.getInstance(context).cancelUniqueWork(NOW)
        }
    }
}
