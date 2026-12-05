package com.sparcleads.atracker.core.data

import android.content.Context
import com.sparcleads.atracker.core.model.SupportText
import java.io.File
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/**
 * Crash reports (§8.1): when the app crashes the report is saved on the phone, and sent on the next run once
 * the person is signed in. Repeats are counted on one row on the server.
 */
object CrashReporter {
    @Serializable
    data class Saved(
        val name: String,
        val message: String? = null,
        val stack: String,
        val screen: String? = null,
        val version: String,
        val location: String
    )

    private val json = Json { ignoreUnknownKeys = true }

    /** The screen the person was on, for the report. */
    @Volatile
    var screen: String? = null

    private fun file(context: Context) = File(context.filesDir, "crash-report.json")

    fun install(context: Context, version: String) {
        val app = context.applicationContext
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            runCatching {
                val root = generateSequence(error) { it.cause }.last()
                val frames = root.stackTrace.map { "${it.className}.${it.methodName}(${it.fileName}:${it.lineNumber})" }
                val saved = Saved(
                    name = root.javaClass.name.take(200),
                    message = root.message?.take(1000),
                    stack = error.stackTraceToString().take(8000),
                    screen = screen,
                    version = version,
                    location = SupportText.crashLocation(frames)
                )
                file(app).writeText(json.encodeToString(Saved.serializer(), saved))
            }
            previous?.uncaughtException(thread, error)
        }
    }

    /** Sends a crash saved on an earlier run; keeps it for later if sending fails. */
    suspend fun sendPending(context: Context, repo: LeadRepository) {
        val f = file(context.applicationContext)
        if (!f.exists()) return
        val saved = runCatching { json.decodeFromString(Saved.serializer(), f.readText()) }.getOrNull()
        if (saved == null) {
            f.delete()
            return
        }
        repo.reportCrash(saved.name, saved.message, saved.stack, saved.screen, saved.version, saved.location)
            .onSuccess { f.delete() }
    }
}
