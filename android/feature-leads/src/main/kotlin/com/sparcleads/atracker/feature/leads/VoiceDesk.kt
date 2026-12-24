package com.sparcleads.atracker.feature.leads

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.os.Build
import android.os.SystemClock
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.data.VoiceStore
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.LeadVoiceNotes
import com.sparcleads.atracker.core.model.VoiceNotes
import com.sparcleads.atracker.core.model.VoiceRow
import java.io.File
import java.time.Instant
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

enum class VoicePhase { Recording, Paused, Review }

/** A recording being made; it is not in the queue until it is saved. */
data class VoiceDraft(
    val id: String,
    val leadId: String,
    val context: String,
    val phase: VoicePhase,
    val seconds: Int = 0,
    /** The last loudness values, 0..1, for the moving bars. */
    val levels: List<Float> = emptyList(),
    /** Stopped by itself at the longest length. */
    val full: Boolean = false
)

/** A recording for the support chat, not sent yet. */
class SupportVoice(val bytes: ByteArray, val seconds: Int)

/** What plays now. */
data class VoicePlaying(
    val id: String,
    val playing: Boolean = false,
    val loading: Boolean = true,
    val positionMs: Int = 0,
    val durationMs: Int = 0,
    val speed: Float = 1f
)

/** The voice notes of the leads area; without it (screenshot tests) nothing about voice shows. */
val LocalVoice = staticCompositionLocalOf<VoiceDesk?> { null }

/**
 * Records and plays voice notes (§2.44, D369). There is one recorder and one player for the whole
 * leads area. Recording goes on only while the app is on the screen: leaving it, or a phone call,
 * pauses the recording and nothing is lost.
 */
class VoiceDesk(context: Context, private val repo: LeadRepository) : ViewModel() {
    private val app = context.applicationContext
    private val audio = app.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    val store: VoiceStore = VoiceStore.get(app)

    var draft by mutableStateOf<VoiceDraft?>(null)
        private set
    var playing by mutableStateOf<VoicePlaying?>(null)
        private set

    /** A string resource: why recording or playing did not work. */
    var problem by mutableStateOf<Int?>(null)
        private set

    /** A sent voice note that was just deleted, for Undo: lead id and note id. */
    var deleted by mutableStateOf<Pair<String, String>?>(null)
        private set
    val leads = mutableStateMapOf<String, LeadVoiceNotes>()
    var allowed by mutableStateOf(true)
        private set
    private var maxMinutes by mutableIntStateOf(10)

    private var recorder: MediaRecorder? = null
    private var player: MediaPlayer? = null
    private var recordJob: Job? = null
    private var playJob: Job? = null
    private var startedAt = 0L
    private var before = 0L
    private var focus: AudioFocusRequest? = null
    private var recordedAt: String = ""
    private var startAt = 0
    private var limit = 10

    init {
        store.load()
        // a file left here was cut off by the phone closing the app and cannot be played
        store.drafts.listFiles()?.forEach { it.delete() }
    }

    fun load(leadId: String) {
        viewModelScope.launch {
            repo.voiceNotes(leadId).onSuccess {
                leads[leadId] = it
                allowed = it.canRecord
                maxMinutes = it.maxMinutes
            }
        }
    }

    // ----------------------------------------------------------------------------------- recording

    private fun file(id: String) = File(store.drafts, "$id.m4a")

