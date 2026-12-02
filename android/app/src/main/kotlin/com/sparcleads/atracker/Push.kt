package com.sparcleads.atracker

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.messaging.FirebaseMessaging
import com.sparcleads.atracker.core.data.NotificationRepository
import com.sparcleads.atracker.core.i18n.R as S
import kotlin.coroutines.resume
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Phone push setup (spec §1.15 §3.6 with the FCM additions): channels, Firebase without
 * google-services.json (options from the build), the FCM token and the check-in.
 */
object Push {
    const val CHANNEL_LEADS = "leads"
    const val CHANNEL_URGENT = "urgent"
    const val CHANNEL_SECURITY = "security"
    const val CHANNEL_SYSTEM = "system"
    const val CHANNEL_CALLS_AFTER = "lead_calls_after"

    val configured: Boolean
        get() = BuildConfig.FIREBASEAPIKEY.isNotBlank() && BuildConfig.FIREBASEAPPID.isNotBlank() &&
            BuildConfig.FIREBASEPROJECTID.isNotBlank() && BuildConfig.FIREBASESENDERID.isNotBlank()

    fun init(context: Context) {
        createChannels(context)
        if (!configured || FirebaseApp.getApps(context).isNotEmpty()) return
        FirebaseApp.initializeApp(
            context,
            FirebaseOptions.Builder()
                .setApiKey(BuildConfig.FIREBASEAPIKEY)
                .setApplicationId(BuildConfig.FIREBASEAPPID)
                .setProjectId(BuildConfig.FIREBASEPROJECTID)
                .setGcmSenderId(BuildConfig.FIREBASESENDERID)
                .build()
        )
    }

    private fun createChannels(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        fun channel(id: String, name: Int, importance: Int) = NotificationChannel(id, context.getString(name), importance).apply {
            lockscreenVisibility = android.app.Notification.VISIBILITY_PRIVATE
        }
        manager.createNotificationChannels(
            listOf(
                channel(CHANNEL_LEADS, S.string.channel_leads, NotificationManager.IMPORTANCE_HIGH),
                channel(CHANNEL_URGENT, S.string.channel_urgent, NotificationManager.IMPORTANCE_HIGH),
                channel(CHANNEL_SECURITY, S.string.channel_security, NotificationManager.IMPORTANCE_HIGH),
                channel(CHANNEL_SYSTEM, S.string.channel_system, NotificationManager.IMPORTANCE_DEFAULT),
                channel(CHANNEL_CALLS_AFTER, S.string.channel_calls_after, NotificationManager.IMPORTANCE_DEFAULT)
            )
        )
    }

    /** Android 13+ asks; older versions allow unless the person switched notifications off. */
    fun permissionGranted(context: Context): Boolean {
        val runtime = Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        return runtime && NotificationManagerCompat.from(context).areNotificationsEnabled()
    }

    fun channelOn(context: Context): Boolean {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return true
        return manager.getNotificationChannel(CHANNEL_LEADS)?.importance != NotificationManager.IMPORTANCE_NONE
    }

    /** The FCM token, 20 s at most (§1.15 additions). Null when push is not set up. */
    suspend fun token(): Pair<String?, String?> {
        if (!configured) return null to "not_configured"
        val token = withTimeoutOrNull(20_000) {
            suspendCancellableCoroutine { cont ->
                FirebaseMessaging.getInstance().token.addOnCompleteListener { task ->
                    cont.resume(if (task.isSuccessful) task.result else null)
                }
            }
        }
        return token to if (token == null) "token_unavailable" else null
    }

    /** Reports this phone to the server; called after entering an institution and on a new token. */
    suspend fun checkIn(context: Context, repo: NotificationRepository, newToken: String? = null) {
        val (token, error) = if (newToken != null) newToken to null else token()
        val info = context.packageManager.getPackageInfo(context.packageName, 0)

        @Suppress("DEPRECATION")
        val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode.toInt() else info.versionCode
        repo.checkIn(
            permissionGranted = permissionGranted(context),
            channelOn = channelOn(context),
            token = token,
            tokenError = error,
            appVersion = info.versionName ?: "",
            versionCode = versionCode,
            deviceLabel = "${Build.MANUFACTURER} ${Build.MODEL}".trim()
        )
    }
}
