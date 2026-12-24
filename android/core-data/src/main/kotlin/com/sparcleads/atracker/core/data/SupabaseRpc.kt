package com.sparcleads.atracker.core.data

import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.exceptions.RestException
import io.github.jan.supabase.postgrest.postgrest
import java.net.HttpURLConnection
import java.net.URL
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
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

    /**
     * POSTs JSON to an Edge Function and gives back its JSON, errors too. Nobody needs to be signed in for a public one;
     * [asPerson] sends the signed-in person's token along.
     */
    suspend fun function(name: String, body: JsonObject, asPerson: Boolean = false): String = withContext(Dispatchers.IO) {
        val token = if (asPerson) supabase.auth.currentAccessTokenOrNull() ?: error("Sign in first.") else null
        val base = supabase.supabaseUrl.let { if (it.startsWith("http")) it else "https://$it" }
        val conn = URL("$base/functions/v1/$name").openConnection() as HttpURLConnection
        try {
            conn.requestMethod = "POST"
            conn.connectTimeout = 20_000
            conn.readTimeout = 30_000
            conn.setRequestProperty("apikey", supabase.supabaseKey)
            token?.let { conn.setRequestProperty("Authorization", "Bearer $it") }
            conn.setRequestProperty("Content-Type", "application/json")
            conn.doOutput = true
            conn.outputStream.use { it.write(body.toString().toByteArray()) }
            val stream = if (conn.responseCode in 200..299) conn.inputStream else conn.errorStream
            stream?.use { it.readBytes().decodeToString() }.orEmpty()
        } finally {
            conn.disconnect()
        }
    }

    /** Reads a file from an Edge Function as the signed-in person; its answer is the error when it says no. */
    suspend fun functionFile(path: String): ByteArray = withContext(Dispatchers.IO) {
        val token = supabase.auth.currentAccessTokenOrNull() ?: error("Sign in first.")
        val base = supabase.supabaseUrl.let { if (it.startsWith("http")) it else "https://$it" }
        val conn = URL("$base/functions/v1/$path").openConnection() as HttpURLConnection
        try {
            conn.connectTimeout = 20_000
            conn.readTimeout = 60_000
            conn.setRequestProperty("Authorization", "Bearer $token")
            conn.setRequestProperty("apikey", supabase.supabaseKey)
            if (conn.responseCode !in 200..299) {
                error(conn.errorStream?.use { it.readBytes().decodeToString() }.orEmpty().take(200).ifBlank { "(${conn.responseCode})" })
            }
            conn.inputStream.use { it.readBytes() }
        } finally {
            conn.disconnect()
        }
    }

    /** A Storage REST call as the signed-in person; the bucket's policies decide. */
    suspend fun storage(
        rest: String,
        method: String,
        body: ByteArray? = null,
        contentType: String? = null,
        upsert: Boolean = false
    ): ByteArray = withContext(Dispatchers.IO) {
        val token = supabase.auth.currentAccessTokenOrNull() ?: error("Sign in first.")
        val base = supabase.supabaseUrl.let { if (it.startsWith("http")) it else "https://$it" }
        val conn = URL("$base/storage/v1/$rest").openConnection() as HttpURLConnection
        try {
            conn.requestMethod = method
            conn.connectTimeout = 20_000
            conn.readTimeout = 30_000
            conn.setRequestProperty("Authorization", "Bearer $token")
            conn.setRequestProperty("apikey", supabase.supabaseKey)
            if (upsert) conn.setRequestProperty("x-upsert", "true")
            if (body != null) {
                conn.doOutput = true
                conn.setRequestProperty("Content-Type", contentType ?: "application/octet-stream")
                // otherwise the whole file is copied in memory first
                conn.setFixedLengthStreamingMode(body.size)
                conn.outputStream.use { it.write(body) }
            }
            val code = conn.responseCode
            if (code !in 200..299) error("The file could not be sent ($code).")
            conn.inputStream.use { it.readBytes() }
        } finally {
            conn.disconnect()
        }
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
