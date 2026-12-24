package com.sparcleads.atracker.feature.leads

import android.Manifest
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.SupportChat
import com.sparcleads.atracker.core.model.SupportFile
import com.sparcleads.atracker.core.model.SupportMsg
import com.sparcleads.atracker.core.model.SupportText
import com.sparcleads.atracker.core.model.SupportTopic
import com.sparcleads.atracker.core.model.VoiceNotes
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.CircleIconButton
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.Tone
import java.io.ByteArrayOutputStream
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

// Contact developer (§8.1): one chat with support. A message can open a topic (🐞 problem, 💡 idea, ❓ question)
// that has its own status; replies join the topic they answer. Pictures go to a private bucket.

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SupportChatScreen(repo: LeadRepository, appVersion: String, lastScreen: String?, onBack: () -> Unit) {
    var chat by remember { mutableStateOf<SupportChat?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var tick by remember { mutableIntStateOf(0) }
    var text by remember { mutableStateOf("") }
    var topicKind by remember { mutableStateOf<String?>(null) }
    var replyTo by remember { mutableStateOf<String?>(null) }
    var sending by remember { mutableStateOf(false) }
    var menuFor by remember { mutableStateOf<SupportMsg?>(null) }
    val pictures = remember { mutableStateListOf<ByteArray>() }
    val images = remember { mutableStateMapOf<String, ImageBitmap?>() }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val scroll = rememberScrollState()
    val zone = remember { ZoneId.systemDefault() }
    val desk = LocalVoice.current
    var voice by remember { mutableStateOf<SupportVoice?>(null) }
    val recording = desk?.draft?.takeIf { it.leadId == VoiceDesk.SUPPORT }
    var refused by remember { mutableStateOf(false) }
    val askMic = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        refused = !ok
        if (ok) desk?.start(VoiceDesk.SUPPORT, VoiceDesk.SUPPORT, SupportText.VOICE_MINUTES)
    }
    // leaving the chat throws an unfinished recording away, as it does with typed text
    DisposableEffect(desk) {
        onDispose {
            if (desk?.draft?.leadId == VoiceDesk.SUPPORT) desk.discard()
            desk?.stopPlaying()
        }
    }
    BackHandler(onBack = onBack)

    // read now, then every 10 seconds while the chat is open
    LaunchedEffect(tick) {
        while (true) {
            repo.supportChat().onSuccess { ch ->
                val grew = ch.messages.size != chat?.messages?.size
                chat = ch
                error = null
                if (grew) {
                    repo.supportMarkRead()
                    delay(50)
                    scroll.animateScrollTo(scroll.maxValue)
                }
            }.onFailure { if (chat == null) error = it.message }
            delay(10_000)
        }
    }
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(3)) { uris ->
        scope.launch {
            uris.take(3 - pictures.size).forEach { uri -> shrink(context, uri)?.let { pictures.add(it) } }
        }
    }
    fun send() {
        val body = text.trim()
        if (sending || recording != null || (body.isEmpty() && pictures.isEmpty() && voice == null) ||
            (topicKind != null && body.isEmpty())
        ) {
            return
        }
        sending = true
        error = null
        scope.launch {
            val files = mutableListOf<SupportFile>()
            for (p in pictures.toList()) {
                val path = repo.supportUpload(p, "jpg", "image/jpeg").onFailure { error = it.message }.getOrNull()
                if (path == null) {
                    sending = false
                    return@launch
                }
                files.add(SupportFile(path, "image"))
            }
            voice?.let { v ->
                val path = repo.supportUpload(v.bytes, "m4a", "audio/mp4").onFailure { error = it.message }.getOrNull()
                if (path == null) {
                    sending = false
                    return@launch
                }
                files.add(SupportFile(path, "voice"))
            }
            val info = if (topicKind != null) {
                mapOf(
                    "app" to appVersion,
                    "android" to Build.VERSION.RELEASE,
                    "device" to "${Build.MANUFACTURER} ${Build.MODEL}",
                    "screen" to (lastScreen ?: "")
                )
            } else {
                emptyMap()
            }
            repo.supportSend(body, files, if (topicKind == null) replyTo else null, topicKind, info).onSuccess {
                text = ""
                topicKind = null
                replyTo = null
                pictures.clear()
                voice = null
                tick++
            }.onFailure { error = it.message }
            sending = false
        }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding().imePadding()) {
        AtTopBar(stringResource(S.string.support_title), onBack = onBack, subtitle = stringResource(S.string.support_sub))
        Column(
            Modifier.weight(1f).verticalScroll(scroll).padding(start = 16.dp, end = 16.dp, bottom = 12.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            val ch = chat
            if (ch != null && ch.messages.isEmpty()) {
                Banner(stringResource(S.string.support_intro), c.info, icon = AtIcons.MessageCircle)
            }
            Text(stringResource(S.string.shot_tip), style = At.type.bodySmall, color = c.textMuted)
            val open = ch?.topics?.filter { it.open }.orEmpty()
            if (open.isNotEmpty()) {
                CapText(stringResource(S.string.support_open_topics))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    open.forEach { t ->
                        FilterPill(SupportText.topicEmoji(t.kind) + " " + t.message.take(24), false, {
                            // answering a topic: reply to its card
                            replyTo = ch?.messages?.firstOrNull { it.kind == "topic" && it.topicId == t.id }?.id
                        })
                    }
                }
            }
            val seenId = ch?.lastSeenMine()
            ch?.messages?.forEach { m ->
                Message(ch, m, zone, images, repo, seenId == m.id, onMenu = { menuFor = m }, onStatus = { t, s ->
                    scope.launch { repo.supportTopicStatus(t, s).onSuccess { tick++ }.onFailure { error = it.message } }
                })
            }
        }
        // the composer: a topic kind, the message replied to, pictures, then the text
        Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(
                    "bug" to S.string.support_kind_bug,
                    "idea" to S.string.support_kind_idea,
                    "question" to S.string.support_kind_question
                )
                    .forEach { (k, label) ->
                        FilterPill(SupportText.topicEmoji(k) + " " + stringResource(label), topicKind == k, {
                            topicKind = if (topicKind == k) null else k
                            if (topicKind != null) replyTo = null
                        })
                    }
            }
            chat?.message(replyTo)?.let { r ->
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        "↩ " + r.shortText().take(60),
                        style = At.type.bodySmall,
                        color = c.textMuted,
                        modifier = Modifier.weight(1f)
                    )
                    TextButton(onClick = { replyTo = null }) { Text("✕") }
                }
            }
            if (pictures.isNotEmpty()) {
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                    pictures.forEachIndexed { i, p ->
                        val bmp = remember(p) { BitmapFactory.decodeByteArray(p, 0, p.size)?.asImageBitmap() }
                        bmp?.let {
                            Image(
                                it,
                                null,
                                Modifier.size(48.dp).clip(AtShape.tile).clickable { pictures.removeAt(i) },
                                contentScale = ContentScale.Crop
                            )
                        }
                    }
                    Text(stringResource(S.string.support_tap_remove), style = At.type.label, color = c.textMuted)
                }
            }
            if (recording != null && desk != null) {
                VoiceRecorderPanel(
                    recording,
                    desk.playing?.takeIf { it.id == recording.id },
                    onPause = desk::pause,
                    onResume = desk::resume,
                    onStop = desk::stop,
                    onPlay = { desk.toggle(recording.id, null) },
                    onDiscard = desk::discard,
                    onSave = { voice = desk.take() },
                    saveText = S.string.support_voice_add
                )
            }
            voice?.let { v -> VoiceChip(v.seconds) { voice = null } }
            if (refused) Text(stringResource(S.string.voice_need_mic), style = At.type.bodySmall, color = c.danger.fg)
            desk?.problem?.let { Text(stringResource(it), style = At.type.bodySmall, color = c.danger.fg) }
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (desk != null && recording == null && voice == null) {
                    IconAction(AtIcons.Mic, stringResource(S.string.voice_note), {
                        if (context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
                            refused = false
                            desk.start(VoiceDesk.SUPPORT, VoiceDesk.SUPPORT, SupportText.VOICE_MINUTES)
                        } else {
                            askMic.launch(Manifest.permission.RECORD_AUDIO)
                        }
                    })
                }
                TextButton(
                    onClick = { pick.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
                    enabled = pictures.size < 3 && !sending
                ) { Text("📷") }
                OutlinedTextField(
                    value = text,
                    onValueChange = { text = it.take(4000) },
                    placeholder = {
                        Text(stringResource(if (topicKind != null) S.string.support_hint_topic else S.string.support_hint))
                    },
                    maxLines = 5,
                    modifier = Modifier.weight(1f)
                )
                TextButton(
                    onClick = {
                        send()
                    },
                    enabled = !sending && recording == null &&
                        (text.isNotBlank() || ((pictures.isNotEmpty() || voice != null) && topicKind == null))
                ) {
                    Text("➤")
                }
            }
        }
    }
    menuFor?.let { m ->
        MessageMenu(
            m,
            onDismiss = { menuFor = null },
            onReply = {
                replyTo = m.id
                topicKind = null
                menuFor = null
            },
            onReact = { e ->
                menuFor = null
                scope.launch { repo.supportReact(m.id, e).onSuccess { tick++ }.onFailure { error = it.message } }
            },
            onCopy = {
                copy(context, m.body)
                menuFor = null
            },
            onDelete = {
                menuFor = null
                scope.launch { repo.supportDelete(m.id).onSuccess { tick++ }.onFailure { error = it.message } }
            }
        )
    }
}

