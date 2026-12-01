package com.sparcleads.atracker.core.data

import com.sparcleads.atracker.core.model.AcceptResult
import com.sparcleads.atracker.core.model.BootInfo
import com.sparcleads.atracker.core.model.Bootstrap
import com.sparcleads.atracker.core.model.InvitePreview
import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.auth.providers.builtin.Email
import io.github.jan.supabase.auth.status.SessionStatus
import io.github.jan.supabase.exceptions.RestException
import io.github.jan.supabase.postgrest.postgrest
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.Flow
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** Sign-in and the tenancy RPCs of supabase/migrations (boot_info, switch_institution, invitations). */
@Singleton
class TenantRepository @Inject constructor(private val supabase: SupabaseClient, private val devicePrefs: DevicePrefs) {
    private val json = Json { ignoreUnknownKeys = true }

    val sessionStatus: Flow<SessionStatus> get() = supabase.auth.sessionStatus

    suspend fun signIn(email: String, password: String) = call {
        supabase.auth.signInWith(Email) {
            this.email = email.trim()
            this.password = password
        }
    }

    suspend fun signUp(fullName: String, email: String, password: String) = call {
        supabase.auth.signUpWith(Email) {
            this.email = email.trim()
            this.password = password
            data = buildJsonObject { put("full_name", fullName.trim()) }
        }
        Unit
    }

    suspend fun sendPasswordReset(email: String) = call { supabase.auth.resetPasswordForEmail(email.trim()) }

    suspend fun changePassword(newPassword: String) = call {
        supabase.auth.updateUser { password = newPassword }
        Unit
    }

    suspend fun signOut() = call {
        devicePrefs.setLastInstitutionId(null)
        supabase.auth.signOut()
    }

    suspend fun bootInfo(): Result<BootInfo> = rpc("boot_info", JsonObject(emptyMap()))

    suspend fun switchInstitution(id: String): Result<Bootstrap> =
        rpc<Bootstrap>("switch_institution", buildJsonObject { put("p_institution_id", id) })
            .onSuccess { devicePrefs.setLastInstitutionId(id) }

    suspend fun lastInstitutionOnDevice(): String? = devicePrefs.lastInstitutionId()

    suspend fun invitePreview(token: String?, code: String?): Result<InvitePreview> = rpc("invitation_preview", inviteArgs(token, code))

    suspend fun acceptInvite(token: String?, code: String?): Result<AcceptResult> = rpc("accept_invitation", inviteArgs(token, code))

    private fun inviteArgs(token: String?, code: String?) = buildJsonObject {
        if (token != null) put("p_token", token) else put("p_code", code)
    }

    private suspend inline fun <reified T> rpc(name: String, args: JsonObject): Result<T> = call {
        val body = supabase.postgrest.rpc(name, args).data
        json.decodeFromString<T>(body)
    }

    private suspend inline fun <T> call(crossinline block: suspend () -> T): Result<T> = try {
        if (!SupabaseConfig.isConfigured) throw NotConfiguredException()
        Result.success(block())
    } catch (e: RestException) {
        // Database messages are written for people (e.g. "This invite has expired. Ask Asha …").
        Result.failure(UserFacingException(e.error.ifBlank { e.message ?: "" }, e))
    } catch (e: Exception) {
        Result.failure(e)
    }
}

class NotConfiguredException : Exception("This build has no server address yet.")

class UserFacingException(message: String, cause: Throwable) : Exception(message, cause)
