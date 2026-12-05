package com.sparcleads.atracker.core.model

import java.time.Duration
import java.time.Instant
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
data class SyncNudgeInfo(
    @SerialName("created_at") val createdAt: String? = null,
    @SerialName("seen_at") val seenAt: String? = null,
    val open: Boolean = false
)

/** One person × phone in Sync health (`call_sync_health`, §5.3 5.8). */
@Serializable
data class SyncHealthRow(
    @SerialName("user_id") val userId: String,
    val name: String = "",
    val role: String = "",
    @SerialName("team_lead") val teamLead: String? = null,
    val allowed: Boolean = true,
    val required: Boolean = false,
    @SerialName("device_id") val deviceId: String? = null,
    @SerialName("device_label") val deviceLabel: String? = null,
    @SerialName("app_version") val appVersion: String? = null,
    val permission: String? = null,
    val enabled: Boolean? = null,
    @SerialName("sim_label") val simLabel: String? = null,
    val waiting: Int? = null,
    @SerialName("last_sync_at") val lastSyncAt: String? = null,
    @SerialName("last_error") val lastError: String? = null,
    @SerialName("reported_at") val reportedAt: String? = null,
    @SerialName("calls_today") val callsToday: Int = 0,
    @SerialName("last_phone_call") val lastPhoneCall: String? = null,
    val nudge: SyncNudgeInfo? = null
)

@Serializable
data class SyncHealth(
    @SerialName("can_remind") val canRemind: Boolean = false,
    @SerialName("can_require") val canRequire: Boolean = false,
    val rows: List<SyncHealthRow> = emptyList()
)

@Serializable
data class SyncNudge(
    val id: String,
    val reason: String = "late",
    val message: String? = null,
    @SerialName("created_at") val createdAt: String? = null,
    val seen: Boolean = false,
    val by: String? = null
)

@Serializable
data class OpenNudge(val required: Boolean = false, val nudge: SyncNudge? = null)

@Serializable
data class NudgeResult(val sent: Int = 0, val cooldown: Int = 0, @SerialName("not_allowed") val notAllowed: Int = 0)

/** The status of one row, worked out on the phone like §5.8 says. */
object SyncStatus {
    const val PROBLEM = "problem"
    const val LATE = "late"
    const val NOT_SET_UP = "not_set_up"
    const val OK = "ok"
    const val NOT_ALLOWED = "not_allowed"

    /** The status and the problems to list: "off", "permission", "error:<text>", "never", "late:<hours>", "waiting:<n>". */
    fun of(r: SyncHealthRow, now: Instant, lastSync: Instant?): Pair<String, List<String>> {
        if (!r.allowed) return NOT_ALLOWED to emptyList()
        if (r.deviceId == null) return NOT_SET_UP to emptyList()
        val red = buildList {
            if (r.enabled == false) add("off")
            if (r.permission != null && r.permission != "granted") add("permission")
            r.lastError?.takeIf { it.isNotBlank() }?.let { add("error:$it") }
        }
        if (red.isNotEmpty()) return PROBLEM to red
        val amber = buildList {
            if (lastSync == null) {
                add("never")
            } else {
                val h = Duration.between(lastSync, now).toHours()
                if (h > 24) add("late:$h")
            }
            if ((r.waiting ?: 0) >= 20) add("waiting:${r.waiting}")
        }
        return if (amber.isNotEmpty()) LATE to amber else OK to emptyList()
    }

    /** Problem → late → not set up → ok → not allowed, then by name. */
    fun order(status: String) = when (status) {
        PROBLEM -> 0
        LATE -> 1
        NOT_SET_UP -> 2
        OK -> 3
        else -> 4
    }
}
