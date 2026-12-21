package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** A phone's last self-report (`push_devices`, §1.15 §3.6). */
@Serializable
data class PushDevice(
    @SerialName("device_id") val deviceId: String? = null,
    val label: String? = null,
    val platform: String = "android",
    @SerialName("app_version") val appVersion: String? = null,
    @SerialName("version_code") val versionCode: Int? = null,
    val permission: String = "unknown",
    @SerialName("channel_on") val channelOn: Boolean = true,
    @SerialName("has_token") val hasToken: Boolean = false,
    @SerialName("token_error") val tokenError: String? = null,
    @SerialName("checked_at") val checkedAt: String? = null
)

/** How one notification went: `accepted`, `delivered`, `partly`, `failed`, `no_device` or `no_push_service`. */
@Serializable
data class PushLast(val kind: String? = null, val status: String, val at: String? = null)

/** `my_push_status()`: the Notification check's server half (§1.15 §3.7). */
@Serializable
data class MyPushStatus(
    val phones: Int = 0,
    val devices: List<PushDevice> = emptyList(),
    val last: PushLast? = null,
    @SerialName("last_test") val lastTest: PushLast? = null,
    @SerialName("last_error") val lastError: String? = null
)

@Serializable
data class PushWeek(val sent: Int = 0, val ok: Int = 0, val failed: Int = 0, @SerialName("no_device") val noDevice: Int = 0)

/** One row of `push_health()` (§1.15 §3.8). */
@Serializable
data class PushHealthRow(
    @SerialName("user_id") val userId: String,
    val name: String? = null,
    @SerialName("role_key") val roleKey: String = "",
    val tokens: Int = 0,
    @SerialName("last_ok_at") val lastOkAt: String? = null,
    @SerialName("last_error") val lastError: String? = null,
    val devices: List<PushDevice> = emptyList(),
    @SerialName("last_push") val lastPush: PushLast? = null,
    val week: PushWeek = PushWeek(),
    @SerialName("app_open_at") val appOpenAt: String? = null
)

/** The push health verdict, worked out on the phone (§3.8), worst first. */
enum class PushVerdict { BLOCKED, CHANNEL_OFF, OLD_APP, NOT_REGISTERED, NO_TOKEN, FAILING, SOME_FAIL, OK }

object PushRules {
    private val delivered = setOf("accepted", "delivered")

    fun verdict(r: PushHealthRow): PushVerdict {
        val d = r.devices
        return when {
            d.isNotEmpty() && d.none { it.permission == "granted" } && d.any { it.permission == "denied" } -> PushVerdict.BLOCKED
            d.isNotEmpty() && d.none { it.channelOn } -> PushVerdict.CHANNEL_OFF
            r.tokens == 0 && d.any { it.tokenError?.contains("firebase", ignoreCase = true) == true } -> PushVerdict.OLD_APP
            r.tokens == 0 && d.isEmpty() -> PushVerdict.NOT_REGISTERED
            r.tokens == 0 -> PushVerdict.NO_TOKEN
            r.week.failed > 0 && r.week.failed >= r.week.ok && r.lastPush?.status !in delivered -> PushVerdict.FAILING
            r.week.failed > 0 -> PushVerdict.SOME_FAIL
            else -> PushVerdict.OK
        }
    }

    fun problem(r: PushHealthRow): Boolean = verdict(r) != PushVerdict.OK

    /** Whether a notification reached the phone (null: not known yet). */
    fun reached(last: PushLast?): Boolean? = when (last?.status) {
        null -> null
        in delivered -> true
        else -> false
    }
}

/** A `whats_new` entry (§9.1). */
@Serializable
data class WhatsNewEntry(
    val key: String,
    @SerialName("released_on") val releasedOn: String,
    @SerialName("min_version_code") val minVersionCode: Int = 1,
    @SerialName("title_en") val titleEn: String,
    @SerialName("title_bn") val titleBn: String,
    @SerialName("items_en") val itemsEn: List<String> = emptyList(),
    @SerialName("items_bn") val itemsBn: List<String> = emptyList(),
    val seen: Boolean = false
) {
    fun title(bangla: Boolean) = if (bangla) titleBn else titleEn
    fun items(bangla: Boolean) = if (bangla && itemsBn.isNotEmpty()) itemsBn else itemsEn
}

/** A row of `optouts_list()` (§1.25.7 item 3); the number is masked unless I may manage consent. */
@Serializable
data class OptOut(
    @SerialName("contact_point_id") val contactPointId: String,
    val kind: String,
    val channel: String,
    val status: String,
    val method: String? = null,
    val at: String,
    val value: String? = null,
    @SerialName("lead_id") val leadId: String? = null,
    @SerialName("lead_name") val leadName: String? = null
)

