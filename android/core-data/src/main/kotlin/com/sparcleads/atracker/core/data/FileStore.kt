package com.sparcleads.atracker.core.data

import android.content.Context
import com.sparcleads.atracker.core.model.WaitingFile
import java.io.File
import java.security.MessageDigest
import java.time.Instant
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json

/** What the server took last: which lead, and whether a paper was ticked with it. [count] goes up each time. */
data class FileArrival(val count: Int = 0, val leadId: String? = null, val paperTicked: Boolean = false)

/**
 * Files for a lead that the server does not have yet (§2.45, D375), kept like the voice notes in [VoiceStore]: one
 * folder per person and institution in the app's own storage. They go up in the background, also after the app was
 * closed, and are deleted from the phone only after the server has confirmed them.
 */
class FileStore private constructor(context: Context) {
    private val app = context.applicationContext
    private val root = File(app.filesDir, "lead-files")
    private val events = EventStore.get(app)
    private val json = Json { ignoreUnknownKeys = true }
    private val sending = Mutex()
    private val state = MutableStateFlow<List<WaitingFile>>(emptyList())
    private val arrived = MutableStateFlow(FileArrival())
    private val now = MutableStateFlow<String?>(null)

    /** The current person's files on the phone, oldest first. */
    val waiting: StateFlow<List<WaitingFile>> = state
    val sent: StateFlow<FileArrival> = arrived

    /** The file that goes up at this moment. */
    val current: StateFlow<String?> = now

    init {
        load()
    }

    /** Something is being sent now. */
    val busy: Boolean get() = sending.isLocked

    private fun dir(): File? = events.owner?.let { o ->
        val hash = MessageDigest.getInstance("SHA-256").digest("${o.userId}|${o.institutionId}".toByteArray())
        File(root, hash.joinToString("") { "%02x".format(it) }.take(32)).apply { mkdirs() }
    }

    /** Reads the folder of the person who uses the app now. */
    @Synchronized
    fun load() {
        // a copy that was cut off before it was written down belongs to nothing
        dir()?.listFiles { f -> f.extension == "data" }?.forEach { f ->
            if (!File(f.parentFile, "${f.nameWithoutExtension}.json").exists()) f.delete()
        }
        state.value = dir()?.listFiles { f -> f.extension == "json" }.orEmpty().mapNotNull { f ->
            runCatching { json.decodeFromString(WaitingFile.serializer(), f.readText()) }.getOrNull()
                ?.takeIf { data(it.id)?.exists() == true }
        }.sortedBy { it.at }
    }

    private fun data(id: String): File? = dir()?.let { File(it, "$id.data") }

    /** The file itself while it still waits here, to open it. */
    fun bytes(id: String): ByteArray? = data(id)?.takeIf { it.exists() }?.let { f -> runCatching { f.readBytes() }.getOrNull() }

    @Synchronized
    private fun write(w: WaitingFile) {
        val d = checkNotNull(dir()) { "Sign in first." }
        val tmp = File(d, "${w.id}.tmp")
        tmp.writeText(json.encodeToString(WaitingFile.serializer(), w))
        check(tmp.renameTo(File(d, "${w.id}.json"))) { "The file could not be saved." }
        load()
    }

    /** Takes a prepared file into the queue. [folder] is where the server wants files of this lead. */
    @Synchronized
    fun add(leadId: String, folder: String, f: LeadRepository.FileUpload, paperId: String?) {
        val id = UUID.randomUUID().toString()
        val target = checkNotNull(data(id)) { "Sign in first." }
        try {
            target.writeBytes(f.bytes)
            write(
                WaitingFile(id, leadId, folder, f.name, f.mime, f.extension, f.bytes.size.toLong(), paperId, Instant.now().toString())
            )
        } catch (e: java.io.IOException) {
            // most often no space left: nothing half-written stays behind
            target.delete()
            throw e
        }
    }

    fun wakeUp() {
        wake?.invoke(app)
    }

    @Synchronized
    fun remove(id: String) {
        val d = dir() ?: return
        File(d, "$id.json").delete()
        File(d, "$id.data").delete()
        load()
    }

    /** Try a refused file once more. */
    fun again(id: String) {
        state.value.firstOrNull { it.id == id }?.let { write(it.copy(error = null)) }
        wakeUp()
    }

    /**
     * Sends what waits, oldest first. Stops at the first sign that there is no internet; a file the server does not
     * accept stays on the phone with the reason. True when nothing is left to try.
     */
    suspend fun send(repo: LeadRepository, userId: String?): Boolean = sending.withLock {
        val o = events.owner ?: return@withLock true
        if (userId != o.userId) return@withLock true
        load()
        try {
            // asked again each time, so a file added in the meantime goes too
            var w = next()
            while (w != null) {
                if (events.owner != o) return@withLock true
                if (!sendOne(repo, w, o)) return@withLock false
                w = next()
            }
            true
        } finally {
            now.value = null
        }
    }

    private fun next(): WaitingFile? = state.value.firstOrNull { it.error == null }

    /** False when it must be tried again later. */
    private suspend fun sendOne(repo: LeadRepository, w: WaitingFile, o: EventOwner): Boolean {
        val bytes = withContext(Dispatchers.IO) { bytes(w.id) }
        if (bytes == null) {
            remove(w.id)
            return true
        }
        now.value = w.id
        // the upload may have worked last time without the phone hearing back, so the server decides
        val upload = repo.leadFileUpload(w, bytes).exceptionOrNull()
        val added = repo.leadFileAdd(w)
        // somebody else signed in meanwhile: the file waits in its owner's folder and is only confirmed next time
        if (events.owner != o) return true
        added.onSuccess {
            remove(w.id)
            arrived.value = FileArrival(arrived.value.count + 1, w.leadId, it.paperTicked)
        }.onFailure { e ->
            if (shouldWait(e, upload)) return false
            write(w.copy(error = upload?.message ?: e.message.orEmpty()))
        }
        return true
    }

    companion object {
        private val SERVER_BUSY = Regex("\\((5\\d\\d|429|408|401)\\)")

        /** No internet or a busy server: the file is fine, so it is tried again later. */
        internal fun shouldWait(add: Throwable, upload: Throwable?): Boolean =
            add !is UserFacingException || upload is java.io.IOException || SERVER_BUSY.containsMatchIn(upload?.message.orEmpty())

        /** Set by the app: starts the background job that sends the files when there is internet. */
        @Volatile
        var wake: ((Context) -> Unit)? = null

        @Volatile
        private var instance: FileStore? = null

        fun get(context: Context): FileStore = instance ?: synchronized(this) {
            instance ?: FileStore(context).also { instance = it }
        }
    }
}
