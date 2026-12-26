package com.sparcleads.atracker.core.data

import com.sparcleads.atracker.core.model.AcceptResult
import com.sparcleads.atracker.core.model.BootInfo
import com.sparcleads.atracker.core.model.Bootstrap
import com.sparcleads.atracker.core.model.Brand
import com.sparcleads.atracker.core.model.CreatedInvite
import com.sparcleads.atracker.core.model.InstitutionTypes
import com.sparcleads.atracker.core.model.InvitePreview
import com.sparcleads.atracker.core.model.LevelDraft
import com.sparcleads.atracker.core.model.Members
import com.sparcleads.atracker.core.model.OtpAnswer
import com.sparcleads.atracker.core.model.PackPreview
import com.sparcleads.atracker.core.model.PasswordCheck
import com.sparcleads.atracker.core.model.PasswordRejected
import com.sparcleads.atracker.core.model.TypesState
import com.sparcleads.atracker.core.model.VersionPolicy
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.auth.providers.builtin.Email
import io.github.jan.supabase.auth.status.SessionStatus
import io.github.jan.supabase.auth.user.UserSession
import io.github.jan.supabase.postgrest.postgrest
import kotlinx.coroutines.flow.Flow
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

/** Sign-in and the tenancy RPCs of supabase/migrations (boot_info, switch_institution, invitations). */
class TenantRepository(private val api: SupabaseRpc, private val devicePrefs: DevicePrefs) {
    private val supabase: SupabaseClient get() = api.supabase

    val sessionStatus: Flow<SessionStatus> get() = supabase.auth.sessionStatus

    suspend fun signIn(email: String, password: String) = api.guard {
        supabase.auth.signInWith(Email) {
            this.email = email.trim()
            this.password = password
        }
    }

    /** Does any institution let its people sign in with a code to their mobile (D313)? */
    suspend fun otpLoginReady(): Result<Boolean> = api.rpc("otp_login_ready")

    suspend fun otpLoginSend(phone: String): Result<OtpAnswer> = otpLogin("send", phone, null)

    /** A right code signs in at once. */
    suspend fun otpLoginVerify(phone: String, code: String): Result<OtpAnswer> = otpLogin("verify", phone, code).mapCatching { a ->
        if (a.ok) {
            val s = checkNotNull(a.session)
            supabase.auth.importSession(api.json.decodeFromJsonElement(UserSession.serializer(), s))
        }
        a.copy(session = null)
    }

    private suspend fun otpLogin(action: String, phone: String, code: String?): Result<OtpAnswer> = api.guard {
        val body = buildJsonObject {
            put("action", action)
            put("phone", phone)
            code?.let { put("code", it) }
        }
        api.json.decodeFromString<OtpAnswer>(api.function("otp-login", body).ifBlank { "{\"error\": \"server\"}" })
    }

    suspend fun signUp(fullName: String, email: String, password: String) = api.guard {
        supabase.auth.signUpWith(Email) {
            this.email = email.trim()
            this.password = password
            data = buildJsonObject { put("full_name", fullName.trim()) }
        }
        Unit
    }

    suspend fun sendPasswordReset(email: String) = api.guard { supabase.auth.resetPasswordForEmail(email.trim()) }

    suspend fun changePassword(newPassword: String) = api.guard {
        // the institution's rules first (D247): length, easy passwords, reuse
        val check = api.json.decodeFromString<PasswordCheck>(
            supabase.postgrest.rpc("password_check", buildJsonObject { put("p_password", newPassword) }).data
        )
        if (!check.ok) throw PasswordRejected(check)
        supabase.auth.updateUser { password = newPassword }
        // clears "must change password" (before D226 nothing did)
        supabase.postgrest.rpc("password_changed", buildJsonObject { put("p_sign_out_others", false) })
        Unit
    }

    suspend fun signOut() = api.guard {
        devicePrefs.setLastInstitutionId(null)
        supabase.auth.signOut()
    }

    suspend fun bootInfo(): Result<BootInfo> = api.rpc("boot_info", JsonObject(emptyMap()))

    suspend fun switchInstitution(id: String): Result<Bootstrap> =
        api.rpc<Bootstrap>("switch_institution", buildJsonObject { put("p_institution_id", id) })
            .onSuccess { devicePrefs.setLastInstitutionId(id) }

    suspend fun lastInstitutionOnDevice(): String? = devicePrefs.lastInstitutionId()

    suspend fun invitePreview(token: String?, code: String?): Result<InvitePreview> = api.rpc("invitation_preview", inviteArgs(token, code))

    suspend fun acceptInvite(token: String?, code: String?): Result<AcceptResult> = api.rpc("accept_invitation", inviteArgs(token, code))

    private fun inviteArgs(token: String?, code: String?) = buildJsonObject {
        if (token != null) put("p_token", token) else put("p_code", code)
    }

    /** Readable before sign-in (§1.19). */
    suspend fun versionPolicy(): Result<VersionPolicy> = api.rpc("app_version_policy")

    /** The login brand of an institution (§1.19), readable before sign-in. */
    suspend fun brand(institutionId: String): Result<Brand> =
        api.rpc("app_brand", buildJsonObject { put("p_institution_id", institutionId) })

    /** The logo of the login brand, from the public `branding` bucket ([Brand.logoPath]). */
    suspend fun brandLogo(path: String): Result<ByteArray> = api.guard { api.storage("object/public/$path", "GET") }

    /** Best effort: the choice already applies on this phone (§1.31). */
    suspend fun setMyLanguage(language: String?, digits: String?): Result<Unit> = api.rpcUnit(
        "set_my_language",
        buildJsonObject {
            put("p_language", language)
            put("p_digits", digits)
        }
    )