/** A held, dropped or approved public form entry (`form_entries()`, §1.28.7). */
@Serializable
data class FormEntry(
    val id: String,
    @SerialName("form_key") val formKey: String,
    val name: String? = null,
    val note: String? = null,
    val phone: String? = null,
    val score: Int = 0,
    val reasons: List<String> = emptyList(),
    @SerialName("created_at") val createdAt: String,
    @SerialName("deleted_in_days") val deletedInDays: Int? = null,
    @SerialName("reviewed_at") val reviewedAt: String? = null
)

@Serializable
data class FormReviewResult(val done: Int = 0)

/** One timed step of the Speed check. */
data class SpeedStep(val key: String, val ms: Long, val ok: Boolean = true)

object SpeedRules {
    enum class Grade { FAST, OK, SLOW }

    fun grade(ms: Long): Grade = when {
        ms < 800 -> Grade.FAST
        ms < 2000 -> Grade.OK
        else -> Grade.SLOW
    }

    /** The whole run: by the slowest step, so one slow screen is not hidden by fast ones. */
    fun overall(steps: List<SpeedStep>): Grade = when {
        steps.any { !it.ok } -> Grade.SLOW
        else -> grade(steps.maxOfOrNull { it.ms } ?: 0)
    }

    /** The text sent to support: step keys and times only, never a lead's name or number. */
    fun report(steps: List<SpeedStep>, network: String, version: String, device: String): String = buildString {
        append("Speed check · ").append(version).append(" · ").append(device).append(" · ").append(network).append('\n')
        steps.forEach { append(it.key).append(": ").append(if (it.ok) "${it.ms} ms" else "failed").append('\n') }
        append("Overall: ").append(overall(steps).name.lowercase())
    }
}

/** A quiet window as the server sends it ("HH:MM"). */
@Serializable
data class QuietWindow(val start: String? = null, val end: String? = null) {
    /** As minutes, or null when missing or off (start = end). */
    fun hours(): QuietHours? {
        val s = QuietHours.parse(start) ?: return null
        val e = QuietHours.parse(end) ?: return null
        return QuietHours(s, e).takeIf { !it.off }
    }
}

/** `my_quiet_hours()`: the institution's quiet hours and the person's own (D265). */
@Serializable
data class MyQuietHours(val institution: QuietWindow? = null, val mine: QuietWindow? = null)

/** A notification kind an Owner can mute for themselves (`notification_kinds`, §1.15 §3.5, D274). */
@Serializable
data class NoticeKind(
    val key: String,
    @SerialName("group_key") val groupKey: String = "system",
    val switchable: Boolean = true,
    val sort: Int = 0,
    @SerialName("title_en") val titleEn: String = "",
    @SerialName("title_bn") val titleBn: String = ""
)

/** The person's own row of `notification_prefs`. */
@Serializable
data class NoticePrefs(val muted: List<String> = emptyList())

/** A row of `optouts_export()` (D298): the same as [OptOut] without the ids. */
@Serializable
data class OptOutExportRow(
    val kind: String,
    val channel: String,
    val status: String,
    val method: String? = null,
    val at: String,
    val value: String? = null,
    @SerialName("lead_name") val leadName: String? = null
)

/** The Opted out list as a CSV file (D298); the header is English, like the other exports. */
object OptOutCsv {
    val header = listOf("Number or email", "Kind", "Channel", "Status", "How", "Date", "Lead")

    fun build(rows: List<OptOutExportRow>): String = buildString {
        // a BOM so Excel reads Bangla names as UTF-8
        append('\uFEFF')
        append(header.joinToString(",") { cell(it) }).append("\r\n")
        rows.forEach { r ->
            val channel = if (r.status == "opted_out_all") "all" else r.channel
            append(
                listOf(r.value.orEmpty(), r.kind, channel, r.status, r.method.orEmpty(), r.at.take(10), r.leadName.orEmpty())
                    .joinToString(",") { cell(it) }
            ).append("\r\n")
        }
    }

    /** Quotes a cell when needed; a leading =, +, - or @ (not a +880… number) gets a ' so a spreadsheet never runs it as a formula. */
    fun cell(v: String): String {
        val phone = v.length > 1 && v[0] == '+' && v.drop(1).all { it.isDigit() }
        val safe = if (v.isNotEmpty() && v[0] in "=+-@" && !phone) "'$v" else v
        return if (safe.any { it == ',' || it == '"' || it == '\n' || it == '\r' }) "\"" + safe.replace("\"", "\"\"") + "\"" else safe
    }

    fun fileName(today: String, channel: String?) = "opted-out-" + (channel?.let { "$it-" } ?: "") + today + ".csv"
}

/** The Play-store update card (§9.3, D298): an app below `min_push_version_code` cannot get notifications. */
object StoreUpdate {
    fun needed(versionCode: Int, policy: VersionPolicy?): Boolean = policy != null && versionCode < policy.minPushVersionCode

    /** Home hides it after Later until the platform raises the minimum again; Notification check always shows it. */
    fun showOnHome(versionCode: Int, policy: VersionPolicy?, laterFor: Int?): Boolean =
        needed(versionCode, policy) && laterFor != policy?.minPushVersionCode
}