@OptIn(ExperimentalFoundationApi::class, ExperimentalLayoutApi::class)
@Composable
private fun Message(
    chat: SupportChat,
    m: SupportMsg,
    zone: ZoneId,
    images: MutableMap<String, ImageBitmap?>,
    repo: LeadRepository,
    seen: Boolean,
    onMenu: () -> Unit,
    onStatus: (String, String) -> Unit
) {
    val c = At.colors
    val time = SupportText.instant(m.createdAt)?.atZone(zone)?.format(DateTimeFormatter.ofPattern("d MMM, h:mm a")) ?: ""
    if (m.kind == "status") {
        Text(
            m.body + " · " + time,
            style = At.type.label,
            color = c.textMuted,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth()
        )
        return
    }
    if (m.deleted) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = if (m.mine) Arrangement.End else Arrangement.Start) {
            Text(stringResource(S.string.support_deleted), style = At.type.bodySmall, color = c.textMuted)
        }
        return
    }
    val topic = chat.topic(m.topicId)
    Row(Modifier.fillMaxWidth(), horizontalArrangement = if (m.mine) Arrangement.End else Arrangement.Start) {
        Column(Modifier.widthIn(max = 320.dp), horizontalAlignment = if (m.mine) Alignment.End else Alignment.Start) {
            Column(
                Modifier
                    .clip(AtShape.tile)
                    .background(if (m.mine) c.info.bg else c.surface)
                    .combinedClickable(onClick = {}, onLongClick = onMenu)
                    .padding(horizontal = 12.dp, vertical = 8.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                if (m.fromSupport) Text("🛠️ " + stringResource(S.string.support_team), style = At.type.label, color = c.textMuted)
                if (m.kind == "topic" && topic != null) {
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            SupportText.topicEmoji(topic.kind) + " " + stringResource(kindLabel(topic.kind)),
                            style = At.type.label,
                            color = c.text
                        )
                        Pill(stringResource(statusLabel(topic.status)), statusTone(topic.status))
                    }
                } else if (m.kind == "topic") {
                    Text("🗂️", style = At.type.label)
                }
                chat.message(m.replyTo)?.let { r ->
                    Text("↩ " + r.shortText().take(80), style = At.type.bodySmall, color = c.textMuted)
                }
                if (m.body.isNotBlank()) Text(m.body, style = At.type.body, color = c.text)
                if (m.files.isNotEmpty()) {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        m.files.filter { it.type == "image" }.forEach { f -> Picture(f.path, images, repo) }
                    }
                }
                m.files.filter { it.type == "voice" }.forEach { SupportVoiceLine(it.path) }
                if (m.kind == "topic" && topic != null && m.mine) {
                    if (topic.open) {
                        OutlinedButton(onClick = { onStatus(topic.id, "done") }) { Text("✅ " + stringResource(S.string.support_mark_done)) }
                    } else {
                        OutlinedButton(onClick = { onStatus(topic.id, "new") }) { Text("↩ " + stringResource(S.string.support_reopen)) }
                    }
                }
            }
            if (m.reactions.isNotEmpty()) {
                Text(
                    m.reactions.entries.joinToString("  ") { (e, who) ->
                        if (who.size >
                            1
                        ) {
                            "$e ${who.size}"
                        } else {
                            e
                        }
                    },
                    style = At.type.label
                )
            }
            Text(
                time + if (seen) " · ✓✓ " + stringResource(S.string.support_seen) else "",
                style = At.type.label,
                color = c.textMuted
            )
        }
    }
}

