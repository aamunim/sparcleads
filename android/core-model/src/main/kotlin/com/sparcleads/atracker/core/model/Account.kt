package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull

/** `my_profile()` / `update_my_profile()` (§1.9). */
@Serializable
data class MyProfile(
    @SerialName("full_name") val fullName: String? = null,
    val email: String? = null,
    val phone: String? = null,
    @SerialName("whatsapp_number") val whatsappNumber: String? = null,
    /** "new" or "classic" (D227). */
    @SerialName("list_design") val listDesign: String? = null,
    /** Path of my photo in the private `avatars` bucket; null when I have none (D301). */
    @SerialName("avatar_url") val avatarUrl: String? = null
)

/** `my_security_status()` (§1.26 §3). */
@Serializable
data class SecurityStatus(
    /** When an institution I am in started to need two-step sign-in from me; null when none does. */
    @SerialName("required_from") val requiredFrom: String? = null,
    val satisfied: Boolean = true,
    val aal: String = "aal1",
    @SerialName("recovery_codes_left") val recoveryCodesLeft: Int = 0,
    /** The current institution's `security_policy` setting. */
    val policy: JsonObject? = null
) {
    val appLock: AppLockPolicy get() = AppLockPolicy.from(policy)

    /** "No screenshots" of the security policy (D393). */
    val blockScreenshots: Boolean
        get() = ((policy?.get("screen_protection") as? JsonObject)?.get("block_screenshots") as? JsonPrimitive)?.booleanOrNull == true
}

/** One row of `my_sessions()` (§1.26 §5). */
@Serializable
data class UserSession(
    @SerialName("session_id") val sessionId: String,
    @SerialName("device_key") val deviceKey: String? = null,
    val label: String? = null,
    val platform: String = "android",
    @SerialName("app_version") val appVersion: String? = null,
    @SerialName("created_at") val createdAt: String? = null,
    @SerialName("last_seen_at") val lastSeenAt: String? = null
)

/** `delete_my_account()` (§1.10). */
@Serializable
data class DeleteResult(
    val deleted: Boolean = false,
    @SerialName("wrong_password") val wrongPassword: Boolean = false,
    @SerialName("leads_unassigned") val leadsUnassigned: Int = 0
)

/** Rules the app checks before asking the server (§1.26 §7). */
object AccountRules {
    const val MIN_PASSWORD = 8
    private val easy = setOf(
        "12345678", "123456789", "1234567890", "password", "password1", "qwerty123", "11111111", "00000000",
        "abcd1234", "admission", "bangladesh", "iloveyou"
    )

    /** Each rule and whether [password] meets it: length, not my name/phone/institution, not easy. */
    fun passwordChecks(password: String, avoid: List<String?>): PasswordChecks {
        val p = password.lowercase()
        val personal = avoid.filterNotNull()
            .flatMap { it.lowercase().split(' ', '-', '.', '@') }
            .map { it.filter { c -> c.isLetterOrDigit() } }
            .filter { it.length >= 4 }
        return PasswordChecks(
            long = password.length >= MIN_PASSWORD,
            notPersonal = password.isNotEmpty() && personal.none { p.contains(it) },
            notEasy = password.isNotEmpty() && p !in easy && p.toSet().size > 2
        )
    }

    /** "DELETE" in any letter case confirms (§1.10). */
    fun deleteConfirmed(typed: String): Boolean = typed.trim().equals("DELETE", ignoreCase = true)

    /** "RH" from "Rafid Hasan", "RA" from "rafid", "?" from nothing. */
    fun initials(name: String?, email: String? = null): String {
        val words = name?.trim()?.split(Regex("\\s+"))?.filter { it.isNotEmpty() }.orEmpty()
        return when {
            words.size >= 2 -> "${words[0].first()}${words[1].first()}".uppercase()
            words.size == 1 -> words[0].take(2).uppercase()
            !email.isNullOrBlank() -> email.take(2).uppercase()
            else -> "?"
        }
    }
}

data class PasswordChecks(val long: Boolean, val notPersonal: Boolean, val notEasy: Boolean) {
    val ok get() = long && notPersonal && notEasy
    val score get() = listOf(long, notPersonal, notEasy).count { it }
}

/** `password_check()` (D247): the strictest rules of my institutions, and whether a new password meets them. */
@Serializable
data class PasswordCheck(
    val ok: Boolean = true,
    /** short, common or reused. */
    val problem: String? = null,
    @SerialName("min_length") val minLength: Int = 8,
    @SerialName("no_reuse_last") val noReuseLast: Int = 0
)

/** A new password the server turned down before it reached Auth. */
class PasswordRejected(val check: PasswordCheck) : Exception("password ${check.problem}")

/** One way to get a two-step code (`mfa_methods()`, D247). */
@Serializable
data class MfaWay(val on: Boolean = false, val ready: Boolean = false, val to: String? = null) {
    val usable get() = on && ready
}

@Serializable
data class MfaMethods(val authenticator: Boolean = true, val email: MfaWay = MfaWay(), val sms: MfaWay = MfaWay())

/** The app lock part of the security policy (§1.26.4): off, optional or required, and the longest wait allowed. */
data class AppLockPolicy(val mode: String = "optional", val maxTimeoutMin: Int = 15) {
    val allowed get() = mode != "off"
    val required get() = mode == "required"

    /** The wait this phone uses: the person's choice, never longer than the policy allows. */
    fun timeout(chosenMin: Int): Int = chosenMin.coerceIn(0, maxTimeoutMin)

    /** Choices to offer, in minutes (0 = lock at once). */
    val choices get() = listOf(0, 1, 5, 15, 30).filter { it <= maxTimeoutMin }

    companion object {
        val modes = listOf("off", "optional", "required")
        val maxChoices = listOf(1, 5, 15, 30)

        fun from(policy: JsonObject?): AppLockPolicy {
            val o = policy?.get("app_lock") as? JsonObject
            return AppLockPolicy(
                mode = (o?.get("mode") as? JsonPrimitive)?.contentOrNull ?: "optional",
                maxTimeoutMin = (o?.get("max_timeout_min") as? JsonPrimitive)?.intOrNull ?: 15
            )
        }

        /** Locked again when the app was away at least [timeoutMin] minutes (0: any time it left the screen). */
        fun shouldLock(leftAtMs: Long?, nowMs: Long, timeoutMin: Int): Boolean =
            leftAtMs != null && nowMs - leftAtMs >= timeoutMin * 60_000L

        /** A PIN of 4 to 6 digits, not one digit repeated and not a simple run. */
        fun pinOk(pin: String): Boolean = pin.length in 4..6 && pin.all { it in '0'..'9' } &&
            pin.toSet().size > 1 && !"0123456789".contains(pin) && !"9876543210".contains(pin)
    }
}
