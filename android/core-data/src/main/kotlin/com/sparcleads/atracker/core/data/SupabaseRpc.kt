package com.sparcleads.atracker.core.data

import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.exceptions.RestException
import io.github.jan.supabase.postgrest.postgrest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject

/** Calls database RPCs and turns failures into results with messages written for people. */
class SupabaseRpc(val supabase: SupabaseClient) {
    val json = Json { ignoreUnknownKeys = true }

    suspend inline fun <reified T> rpc(name: String, args: JsonObject = JsonObject(emptyMap())): Result<T> = guard {
        json.decodeFromString<T>(supabase.postgrest.rpc(name, args).data)
    }

    /** For RPCs that return nothing. */
    suspend fun rpcUnit(name: String, args: JsonObject = JsonObject(emptyMap())): Result<Unit> = guard {
        supabase.postgrest.rpc(name, args)
        Unit
    }

    suspend inline fun <T> guard(crossinline block: suspend () -> T): Result<T> = try {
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
