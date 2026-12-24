package com.sparcleads.atracker.feature.leads

import android.Manifest
import android.content.pm.PackageManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.viewmodel.compose.viewModel
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.VoiceNotes
import com.sparcleads.atracker.core.model.VoiceRow
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CircleIconButton
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.TextButton
import java.time.ZoneId
import kotlinx.coroutines.delay

/** The recorder and player of the leads area; recording and playing pause when the app leaves the screen. */
@Composable
internal fun rememberVoiceDesk(repo: LeadRepository, owner: String): VoiceDesk {
    val desk: VoiceDesk = viewModel(key = "voice-$owner", factory = VoiceDesk.factory(LocalContext.current, repo))
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    DisposableEffect(lifecycle, desk) {
        val observer = LifecycleEventObserver { _, event -> if (event == Lifecycle.Event.ON_STOP) desk.away() }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }
    return desk
}

/** The lead's voice notes, sent and waiting; loads again when one arrives. [reload] is any value that changes with the page. */
@Composable
internal fun rememberVoiceRows(desk: VoiceDesk, leadId: String, reload: Any?): List<VoiceRow> {
    val waiting by desk.store.waiting.collectAsState()
    val sent by desk.store.sent.collectAsState()
    LaunchedEffect(leadId, sent, reload) { desk.load(leadId) }
    // the text of a new voice note comes within a minute or two
    val writing = desk.leads[leadId]?.let { l -> l.transcripts && l.notes.any { it.transcript == "pending" } } == true
    LaunchedEffect(leadId, writing) {
        if (writing) {
            repeat(10) {
                delay(15_000)
                desk.load(leadId)
            }
        }
    }
    return VoiceNotes.rows(desk.leads[leadId]?.notes.orEmpty(), waiting, leadId)
}

/**
 * "Voice note" under a note box: records, then listen, save or throw away. In a sheet a recording that
 * was not saved is saved when the sheet closes, so nothing said is lost.
 */
@Composable
internal fun VoiceNoteButton(leadId: String?, context: String, inSheet: Boolean = true) {
    val desk = LocalVoice.current ?: return
    if (leadId == null) return
    val android = LocalContext.current
    val sent by desk.store.sent.collectAsState()
    LaunchedEffect(leadId, sent) { if (leadId !in desk.leads) desk.load(leadId) }
    var refused by remember { mutableStateOf(false) }
    var saved by remember { mutableStateOf<Int?>(null) }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        refused = !ok
        if (ok) desk.start(leadId, context)
    }
    if (inSheet) DisposableEffect(desk) { onDispose { if (desk.draft?.leadId == leadId) desk.keep() } }
    val draft = desk.draft?.takeIf { it.leadId == leadId }
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (draft != null) {
            VoiceRecorderPanel(
                draft,
                desk.playing?.takeIf { it.id == draft.id },
                onPause = desk::pause,
                onResume = desk::resume,
                onStop = desk::stop,
                onPlay = { desk.toggle(draft.id, null) },
                onDiscard = desk::discard,
                onSave = {
                    val sec = draft.seconds
                    desk.keep()
                    if (desk.draft == null) saved = sec
                }
            )
        } else if (desk.allowed) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                AtButton(
                    stringResource(S.string.voice_note),
                    {
                        saved = null
                        if (android.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
                            refused = false
                            desk.start(leadId, context)
                        } else {
                            ask.launch(Manifest.permission.RECORD_AUDIO)
                        }
                    },
                    kind = ButtonKind.Tonal,
                    icon = AtIcons.Mic,
                    compact = true
                )
                saved?.let {
                    Text(
                        stringResource(S.string.voice_saved, VoiceNotes.clock(it)),
                        style = At.type.bodySmall,
                        color = At.colors.ok.fg,
                        modifier = Modifier.weight(1f)
                    )
                }
            }
        }
        if (refused) Text(stringResource(S.string.voice_need_mic), style = At.type.bodySmall, color = At.colors.danger.fg)
        if (inSheet) desk.problem?.let { Text(stringResource(it), style = At.type.bodySmall, color = At.colors.danger.fg) }
    }
}

