package com.sparcleads.atracker.core.data

import io.github.jan.supabase.SupabaseClient
import io.github.jan.supabase.auth.auth
import io.github.jan.supabase.exceptions.HttpRequestException
import io.github.jan.supabase.exceptions.RestException
import io.github.jan.supabase.postgrest.exception.PostgrestRestException
import io.github.jan.supabase.postgrest.postgrest
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject

/** Calls database RPCs and turns failures into results with messages written for people. */
class SupabaseRpc(val supabase: SupabaseClient) {
    val json = lenient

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
        // a file of a public bucket (the logo on the sign-in page) needs no session
        val token = supabase.auth.currentAccessTokenOrNull()
        if (token == null && !rest.startsWith("object/public/")) error("Sign in first.")
        val base = supabase.supabaseUrl.let { if (it.startsWith("http")) it else "https://$it" }
        val conn = URL("$base/storage/v1/$rest").openConnection() as HttpURLConnection
        try {
            conn.requestMethod = method
            conn.connectTimeout = 20_000
            conn.readTimeout = 30_000
            if (token != null) conn.setRequestProperty("Authorization", "Bearer $token")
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

    suspend inline fun <T> guard(crossinline block: suspend () -> T): Result<T> = attempt {
        if (!SupabaseConfig.isConfigured) throw NotConfiguredException()
        block()
    }

    companion object {
        /** A null where the app needs a value takes the field's default, so one odd field does not lose the whole answer. */
        val lenient = Json {
            ignoreUnknownKeys = true
            coerceInputValues = true
        }

        suspend inline fun <T> attempt(crossinline block: suspend () -> T): Result<T> = try {
            Result.success(block())
        } catch (e: CancellationException) {
            // the page was left or asked again: nobody waits for this answer, so it must not show as an error
            currentCoroutineContext().ensureActive()
            Result.failure(e)
        } catch (e: Exception) {
            Result.failure(forPeople(e))
        }

        /** The same failure with words a person can use; the technical text stays in its cause. */
        fun forPeople(e: Exception): Exception = when {
            e is UserFacingException || e is ConnectionException -> e
            e is RestException && isBusy(e) -> ConnectionException(e)
            // Database messages are written for people (e.g. "This invite has expired. Ask Asha …").
            e is RestException -> UserFacingException(e.error.ifBlank { e.message ?: "" }, e)
            e is HttpRequestException || e is IOException -> ConnectionException(e)
            e is SerializationException -> UnreadableAnswerException(e)
            else -> e
        }

        /** Overloaded, restarting or too slow: worth trying again, unlike a "no" from the database. */
        private fun isBusy(e: RestException) =
            e.statusCode in 502..504 || e.statusCode in 520..526 || (e as? PostgrestRestException)?.code == "57014"
    }
}

/** The texts for failures that have none of their own; the app sets them in the language chosen on this phone. */
object ErrorTexts {
    @Volatile
    var connection: () -> String = { "No internet, or the server did not answer. Please check your connection and try again." }

    @Volatile
    var unreadable: () -> String = { "The app could not read the server's answer. Please try again, or update the app." }
}

/** No internet, or a server that did not answer in time. */
class ConnectionException(cause: Throwable) : IOException(ErrorTexts.connection(), cause)

/** The server's answer had another shape than this version of the app knows. */
class UnreadableAnswerException(cause: Throwable) : Exception(ErrorTexts.unreadable(), cause)

class NotConfiguredException : Exception("This build has no server address yet.")

class UserFacingException(message: String, cause: Throwable) : Exception(message, cause)
