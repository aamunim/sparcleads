package com.sparcleads.atracker.core.data

import com.sparcleads.atracker.core.model.DeleteResult
import com.sparcleads.atracker.core.model.MfaMethods
import com.sparcleads.atracker.core.model.MyProfile
import com.sparcleads.atracker.core.model.PasswordCheck
import com.sparcleads.atracker.core.model.PasswordRejected
import com.sparcleads.atracker.core.model.SecurityStatus
import com.sparcleads.atracker.core.model.UserSession
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.auth.mfa.FactorType
import io.github.jan.supabase.postgrest.postgrest
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

/** An authenticator being set up: the key to type, and the otpauth:// link for authenticator apps. */
data class TotpSetup(val factorId: String, val secret: String, val uri: String)

/** Two-step sign-in and signed-in sessions (spec §1.26; RPCs of 20261202000200_login_security.sql). */
class SecurityRepository(private val api: SupabaseRpc, private val devicePrefs: DevicePrefs) {
    private val mfa get() = api.supabase.auth.mfa

    /** The id of a verified authenticator, if the person has one. */
    suspend fun verifiedAuthenticator(): Result<String?> = api.guard {
        mfa.retrieveFactorsForCurrentUser().firstOrNull { it.isVerified && it.factorType == "totp" }?.id
    }

    /** Starts a new authenticator; leftovers of an earlier, unfinished set-up are removed first. */
    suspend fun startAuthenticator(): Result<TotpSetup> = api.guard {
        mfa.retrieveFactorsForCurrentUser().filter { !it.isVerified }.forEach { mfa.unenroll(it.id) }
        val factor = mfa.enroll(FactorType.TOTP, friendlyName = "Admission Tracker")
        TotpSetup(factor.id, factor.data.secret, factor.data.uri)
    }

    /** Checks a code; on success the session is at aal2 and saved. */
    suspend fun verify(factorId: String, code: String): Result<Unit> = api.guard {
        mfa.createChallengeAndVerify(factorId, code.filter { it.isDigit() })
        Unit
    }

    /** A recovery code counts as the second factor for this session. Returns codes left, or null when wrong. */
    suspend fun useRecoveryCode(code: String): Result<Int?> = api.rpc<JsonObject>(
        "use_recovery_code",
        buildJsonObject { put("p_code", code) }
    ).map { r -> if (r["ok"]?.jsonPrimitive?.content == "true") r["codes_left"]?.jsonPrimitive?.content?.toIntOrNull() else null }

    /** Reports this session (§1.26 §5). Returns true when the server says it was signed out. */
    suspend fun reportSession(label: String, appVersion: String): Result<Boolean> = api.rpc<JsonObject>(
        "report_app_session",
        buildJsonObject {
            put("p_device_key", devicePrefs.deviceId())
            put("p_label", label)
            put("p_platform", "android")
            put("p_app_version", appVersion)
        }
    ).map { it["revoked"]?.jsonPrimitive?.content == "true" }

    /** This phone's key, to mark "This phone" in the sessions list. */
    suspend fun deviceKey(): String = devicePrefs.deviceId()

    suspend fun status(): Result<SecurityStatus> = api.rpc("my_security_status")

    suspend fun sessions(): Result<List<UserSession>> = api.rpc("my_sessions")

    /** Signs out one session, or every other one when [sessionId] is null. Returns how many ended. */
    suspend fun signOutSessions(sessionId: String?): Result<Int> = api.rpc(
        "revoke_my_sessions",
        buildJsonObject { if (sessionId != null) put("p_session_id", sessionId) }
    )

    /** "This wasn't me" (§1.26 §6): every session ends and a new password is needed. */
    suspend fun reportNotMe(): Result<Unit> = api.rpcUnit("report_not_me")

    /** Ten one-time codes, shown once. Needs the session at aal2 (right after an authenticator code). */
    suspend fun makeRecoveryCodes(): Result<List<String>> = api.rpc("make_recovery_codes")

    /** Turns off my authenticator: the server first checks no institution needs it, then Auth removes it. */
    suspend fun turnOffAuthenticator(factorId: String, code: String): Result<Unit> = api.guard {
        mfa.createChallengeAndVerify(factorId, code.filter { it.isDigit() })
        api.supabase.postgrest.rpc("mfa_turned_off")
        mfa.unenroll(factorId)
        Unit
    }

    suspend fun profile(): Result<MyProfile> = api.rpc("my_profile")

    suspend fun saveProfile(name: String, phone: String, whatsapp: String): Result<MyProfile> = api.rpc(
        "update_my_profile",
        buildJsonObject {
            put("p_full_name", name)
            put("p_phone", phone)
            put("p_whatsapp", whatsapp)
        }
    )

    /** True when [password] is my current one; checked on the server so this session stays as it is. */
    suspend fun checkPassword(password: String): Result<Boolean> = api.rpc(
        "check_my_password",
        buildJsonObject { put("p_password", password) }
    )

    /** The institution's password rules for [password] (D247): length, easy passwords, reuse. */
    suspend fun passwordCheck(password: String): Result<PasswordCheck> = api.rpc(
        "password_check",
        buildJsonObject { put("p_password", password) }
    )

    /** Ways to get a two-step code here: authenticator, email, SMS (D247). */
    suspend fun mfaMethods(): Result<MfaMethods> = api.rpc("mfa_methods")

    /** Sends a code by "email" or "sms". Returns where it went (masked), or the error key: off, not_ready, too_many. */
    suspend fun sendCode(method: String): Result<Pair<String?, String?>> = api.rpc<JsonObject>(
        "mfa_send_code",
        buildJsonObject { put("p_method", method) }
    ).map { r ->
        if (r["ok"]?.jsonPrimitive?.content ==
            "true"
        ) {
            r["to"]?.jsonPrimitive?.content to null
        } else {
            null to r["error"]?.jsonPrimitive?.content
        }
    }

    /** Checks an email or SMS code. Null when it worked, else the error key: wrong, expired, locked. */
    suspend fun verifySentCode(code: String): Result<String?> = api.rpc<JsonObject>(
        "mfa_verify_code",
        buildJsonObject { put("p_code", code) }
    ).map { r -> if (r["ok"]?.jsonPrimitive?.content == "true") null else r["error"]?.jsonPrimitive?.content ?: "wrong" }

    /** Sets a new password in Auth, then records it (clears "must change", may end my other sessions). The server checks the rules first. */
    suspend fun changePassword(newPassword: String, signOutOthers: Boolean): Result<Unit> = api.guard {
        val check = api.json.decodeFromString<PasswordCheck>(
            api.supabase.postgrest.rpc("password_check", buildJsonObject { put("p_password", newPassword) }).data
        )
        if (!check.ok) throw PasswordRejected(check)
        api.supabase.auth.updateUser { password = newPassword }
        api.supabase.postgrest.rpc("password_changed", buildJsonObject { put("p_sign_out_others", signOutOthers) })
        Unit
    }

    /** Deletes my account after the server checks [password] (§1.10). */
    suspend fun deleteAccount(password: String, reason: String): Result<DeleteResult> = api.rpc(
        "delete_my_account",
        buildJsonObject {
            put("p_password", password)
            put("p_reason", reason.trim())
        }
    )
}