/** The recorder: time, moving bars, pause and stop; after stop: listen, throw away, save. */
@Composable
internal fun VoiceRecorderPanel(
    draft: VoiceDraft,
    playing: VoicePlaying?,
    onPause: () -> Unit,
    onResume: () -> Unit,
    onStop: () -> Unit,
    onPlay: () -> Unit,
    onDiscard: () -> Unit,
    onSave: () -> Unit,
    saveText: Int = S.string.common_save
) {
    val c = At.colors
    val live = draft.phase == VoicePhase.Recording
    Column(
        Modifier.fillMaxWidth().clip(AtShape.tile).background(if (live) c.danger.bg else c.surfaceMuted).padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Box(Modifier.size(10.dp).clip(CircleShape).background(if (live) c.danger.strong else c.textFaint))
            Text(VoiceNotes.clock(draft.seconds), style = At.type.heading, color = c.text)
            Row(
                Modifier.weight(1f).height(28.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(2.dp, Alignment.End)
            ) {
                draft.levels.forEach { v ->
                    Box(
                        Modifier.width(3.dp).height((4 + 24 * v.coerceIn(0f, 1f)).dp).clip(CircleShape)
                            .background(if (live) c.danger.strong else c.textFaint)
                    )
                }
            }
        }
        Text(
            stringResource(
                when {
                    live -> S.string.voice_recording
                    draft.phase == VoicePhase.Paused -> S.string.voice_paused
                    draft.full -> S.string.voice_full
                    else -> S.string.voice_review
                }
            ),
            style = At.type.bodySmall,
            color = c.textMuted
        )
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            CircleIconButton(AtIcons.Trash2, stringResource(S.string.voice_discard), onDiscard, container = c.surface, tint = c.danger.fg)
            when (draft.phase) {
                VoicePhase.Recording ->
                    CircleIconButton(AtIcons.Pause, stringResource(S.string.voice_pause), onPause, container = c.surface)
                VoicePhase.Paused ->
                    CircleIconButton(AtIcons.Mic, stringResource(S.string.voice_resume), onResume, container = c.surface)
                VoicePhase.Review -> CircleIconButton(
                    if (playing?.playing == true) AtIcons.Pause else AtIcons.Play,
                    stringResource(S.string.voice_play),
                    onPlay,
                    container = c.surface
                )
            }
            if (draft.phase != VoicePhase.Review) {
                CircleIconButton(AtIcons.Square, stringResource(S.string.voice_stop), onStop, container = c.surface)
            }
            AtButton(stringResource(saveText), onSave, Modifier.weight(1f), icon = AtIcons.Check)
        }
    }
}

/** One recording: play, where it is, speed; when waiting, what it waits for. */
@Composable
internal fun VoiceLine(
    row: VoiceRow,
    zone: ZoneId,
    playing: VoicePlaying?,
    title: Boolean,
    onPlay: () -> Unit,
    onSeek: (Int) -> Unit,
    onFaster: () -> Unit,
    onDelete: (() -> Unit)?,
    onAgain: () -> Unit,
    /** The institution gets transcripts, so a missing one is explained. */
    transcripts: Boolean = false,
    onLine: (Int) -> Unit = {},
    onWrite: () -> Unit = {}
) {
    val c = At.colors
    val length = playing?.durationMs?.takeIf { it > 0 } ?: (row.durationSec * 1000)
    Row(Modifier.fillMaxWidth().padding(vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        CircleIconButton(
            if (playing?.playing == true) AtIcons.Pause else AtIcons.Play,
            stringResource(if (playing?.playing == true) S.string.voice_pause else S.string.voice_play),
            onPlay,
            container = c.info.bg,
            tint = c.info.fg,
            size = 40.dp
        )
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                listOfNotNull(
                    stringResource(S.string.voice_note),
                    if (title) voiceContext(row.context)?.let { stringResource(it) } else null,
                    VoiceNotes.clock(row.durationSec)
                ).joinToString(" · "),
                style = At.type.name,
                color = c.text
            )
            if (playing != null && !playing.loading) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Slider(
                        value = playing.positionMs.toFloat().coerceIn(0f, length.toFloat()),
                        onValueChange = { onSeek(it.toInt()) },
                        valueRange = 0f..length.toFloat().coerceAtLeast(1f),
                        modifier = Modifier.weight(1f).height(32.dp)
                    )
                    Text(VoiceNotes.clock(playing.positionMs / 1000), style = At.type.caption, color = c.textMuted)
                    FilterPill(speedText(playing.speed), selected = playing.speed != 1f, onClick = onFaster)
                }
            } else if (playing != null) {
                Text(stringResource(S.string.voice_loading), style = At.type.bodySmall, color = c.textMuted)
            }
            if (title) {
                Text(
                    listOfNotNull(LeadTime.dayTime(row.at, zone), row.by).joinToString(" · "),
                    style = At.type.caption,
                    color = c.textMuted
                )
            }
            when {
                row.error != null -> {
                    Text(stringResource(S.string.voice_refused, row.error.orEmpty()), style = At.type.bodySmall, color = c.danger.fg)
                    TextButton(onClick = onAgain) { Text(stringResource(S.string.voice_again)) }
                }
                row.waiting -> Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    Icon(AtIcons.Clock, null, Modifier.size(14.dp), tint = c.warn.fg)
                    Text(stringResource(S.string.voice_uploading), style = At.type.bodySmall, color = c.warn.fg)
                }
                else -> Transcript(row, playing, transcripts, onLine, onWrite)
            }
        }
        if (onDelete != null) IconAction(AtIcons.Trash2, stringResource(S.string.voice_delete), onDelete, tint = c.textMuted)
    }
}

