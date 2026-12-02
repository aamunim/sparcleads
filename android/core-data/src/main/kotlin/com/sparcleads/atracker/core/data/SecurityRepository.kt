package com.sparcleads.atracker.core.data

import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.auth.mfa.FactorType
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
}
