package com.sparcleads.atracker.core.data

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.provider.CallLog
import androidx.core.content.ContextCompat
import com.sparcleads.atracker.core.model.CallCapture
import com.sparcleads.atracker.core.model.DirectoryEntry
import com.sparcleads.atracker.core.model.PhoneCall
import com.sparcleads.atracker.core.model.QueuedCall
import com.sparcleads.atracker.core.model.SyncResult
import java.io.File
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.encodeToJsonElement
import kotlinx.serialization.json.put

/** What the phone remembers about call sync: on or off, how far it has read, the waiting calls. */
@Serializable
data class CallSyncState(
    val enabled: Boolean = false,
    val lastCapturedMillis: Long = 0,
    val queue: List<QueuedCall> = emptyList(),
    val lastSyncAt: String? = null,
    val lastResult: SyncResult? = null,
    val lastError: String? = null,
    val directoryAt: String? = null,
    /** Calls already offered in the after-call notification. */
    val notified: List<String> = emptyList()
)

/**
 * Call-log sync on this phone (§5.2–5.5 of the calls area): read new calls, keep only hashes of
 * Bangladesh mobiles, send them in chunks of 50, keep the lead directory for names. Files live in
 * the app's private storage and are removed at sign-out ([clear]).
 */
class CallSync(private val context: Context, private val api: SupabaseRpc, private val devicePrefs: DevicePrefs) {
    private val json = Json { ignoreUnknownKeys = true }
    private val stateFile = File(context.filesDir, "call_sync.json")
    private val directoryFile = File(context.filesDir, "lead_directory.json")
    private val mutex = Mutex()

    fun permissionGranted(): Boolean =
        ContextCompat.checkSelfPermission(context, Manifest.permission.READ_CALL_LOG) == PackageManager.PERMISSION_GRANTED

    suspend fun state(): CallSyncState = withContext(Dispatchers.IO) {
        runCatching { json.decodeFromString<CallSyncState>(stateFile.readText()) }.getOrDefault(CallSyncState())
    }

    private suspend fun save(state: CallSyncState) = withContext(Dispatchers.IO) {
        stateFile.writeText(json.encodeToString(CallSyncState.serializer(), state))
    }

    suspend fun directory(): List<DirectoryEntry> = withContext(Dispatchers.IO) {
        runCatching { json.decodeFromString<List<DirectoryEntry>>(directoryFile.readText()) }.getOrDefault(emptyList())
    }

    /** Whether the admin lets this person sync (§2.38.7). */
    suspend fun allowed(): Result<Boolean> = api.rpc("can_sync_calls")

    /** Turning it on starts two days back (§5.2); turning it off forgets the directory and the queue. */
    suspend fun setEnabled(on: Boolean) = mutex.withLock {
        val s = state()
        if (on) {
            val from = if (s.lastCapturedMillis >
                0
            ) {
                s.lastCapturedMillis
            } else {
                Instant.now().minus(Duration.ofDays(CallCapture.FIRST_DAYS_BACK)).toEpochMilli()
            }
            save(s.copy(enabled = true, lastCapturedMillis = from))
        } else {
            save(CallSyncState())
            withContext(Dispatchers.IO) { directoryFile.delete() }
        }
    }

    /** Signing out removes everything this feature kept (§5.5). */
    suspend fun clear() = mutex.withLock {
        withContext(Dispatchers.IO) {
            stateFile.delete()
            directoryFile.delete()
        }
    }

    /** Reads calls newer than the mark into the queue. Works offline. */
    suspend fun capture(): Int = mutex.withLock { captureLocked() }

    private suspend fun captureLocked(): Int {
        val s = state()
        if (!s.enabled || !permissionGranted()) return 0
        val calls = readCallLog(s.lastCapturedMillis)
        val (queue, newest) = CallCapture.capture(calls, s.lastCapturedMillis, s.queue)
        save(s.copy(queue = queue, lastCapturedMillis = newest))
        return queue.size - s.queue.size
    }