/** What was said, line by line with its time; a tap plays from there and the line being said is marked. */
@Composable
private fun Transcript(row: VoiceRow, playing: VoicePlaying?, on: Boolean, onLine: (Int) -> Unit, onWrite: () -> Unit) {
    val c = At.colors
    var all by remember(row.id) { mutableStateOf(false) }
    if (row.segments.isNotEmpty()) {
        val now = if (playing != null && !playing.loading) VoiceNotes.line(row.segments, playing.positionMs) else -1
        // the marked line is always among the lines that show
        val shown = if (all || row.segments.size <= LINES + 1 || now >= LINES) row.segments else row.segments.take(LINES)
        shown.forEachIndexed { i, line ->
            Row(
                Modifier.fillMaxWidth().clip(AtShape.control).background(if (i == now) c.info.bg else Color.Transparent)
                    .clickable(role = Role.Button) { onLine(line.fromMs) }.padding(horizontal = 6.dp, vertical = 4.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Text(
                    VoiceNotes.clock(line.fromMs / 1000),
                    style = At.type.caption.copy(lineHeight = At.type.bodySmall.lineHeight),
                    color = c.textMuted
                )
                Text(line.t, style = At.type.bodySmall, color = if (i == now) c.info.fg else c.textBody)
            }
        }
        if (row.segments.size > shown.size || all) {
            TextButton(onClick = { all = !all }) { Text(stringResource(if (all) S.string.lp_view_less else S.string.voice_text_all)) }
        }
        return
    }
    if (!on) return
    when (row.transcript) {
        "pending" -> Text(stringResource(S.string.voice_text_pending), style = At.type.bodySmall, color = c.textMuted)
        "done" -> Text(stringResource(S.string.voice_text_empty), style = At.type.bodySmall, color = c.textMuted)
        "limit" -> Text(stringResource(S.string.voice_text_limit), style = At.type.bodySmall, color = c.textMuted)
        else -> Row(verticalAlignment = Alignment.CenterVertically) {
            if (row.transcript == "failed") {
                Text(stringResource(S.string.voice_text_failed), Modifier.weight(1f), style = At.type.bodySmall, color = c.textMuted)
            }
            TextButton(onClick = onWrite) {
                Text(stringResource(if (row.transcript == "failed") S.string.voice_again else S.string.voice_text_write))
            }
        }
    }
}

private const val LINES = 3

private fun speedText(speed: Float) = (if (speed % 1f == 0f) speed.toInt().toString() else speed.toString()) + "×"

private fun voiceContext(context: String): Int? = when (context) {
    "call" -> S.string.voice_ctx_call
    "whatsapp" -> S.string.voice_ctx_whatsapp
    "visit" -> S.string.voice_ctx_visit
    "stage" -> S.string.voice_ctx_stage
    "lost" -> S.string.voice_ctx_lost
    "reopen" -> S.string.voice_ctx_reopen
    "follow_up" -> S.string.voice_ctx_follow_up
    "fee" -> S.string.voice_ctx_fee
    "payment" -> S.string.voice_ctx_payment
    "discount" -> S.string.voice_ctx_discount
    "refund" -> S.string.voice_ctx_refund
    "admission" -> S.string.voice_ctx_admission
    "cancel" -> S.string.voice_ctx_cancel
    "papers" -> S.string.voice_ctx_papers
    "handover" -> S.string.voice_ctx_handover
    else -> null
}

/** A recording on the lead page with its own controls and the "delete it?" question. */
@Composable
internal fun VoiceEntry(desk: VoiceDesk, leadId: String, row: VoiceRow, zone: ZoneId, title: Boolean) {
    var asking by remember(row.id) { mutableStateOf(false) }
    VoiceLine(
        row,
        zone,
        desk.playing?.takeIf { it.id == row.id },
        title,
        onPlay = { desk.toggle(row.id, row.path) },
        onSeek = desk::seek,
        onFaster = desk::faster,
        onDelete = if (row.canDelete) {
            { asking = true }
        } else {
            null
        },
        onAgain = { desk.store.again(row.id) },
        transcripts = desk.leads[leadId]?.transcripts == true,
        onLine = { desk.playFrom(row.id, row.path, it) },
        onWrite = { desk.writeText(leadId, row.id) }
    )
    if (asking) {
        AlertDialog(
            onDismissRequest = { asking = false },
            text = { Text(stringResource(if (row.waiting) S.string.voice_delete_waiting else S.string.voice_delete_ask)) },
            confirmButton = {
                TextButton(onClick = {
                    asking = false
                    desk.delete(leadId, row)
                }) { Text(stringResource(S.string.voice_delete)) }
            },
            dismissButton = { TextButton(onClick = { asking = false }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
}

/** What went wrong, and Undo after a delete. */
@Composable
internal fun VoiceNotices(desk: VoiceDesk, leadId: String) {
    desk.problem?.let {
        Banner(
            stringResource(it),
            At.colors.danger,
            icon = AtIcons.TriangleAlert,
            action = stringResource(S.string.common_ok),
            onAction = desk::clearProblem
        )
    }
    if (desk.deleted?.first == leadId) {
        Banner(
            stringResource(S.string.voice_deleted),
            At.colors.neutral,
            icon = AtIcons.Trash2,
            action = stringResource(S.string.calls_undo),
            onAction = desk::undoDelete
        )
    }
}
