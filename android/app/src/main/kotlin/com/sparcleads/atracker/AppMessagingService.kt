package com.sparcleads.atracker

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.Intent
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/** Receives FCM messages: shows them while the app is open and confirms delivery (push_ack). */
class AppMessagingService : FirebaseMessagingService() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val container get() = (application as AdmissionTrackerApp).container

    override fun onNewToken(token: String) {
        scope.launch { runCatching { Push.checkIn(applicationContext, container.notificationRepository, token) } }
    }

    @SuppressLint("MissingPermission") // checked with Push.permissionGranted
    override fun onMessageReceived(message: RemoteMessage) {
        val id = message.data["notification_id"]
        if (id != null) scope.launch { container.notificationRepository.ack(id) }
        val n = message.notification ?: return
        if (!Push.permissionGranted(this)) return
        val open = PendingIntent.getActivity(
            this,
            id.hashCode(),
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra(EXTRA_NOTIFICATION_ID, id)
                .putExtra(MainActivity.EXTRA_PAYLOAD, message.data["payload"]),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val shown = NotificationCompat.Builder(this, n.channelId ?: Push.CHANNEL_LEADS)
            .setSmallIcon(android.R.drawable.stat_notify_chat)
            .setContentTitle(n.title)
            .setContentText(n.body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(n.body))
            .setAutoCancel(true)
            .setContentIntent(open)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .build()
        NotificationManagerCompat.from(this).notify(id.hashCode(), shown)
    }

    companion object {
        const val EXTRA_NOTIFICATION_ID = "notification_id"
    }
}