    private suspend fun readCallLog(sinceMillis: Long): List<PhoneCall> = withContext(Dispatchers.IO) {
        val out = mutableListOf<PhoneCall>()
        val projection = buildList {
            add(CallLog.Calls._ID)
            add(CallLog.Calls.NUMBER)
            add(CallLog.Calls.TYPE)
            add(CallLog.Calls.DURATION)
            add(CallLog.Calls.DATE)
        }.toTypedArray()
        try {
            context.contentResolver.query(
                CallLog.Calls.CONTENT_URI,
                projection,
                "${CallLog.Calls.DATE} > ?",
                arrayOf(sinceMillis.toString()),
                "${CallLog.Calls.DATE} ASC"
            )?.use { c ->
                while (c.moveToNext()) {
                    out += PhoneCall(
                        id = c.getLong(0).toString(),
                        number = c.getString(1),
                        type = c.getInt(2),
                        durationSec = c.getInt(3),
                        dateMillis = c.getLong(4)
                    )
                }
            }
        } catch (e: SecurityException) {
            // permission withdrawn since the check: nothing to read
        }
        out
    }

    /**
     * Capture, then send the queue in chunks of 50; a timeout retries a chunk in pieces of 10. Calls
     * stay on the phone until the server took them. Refreshes the directory at most every 15 minutes.
     */
    suspend fun syncNow(appVersion: String, deviceLabel: String): Result<SyncResult> = mutex.withLock {
        captureLocked()
        val s = state()
        if (!s.enabled) return@withLock Result.success(SyncResult())
        val device = devicePrefs.deviceId()
        var total = SyncResult()
        var queue = s.queue
        var error: Throwable? = null
        for (chunk in s.queue.chunked(50)) {
            val sent = send(device, chunk) ?: chunk.chunked(10).map { send(device, it) }.let { parts ->
                if (parts.any { it == null }) null else parts.filterNotNull().reduce { a, b -> a + b }
            }
            if (sent == null) {
                error = lastError
                break
            }
            total += sent
            queue = queue.drop(chunk.size)
        }
        val now = Instant.now()
        var dirAt = s.directoryAt
        if (error == null && (dirAt == null || Instant.parse(dirAt).isBefore(now.minus(Duration.ofMinutes(15))))) {
            api.rpc<List<DirectoryEntry>>("my_lead_directory").onSuccess { list ->
                withContext(Dispatchers.IO) { directoryFile.writeText(json.encodeToString(list)) }
                dirAt = now.toString()
            }
        }
        val next = s.copy(
            queue = queue,
            lastSyncAt = if (error == null) now.toString() else s.lastSyncAt,
            lastResult = if (error == null) total else s.lastResult,
            lastError = error?.message,
            directoryAt = dirAt
        )
        save(next)
        report(device, next, appVersion, deviceLabel)
        if (error != null) Result.failure(error) else Result.success(total)
    }

    private var lastError: Throwable? = null

    private suspend fun send(device: String, calls: List<QueuedCall>): SyncResult? = api.rpc<SyncResult>(
        "sync_phone_calls",
        buildJsonObject {
            put("p_device_id", device)
            put("p_calls", json.encodeToJsonElement(calls))
        }
    ).onFailure { lastError = it }.getOrNull()

    private suspend fun report(device: String, s: CallSyncState, appVersion: String, deviceLabel: String) {
        api.rpcUnit(
            "report_sync_status",
            buildJsonObject {
                put("p_device_id", device)
                put(
                    "p_status",
                    buildJsonObject {
                        put("enabled", s.enabled)
                        put("permission", if (permissionGranted()) "granted" else "denied")
                        put("last_sync_at", s.lastSyncAt)
                        put("last_error", s.lastError)
                        put("waiting", s.queue.size)
                        put("directory_size", directory().size)
                        put("app_version", appVersion)
                        put("device_label", deviceLabel)
                    }
                )
            }
        )
    }

    /**
     * Calls of the last 15 minutes with a known lead, not yet offered, for the after-call notice
     * (§5.2): the newest per lead. Marks them offered.
     */
    suspend fun recentLeadCalls(): List<Pair<QueuedCall, DirectoryEntry>> = mutex.withLock {
        val s = state()
        val dir = directory().associateBy { it.hash }
        val since = Instant.now().minus(Duration.ofMinutes(15))
        val found = s.queue.asReversed()
            .filter { it.id !in s.notified && runCatching { Instant.parse(it.calledAt).isAfter(since) }.getOrDefault(false) }
            .mapNotNull { q -> dir[q.hash]?.let { q to it } }
            .distinctBy { it.second.leadId }
        if (found.isNotEmpty()) save(s.copy(notified = (s.notified + found.map { it.first.id }).takeLast(500)))
        found
    }

    private operator fun SyncResult.plus(o: SyncResult) =
        SyncResult(added + o.added, matched + o.matched, held + o.held, ignored + o.ignored)
}
