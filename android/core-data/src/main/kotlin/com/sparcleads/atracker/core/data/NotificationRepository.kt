package com.sparcleads.atracker.core.data

import com.sparcleads.atracker.core.model.MyPushStatus
import com.sparcleads.atracker.core.model.MyQuietHours
import com.sparcleads.atracker.core.model.Notice
import com.sparcleads.atracker.core.model.NoticeKind
import com.sparcleads.atracker.core.model.NoticePrefs
import com.sparcleads.atracker.core.model.PushHealthRow
import com.sparcleads.atracker.core.model.UnreadCounts
import io.github.jan.supabase.postgrest.postgrest
import io.github.jan.supabase.postgrest.query.Order
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** The inbox and this phone's push registration (RPCs of 20261201000500_notifications.sql). */
class NotificationRepository(private val api: SupabaseRpc, private val devicePrefs: DevicePrefs) {
    suspend fun page(before: String? = null, limit: Int = 50): Result<List<Notice>> = api.rpc(
        "my_notifications",
        buildJsonObject {
            if (before == null) put("p_before", JsonNull) else put("p_before", before)
            put("p_limit", limit)
        }
    )

    suspend fun unreadCounts(): Result<UnreadCounts> = api.rpc("my_unread_counts")

    /** Null marks everything read in the current institution. */
    suspend fun markRead(ids: List<String>?): Result<Unit> = api.rpcUnit(
        "mark_notifications_read",
        buildJsonObject {
            if (ids == null) {
                put("p_ids", JsonNull)
            } else {
                put("p_ids", buildJsonArray { ids.forEach { add(JsonPrimitive(it)) } })
            }
        }
    )

    suspend fun ack(notificationId: String): Result<Unit> = api.rpcUnit("push_ack", buildJsonObject { put("p_id", notificationId) })

    suspend fun sendTestPush(): Result<JsonObject> = api.rpc("send_test_push")

    /** The Notification check's server half: my phones and how my last notification went (§3.7). */
    suspend fun myPushStatus(): Result<MyPushStatus?> = api.rpc("my_push_status")

    /** The institution's quiet hours and my own (D265). */
    suspend fun myQuietHours(): Result<MyQuietHours> = api.rpc("my_quiet_hours")

    /** Sets my own quiet hours ("HH:MM"); nulls clear them. */
    suspend fun setMyQuietHours(start: String?, end: String?): Result<MyQuietHours> = api.rpc(
        "set_my_quiet_hours",
        buildJsonObject {
            put("p_start", start?.let { JsonPrimitive(it) } ?: JsonNull)
            put("p_end", end?.let { JsonPrimitive(it) } ?: JsonNull)
        }
    )

    /** Kinds that can be muted, in order (D274). */
    suspend fun noticeKinds(): Result<List<NoticeKind>> = api.guard {
        api.supabase.postgrest.from("notification_kinds").select { order("sort", Order.ASCENDING) }
            .decodeList<NoticeKind>().filter { it.switchable }
    }

    /** The kinds I muted here; row security returns only my own row. */
    suspend fun myMuted(): Result<Set<String>> = api.guard {
        api.supabase.postgrest.from("notification_prefs").select().decodeList<NoticePrefs>().firstOrNull()?.muted.orEmpty().toSet()
    }

    /** Owners only: the kinds I do not want (`set_my_muted_notifications`). */
    suspend fun setMyMuted(kinds: Set<String>): Result<Unit> = api.rpcUnit(
        "set_my_muted_notifications",
        buildJsonObject { put("p_kinds", buildJsonArray { kinds.sorted().forEach { add(JsonPrimitive(it)) } }) }
    )

    /** Admins: whose phone gets no notifications, and why (§3.8). */
    suspend fun pushHealth(): Result<List<PushHealthRow>> = api.rpc("push_health")

    /** Reports this phone: permission, channel and token (§1.15 §3.6). */
    suspend fun checkIn(
        permissionGranted: Boolean?,
        channelOn: Boolean,
        token: String?,
        tokenError: String?,
        appVersion: String,
        versionCode: Int,
        deviceLabel: String
    ): Result<Unit> {
        token?.let { devicePrefs.setPushToken(it) }
        return api.rpcUnit(
            "push_check_in",
            buildJsonObject {
                put("p_device_id", devicePrefs.deviceId())
                put(
                    "p_permission",
                    if (permissionGranted == null) {
                        "unknown"
                    } else if (permissionGranted) {
                        "granted"
                    } else {
                        "denied"
                    }
                )
                put("p_channel_on", channelOn)
                put("p_token", token ?: devicePrefs.pushToken())
                put("p_app_version", appVersion)
                put("p_version_code", versionCode)
                put("p_device_label", deviceLabel)
                put("p_token_error", tokenError)
            }
        )
    }

    /** Before sign-out (§1.15 §3.9): this phone stops getting this person's pushes. */
    suspend fun forgetThisDevice(): Result<Unit> =
        api.rpcUnit("forget_my_device", buildJsonObject { put("p_device_id", devicePrefs.deviceId()) })
}