/** The recording that goes with the next message. */
@Composable
internal fun VoiceChip(seconds: Int, onRemove: () -> Unit) {
    val c = At.colors
    Row(
        Modifier.clip(AtShape.tile).background(c.info.bg).padding(start = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Icon(AtIcons.Mic, null, Modifier.size(18.dp), tint = c.info.fg)
        Text(stringResource(S.string.voice_note) + " · " + VoiceNotes.clock(seconds), style = At.type.body, color = c.text)
        IconAction(AtIcons.Trash2, stringResource(S.string.voice_discard), onRemove, tint = c.danger.fg)
    }
}

/** A voice note in a message: play and pause, and how far it is. */
@Composable
internal fun SupportVoiceLine(path: String) {
    val c = At.colors
    val desk = LocalVoice.current
    val p = desk?.playing?.takeIf { it.id == path }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        CircleIconButton(
            if (p?.playing == true) AtIcons.Pause else AtIcons.Play,
            stringResource(if (p?.playing == true) S.string.voice_pause else S.string.voice_play),
            { desk?.toggle(path, path, support = true) },
            container = c.info.bg,
            tint = c.info.fg,
            size = 40.dp
        )
        Text(
            when {
                p == null -> stringResource(S.string.voice_note)
                p.loading -> stringResource(S.string.voice_loading)
                else -> VoiceNotes.clock(p.positionMs / 1000) + " / " + VoiceNotes.clock(p.durationMs / 1000)
            },
            style = At.type.body,
            color = c.text
        )
    }
}