    /** [minutes] is the longest length; without it the institution's own. */
    @Suppress("DEPRECATION")
    fun start(leadId: String, context: String, minutes: Int = maxMinutes) {
        problem = null
        keep()
        stopPlaying()
        if (store.drafts.usableSpace < VoiceNotes.MIN_FREE_BYTES) {
            problem = S.string.voice_no_space
            return
        }
        val id = UUID.randomUUID().toString()
        val r = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) MediaRecorder(app) else MediaRecorder()
        try {
            r.setAudioSource(MediaRecorder.AudioSource.MIC)
            r.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            r.setAudioChannels(1)
            r.setAudioSamplingRate(16_000)
            r.setAudioEncodingBitRate(VoiceNotes.BITRATE)
            r.setOutputFile(file(id).path)
            r.prepare()
            r.start()
        } catch (_: Exception) {
            // no microphone, or another app holds it
            r.release()
            file(id).delete()
            problem = S.string.voice_no_mic
            return
        }
        recorder = r
        recordedAt = Instant.now().toString()
        before = 0
        limit = minutes
        startedAt = SystemClock.elapsedRealtime()
        draft = VoiceDraft(id, leadId, context, VoicePhase.Recording)
        takeFocus()
        watch()
    }

    private fun elapsed() = before + if (draft?.phase == VoicePhase.Recording) SystemClock.elapsedRealtime() - startedAt else 0

    private fun watch() {
        recordJob?.cancel()
        recordJob = viewModelScope.launch {
            while (isActive) {
                delay(TICK)
                val d = draft?.takeIf { it.phase == VoicePhase.Recording } ?: break
                val level = runCatching { recorder?.maxAmplitude ?: 0 }.getOrDefault(0) / 32_767f
                draft = d.copy(seconds = (elapsed() / 1000).toInt(), levels = (d.levels + level).takeLast(BARS))
                if (elapsed() >= limit * 60_000L) {
                    stop()
                    draft = draft?.copy(full = true)
                }
            }
        }
    }

    fun pause() {
        val d = draft?.takeIf { it.phase == VoicePhase.Recording } ?: return
        before = elapsed()
        draft = d.copy(phase = VoicePhase.Paused, seconds = (before / 1000).toInt())
        runCatching { recorder?.pause() }
        dropFocus()
    }

    fun resume() {
        val d = draft?.takeIf { it.phase == VoicePhase.Paused } ?: return
        if (runCatching { recorder?.resume() }.isFailure) {
            stop()
            return
        }
        startedAt = SystemClock.elapsedRealtime()
        draft = d.copy(phase = VoicePhase.Recording)
        takeFocus()
        watch()
    }

    /** Ends the recording so it can be heard before it is saved. */
    fun stop() {
        val d = draft?.takeIf { it.phase != VoicePhase.Review } ?: return
        before = elapsed()
        recordJob?.cancel()
        // stop() throws when nothing was recorded yet
        val ok = runCatching { recorder?.stop() }.isSuccess
        recorder?.release()
        recorder = null
        dropFocus()
        if (!ok || before < 1000) {
            file(d.id).delete()
            draft = null
            problem = S.string.voice_too_short
        } else {
            draft = d.copy(phase = VoicePhase.Review, seconds = (before / 1000).toInt())
        }
    }

    fun discard() {
        val d = draft ?: return
        recordJob?.cancel()
        runCatching { recorder?.stop() }
        recorder?.release()
        recorder = null
        dropFocus()
        if (playing?.id == d.id) stopPlaying()
        file(d.id).delete()
        draft = null
    }

    /** Ends a recording for the support chat and hands it over; null when it was too short. It never goes into the leads' queue. */
    fun take(): SupportVoice? {
        stop()
        val d = draft?.takeIf { it.leadId == SUPPORT } ?: return null
        val bytes = runCatching { file(d.id).readBytes() }.getOrNull()
        discard()
        if (bytes == null) problem = S.string.voice_not_saved
        return bytes?.let { SupportVoice(it, d.seconds) }
    }

    /** Saves what was recorded so far into the queue. Nothing happens when there is no recording. */
    fun keep() {
        if (draft == null) return
        if (draft?.leadId == SUPPORT) return discard()
        stop()
        val d = draft ?: return
        if (playing?.id == d.id) stopPlaying()
        runCatching { store.add(file(d.id), d.id, d.leadId, d.context, d.seconds, recordedAt) }
            .onSuccess { draft = null }
            .onFailure { problem = S.string.voice_not_saved }
    }

    private fun takeFocus() {
        val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE)
            .setAudioAttributes(SPEECH)
            // a phone call takes the sound away: the recording waits
            .setOnAudioFocusChangeListener { if (it < 0) pause() }
            .build()
        focus = request
        audio.requestAudioFocus(request)
    }

    private fun dropFocus() {
        focus?.let { audio.abandonAudioFocusRequest(it) }
        focus = null
    }

    // ------------------------------------------------------------------------------------- playing

    /** Plays, pauses or goes on with a recording; [path] is where the server keeps it. */
    fun toggle(id: String, path: String?, support: Boolean = false) {
        problem = null
        val now = playing
        val p = player
        if (now?.id == id && p != null) {
            if (now.playing) {
                p.pause()
                playing = now.copy(playing = false)
            } else {
                run(p, now)
            }
            return
        }
        if (now?.id == id && now.loading) return
        if (draft?.phase == VoicePhase.Recording) pause()
        val speed = now?.speed ?: 1f
        val from = startAt
        stopPlaying()
        startAt = from
        playing = VoicePlaying(id, speed = speed)
        playJob = viewModelScope.launch {
            val source = when {
                draft?.id == id -> Result.success(file(id))
                support && path != null -> store.supportFile(repo, path)
                else -> store.file(repo, id, path)
            }
            val next = source.mapCatching { f ->
                withContext(Dispatchers.IO) {
                    MediaPlayer().apply {
                        setAudioAttributes(SPEECH)
                        setDataSource(f.path)
                        prepare()
                    }
                }
            }.getOrNull()
            val state = playing?.takeIf { it.id == id }
            if (next == null || state == null) {
                next?.release()
                if (state != null) {
                    playing = null
                    problem = S.string.voice_cannot_play
                }
                return@launch
            }
            player = next
            next.setOnCompletionListener {
                playing = playing?.copy(playing = false, positionMs = 0)
                it.seekTo(0)
            }
            if (startAt > 0) next.seekTo(startAt)
            run(next, state.copy(loading = false, durationMs = next.duration, positionMs = startAt))
            startAt = 0
        }
    }

    /** Plays from a line of the transcript. */
    fun playFrom(id: String, path: String?, ms: Int) {
        val s = playing
        val p = player
        if (s?.id == id && p != null) {
            seek(ms)
            if (!s.playing) run(p, s.copy(positionMs = ms))
        } else {
            startAt = ms
            toggle(id, path)
        }
    }

    private fun run(p: MediaPlayer, state: VoicePlaying) {
        p.start()
        runCatching { p.playbackParams = p.playbackParams.setSpeed(state.speed) }
        playing = state.copy(playing = true)
        playJob = viewModelScope.launch {
            while (isActive) {
                delay(TICK * 2)
                val s = playing?.takeIf { it.playing } ?: break
                playing = s.copy(positionMs = runCatching { p.currentPosition }.getOrDefault(s.positionMs))
            }
        }
    }

    fun seek(ms: Int) {
        val s = playing ?: return
        runCatching { player?.seekTo(ms) }
        playing = s.copy(positionMs = ms)
    }

    fun faster() {
        val s = playing ?: return
        val speed = VoiceNotes.nextSpeed(s.speed)
        // setting the speed of a paused player would start it
        if (s.playing) player?.let { p -> runCatching { p.playbackParams = p.playbackParams.setSpeed(speed) } }
        playing = s.copy(speed = speed)
    }

    fun stopPlaying() {
        playJob?.cancel()
        player?.release()
        player = null
        playing = null
        startAt = 0
    }

    // ------------------------------------------------------------------------------------ the rows

    fun delete(leadId: String, row: VoiceRow) {
        if (playing?.id == row.id) stopPlaying()
        if (row.waiting) {
            store.remove(row.id)
            return
        }
        viewModelScope.launch {
            repo.voiceDelete(row.id).onSuccess {
                deleted = leadId to row.id
                load(leadId)
            }.onFailure { problem = S.string.voice_not_deleted }
        }
    }

    fun writeText(leadId: String, id: String) {
        viewModelScope.launch {
            repo.voiceTranscript(id).onSuccess { load(leadId) }.onFailure { problem = S.string.voice_not_deleted }
        }
    }

    fun undoDelete() {
        val (leadId, id) = deleted ?: return
        deleted = null
        viewModelScope.launch {
            repo.voiceDelete(id, restore = true).onSuccess { load(leadId) }.onFailure { problem = S.string.voice_not_deleted }
        }
    }

    fun clearProblem() {
        problem = null
    }

    /** The app went to the background. */
    fun away() {
        pause()
        playing?.takeIf { it.playing }?.let {
            player?.pause()
            playing = it.copy(playing = false)
        }
    }

    override fun onCleared() {
        keep()
        stopPlaying()
    }

    companion object {
        private const val TICK = 100L
        const val BARS = 32

        /** In place of a lead: the recording is for the support chat. */
        const val SUPPORT = "support"
        private val SPEECH: AudioAttributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .build()

        fun factory(context: Context, repo: LeadRepository) = viewModelFactory { initializer { VoiceDesk(context, repo) } }
    }
}
