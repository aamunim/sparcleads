package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** `my_profile()` / `update_my_profile()` (§1.9). */
@Serializable
data class MyProfile(
    @SerialName("full_name") val fullName: String? = null,
    val email: String? = null,
    val phone: String? = null,
    @SerialName("whatsapp_number") val whatsappNumber: String? = null,
    /** "new" or "classic" (D227). */
    @SerialName("list_design") val listDesign: String? = null
)

/** `my_security_status()` (§1.26 §3). */
@Serializable
data class SecurityStatus(
    /** When an institution I am in started to need two-step sign-in from me; null when none does. */
    @SerialName("required_from") val requiredFrom: String? = null,
    val satisfied: Boolean = true,
    val aal: String = "aal1",
    @SerialName("recovery_codes_left") val recoveryCodesLeft: Int = 0
)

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