@Composable
private fun Picture(path: String, images: MutableMap<String, ImageBitmap?>, repo: LeadRepository) {
    var big by remember { mutableStateOf(false) }
    LaunchedEffect(path) {
        if (!images.containsKey(path)) {
            images[path] = null
            val bytes = repo.supportDownload(path).getOrNull()
            images[path] =
                bytes?.let { withContext(Dispatchers.Default) { BitmapFactory.decodeByteArray(it, 0, it.size)?.asImageBitmap() } }
        }
    }
    val bmp = images[path]
    if (bmp == null) {
        Box(Modifier.size(96.dp).clip(AtShape.tile).background(At.colors.surfaceMuted), contentAlignment = Alignment.Center) { Text("📷") }
    } else {
        Image(bmp, null, Modifier.size(96.dp).clip(AtShape.tile).clickable { big = true }, contentScale = ContentScale.Crop)
        if (big) {
            AlertDialog(
                onDismissRequest = { big = false },
                text = { Image(bmp, null, Modifier.fillMaxWidth(), contentScale = ContentScale.Fit) },
                confirmButton = { TextButton(onClick = { big = false }) { Text(stringResource(S.string.common_close)) } }
            )
        }
    }
}

@Composable
private fun MessageMenu(
    m: SupportMsg,
    onDismiss: () -> Unit,
    onReply: () -> Unit,
    onReact: (String) -> Unit,
    onCopy: () -> Unit,
    onDelete: () -> Unit
) {
    val sent = SupportText.instant(m.createdAt)?.toEpochMilli()
    val canDelete = SupportText.canDelete(m, System.currentTimeMillis(), sent)
    AlertDialog(
        onDismissRequest = onDismiss,
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                    SupportText.REACTIONS.forEach { e -> TextButton(onClick = { onReact(e) }) { Text(e) } }
                }
                TextButton(onClick = onReply) { Text("↩ " + stringResource(S.string.support_reply)) }
                if (m.body.isNotBlank()) TextButton(onClick = onCopy) { Text("📋 " + stringResource(S.string.support_copy)) }
                if (canDelete) TextButton(onClick = onDelete) { Text("🗑️ " + stringResource(S.string.support_delete)) }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_close)) } }
    )
}

private fun kindLabel(kind: String): Int = when (kind) {
    "idea" -> S.string.support_kind_idea
    "question" -> S.string.support_kind_question
    else -> S.string.support_kind_bug
}

private fun statusLabel(status: String): Int = when (status) {
    "seen" -> S.string.support_st_seen
    "working" -> S.string.support_st_working
    "done" -> S.string.support_st_done
    "wont" -> S.string.support_st_wont
    else -> S.string.support_st_new
}

@Composable
private fun statusTone(status: String): Tone = when (status) {
    "working" -> At.colors.warn
    "done" -> At.colors.ok
    "wont" -> At.colors.neutral
    "seen" -> At.colors.sky
    else -> At.colors.info
}

private fun copy(context: Context, text: String) {
    (context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager)?.setPrimaryClip(ClipData.newPlainText("message", text))
}

/** A picked picture as a JPEG of at most 1600 px on the long side (bucket limit 5 MB). */
private suspend fun shrink(context: Context, uri: Uri): ByteArray? = withContext(Dispatchers.IO) {
    runCatching {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        context.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= 1600) sample *= 2
        val bmp = context.contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
        } ?: return@runCatching null
        val scale = 1600f / maxOf(bmp.width, bmp.height)
        val out = if (scale < 1f) Bitmap.createScaledBitmap(bmp, (bmp.width * scale).toInt(), (bmp.height * scale).toInt(), true) else bmp
        ByteArrayOutputStream().use { s ->
            out.compress(Bitmap.CompressFormat.JPEG, 80, s)
            s.toByteArray()
        }
    }.getOrNull()
}