    /** Self-serve creation (§1.30); the creator becomes the Owner. Returns the new institution's id. */
    suspend fun createInstitution(name: String, slug: String, phone: String, termsVersion: String): Result<String> = api.rpc<JsonObject>(
        "create_institution",
        buildJsonObject {
            put("p_name", name)
            put("p_slug", slug)
            put("p_phone", phone)
            put("p_accept_terms_version", termsVersion)
        }
    ).map { it["institution_id"]!!.jsonPrimitive.content }

    suspend fun slugAvailable(slug: String): Result<Boolean> = api.rpc("slug_available", buildJsonObject { put("p_slug", slug) })

    /** "Get set up · X of N" (§1.30.5): done and total. */
    suspend fun setupChecklist(): Result<Pair<Int, Int>> = api.rpc<JsonObject>("onboarding_checklist").map {
        (it["done"]?.jsonPrimitive?.content?.toIntOrNull() ?: 0) to (it["total"]?.jsonPrimitive?.content?.toIntOrNull() ?: 0)
    }

    // --- institution types and presets (20261202000300_onboarding.sql, 20261210000100_type_packs.sql) ---

    /** The levels and the published presets; owners only (`onboarding.manage`). */
    suspend fun types(): Result<TypesState> = api.rpc("onboarding_get")

    /** Saves every level in order; a level with a preset takes it now (add-only). */
    suspend fun saveLevels(levels: List<LevelDraft>): Result<TypesState> = api.rpc(
        "onboarding_save_step",
        buildJsonObject {
            put("p_step", "types")
            put("p_data", InstitutionTypes.saveBody(levels))
        }
    )

    /** What a preset would add; [levelKey] may be null while the level is still being picked. */
    suspend fun previewPack(levelKey: String?, packId: String): Result<PackPreview> = packCall(levelKey, packId, preview = true)

    /** Applies the newest version of a preset to an existing level. */
    suspend fun applyPack(levelKey: String, packId: String): Result<PackPreview> = packCall(levelKey, packId, preview = false)

    private suspend fun packCall(levelKey: String?, packId: String, preview: Boolean): Result<PackPreview> = api.rpc(
        "apply_pack",
        buildJsonObject {
            put("p_level_key", levelKey)
            put("p_pack_id", packId)
            put("p_preview", preview)
        }
    )

    // --- members and invitations (20261201000300_invitations.sql, 20261202001500_members.sql) ---

    suspend fun members(): Result<Members> = api.rpc("members_list")

    /** A member's practice checklist: task → when done (`practice_progress_of`, needs training.view; D275). */
    suspend fun practiceProgressOf(userId: String): Result<Map<String, String>> =
        api.rpc("practice_progress_of", buildJsonObject { put("p_user_id", userId) })

    suspend fun updateMember(userId: String, roleKey: String?, active: Boolean?): Result<Unit> = api.rpcUnit(
        "member_update",
        buildJsonObject {
            put("p_user_id", userId)
            put("p_role_key", roleKey)
            put("p_active", active)
        }
    )

    /** Changes a member's sign-in email at once, without a confirm link (D310). */
    suspend fun setMemberEmail(userId: String, email: String): Result<Unit> = api.rpcUnit(
        "admin_set_user_email",
        buildJsonObject {
            put("p_user_id", userId)
            put("p_email", email.trim())
        }
    )

    /** Branches, departments and classes (D287), for a member's Area. */
    suspend fun structure(): Result<com.sparcleads.atracker.core.model.Structure> = api.rpc("structure_get")

    /** Limits a member to branches and departments (D289); both empty = the whole institution. */
    suspend fun memberScopeSave(userId: String, branchIds: List<String>, departmentIds: List<String>): Result<Unit> = api.rpcUnit(
        "member_scope_save",
        buildJsonObject {
            put("p_user_id", userId)
            put("p_branch_ids", kotlinx.serialization.json.JsonArray(branchIds.map { kotlinx.serialization.json.JsonPrimitive(it) }))
            put(
                "p_department_ids",
                kotlinx.serialization.json.JsonArray(
                    departmentIds.map {
                        kotlinx.serialization.json.JsonPrimitive(it)
                    }
                )
            )
        }
    )

    /** A link / code invite (method "link"), or by email; the code and link are shown once. */
    suspend fun createInvite(roleKey: String, method: String, target: String?, nameHint: String?, days: Int): Result<CreatedInvite> =
        api.rpc(
            "create_invitation",
            buildJsonObject {
                put("p_method", method)
                put("p_target", target)
                put("p_role_key", roleKey)
                put("p_name_hint", nameHint)
                put("p_expires_in_days", days)
            }
        )

    suspend fun revokeInvite(id: String): Result<Unit> = api.rpcUnit("revoke_invitation", buildJsonObject { put("p_id", id) })

    /** A pending invite gets another role (no more rights than the admin's own). */
    suspend fun changeInviteRole(id: String, roleKey: String): Result<Unit> = api.rpcUnit(
        "change_invitation_role",
        buildJsonObject {
            put("p_id", id)
            put("p_role_key", roleKey)
        }
    )

    // --- staff security (20261202000200_login_security.sql) ---

    suspend fun staffSecurity(): Result<com.sparcleads.atracker.core.model.StaffSecurity> = api.rpc("staff_security")

    /** Signs the member out of this institution's devices; returns how many were signed out. */
    suspend fun signOutMember(userId: String): Result<Int> = api.rpc("sign_out_member", buildJsonObject { put("p_user_id", userId) })

    /** Clears the member's two-step sign-in and recovery codes and signs them out everywhere. */
    suspend fun resetMemberTwoStep(userId: String): Result<Unit> = api.rpcUnit(
        "reset_member_two_step",
        buildJsonObject {
            put("p_user_id", userId)
            put("p_sign_out", true)
        }
    )
}
