package com.sparcleads.atracker.feature.leads

import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.SupChat
import com.sparcleads.atracker.core.model.SupChatAction
import com.sparcleads.atracker.core.model.SupChatList
import com.sparcleads.atracker.core.model.SupChatMsg
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import java.io.File
import java.time.ZoneId
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

// The Supervisor chat (§7.3 7.8): Super Admins ask about their numbers; each answer brings links to leads
// and people, the sources it read, and actions that run only after "Yes, do it".

/** The chats: pinned first, with today's used / daily count and starter questions. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SupervisorChatListScreen(repo: LeadRepository, onOpenChat: (String) -> Unit, onBack: () -> Unit) {
    var list by remember { mutableStateOf<SupChatList?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    BackHandler(onBack = onBack)
    LaunchedEffect(reload) {
        repo.supervisorChatList().onSuccess {
            list = it
            error = null
        }.onFailure { error = it.message }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar("🤖 " + stringResource(S.string.supchat_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            error?.let {
                Banner(it, c.danger, icon = AtIcons.TriangleAlert, action = stringResource(S.string.sup_retry), onAction = { reload++ })
            }
            val l = list ?: return@Column
            if (!l.owner) {
                EmptyState(stringResource(S.string.supchat_owner_only))
                return@Column
            }
            if (!l.ready) {
                EmptyState(stringResource(S.string.supchat_off), body = stringResource(S.string.supchat_off_d))
                return@Column
            }
            Text(
                stringResource(S.string.supchat_used, l.used.toString(), l.daily.toString()),
                style = At.type.bodySmall,
                color = c.textMuted
            )
            Button(onClick = {
                onOpenChat("new")
            }, modifier = Modifier.fillMaxWidth()) { Text("➕ " + stringResource(S.string.supchat_new)) }
            if (l.chats.isEmpty()) {
                CapText(stringResource(S.string.supchat_try))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    starters().forEach { q -> FilterPill(q, false, { onOpenChat("new?q=" + java.net.URLEncoder.encode(q, "UTF-8")) }) }
                }
            }
            l.chats.forEach { ch ->
                AtCard(Modifier.fillMaxWidth(), onClick = { onOpenChat(ch.id) }) {
                    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text((if (ch.pinned) "📌 " else "") + ch.title, style = At.type.name, color = c.text, maxLines = 1)
                        ch.last?.let { Text(it, style = At.type.bodySmall, color = c.textMuted, maxLines = 2) }
                    }
                }
            }
        }
    }
}

@Composable
private fun starters(): List<String> = listOf(
    stringResource(S.string.supchat_q1),
    stringResource(S.string.supchat_q2),
    stringResource(S.string.supchat_q3),
    stringResource(S.string.supchat_q4)
)

/** One chat ([chatId] "new" starts one; [first] fills the box). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SupervisorChatScreen(
    repo: LeadRepository,
    zone: ZoneId,
    chatId: String,
    first: String?,
    onOpenLead: (String) -> Unit,
    onOpenPerson: (String) -> Unit,
    onBack: () -> Unit
) {
    var id by rememberSaveable { mutableStateOf(chatId.takeIf { it != "new" }) }
    var chat by remember { mutableStateOf<SupChat?>(null) }
    var text by rememberSaveable { mutableStateOf(first.orEmpty()) }
    var error by remember { mutableStateOf<String?>(null) }
    var sending by remember { mutableStateOf(false) }
    var tick by remember { mutableIntStateOf(0) }
    var menu by remember { mutableStateOf(false) }
    var rename by remember { mutableStateOf<String?>(null) }
    var askDelete by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    BackHandler(onBack = onBack)
    LaunchedEffect(id, tick) {
        val cid = id ?: return@LaunchedEffect
        // read, then keep reading while an answer is coming
        for (i in 0 until 90) {
            val ch = repo.supervisorChatGet(cid).onFailure { error = it.message }.getOrNull() ?: return@LaunchedEffect
            chat = ch
            if (!ch.waiting) return@LaunchedEffect
            delay(3_000)
        }
    }
    fun send(q: String) {
        if (q.trim().length < 2 || sending) return
        error = null
        sending = true
        scope.launch {
            repo.supervisorChatSend(id, q.trim()).onSuccess {
                text = ""
                id = it.chatId
                tick++
            }.onFailure { error = it.message }
            sending = false
        }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding().imePadding()) {
        AtTopBar(
            chat?.title?.ifBlank { null } ?: stringResource(S.string.supchat_new),
            onBack = onBack,
            actions = {
                if (id != null) TextButton(onClick = { menu = !menu }) { Text("⋯") }
            }
        )
        if (menu && chat != null) {
            Row(Modifier.padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                TextButton(onClick = {
                    menu = false
                    scope.launch { repo.supervisorChatEdit(chat!!.id, pinned = !chat!!.pinned).onSuccess { tick++ } }
                }) { Text("📌 " + stringResource(if (chat!!.pinned) S.string.supchat_unpin else S.string.supchat_pin)) }
                TextButton(onClick = {
                    menu = false
                    rename = chat!!.title
                }) { Text("✏️ " + stringResource(S.string.supchat_rename)) }
                TextButton(onClick = {
                    menu = false
                    askDelete = true
                }) { Text("🗑️ " + stringResource(S.string.supchat_delete)) }
            }
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            val ch = chat
            if (ch == null || ch.messages.isEmpty()) {
                CapText(stringResource(S.string.supchat_try))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    starters().forEach { q -> FilterPill(q, false, { text = q }) }
                }
            }
            ch?.messages?.forEach { m ->
                if (m.role == "user") {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                        AtCard(Modifier.widthIn(max = 320.dp)) { Text(m.body, style = At.type.body, color = c.text) }
                    }
                } else {
                    Answer(repo, zone, ch, m, onOpenLead, onOpenPerson, onChanged = { tick++ }, onRetry = {
                        ch.questionFor(m.id)?.let { send(it) }
                    }, context = context)
                }
            }
        }
        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
                value = text,
                onValueChange = { text = it.take(2000) },
                placeholder = { Text(stringResource(S.string.supchat_hint)) },
                maxLines = 4,
                modifier = Modifier.weight(1f)
            )
            TextButton(onClick = { send(text) }, enabled = !sending && text.trim().length >= 2 && chat?.waiting != true) {
                Text("➤")
            }
        }
    }
    rename?.let { now ->
        AlertDialog(
            onDismissRequest = { rename = null },
            title = { Text(stringResource(S.string.supchat_rename)) },
            text = { OutlinedTextField(value = now, onValueChange = { rename = it.take(80) }, singleLine = true) },
            confirmButton = {
                TextButton(onClick = {
                    val t = now
                    rename = null
                    scope.launch { repo.supervisorChatEdit(chat!!.id, title = t).onSuccess { tick++ } }
                }) { Text(stringResource(S.string.common_save)) }
            },
            dismissButton = { TextButton(onClick = { rename = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
    if (askDelete) {
        AlertDialog(
            onDismissRequest = { askDelete = false },
            title = { Text(stringResource(S.string.supchat_delete_q)) },
            confirmButton = {
                TextButton(onClick = {
                    askDelete = false
                    scope.launch { repo.supervisorChatEdit(chat!!.id, delete = true).onSuccess { onBack() } }
                }) { Text(stringResource(S.string.supchat_delete)) }
            },
            dismissButton = { TextButton(onClick = { askDelete = false }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Answer(
    repo: LeadRepository,
    zone: ZoneId,
    chat: SupChat,
    m: SupChatMsg,
    onOpenLead: (String) -> Unit,
    onOpenPerson: (String) -> Unit,
    onChanged: () -> Unit,
    onRetry: () -> Unit,
    context: Context
) {
    val c = At.colors
    val scope = rememberCoroutineScope()
    var error by remember(m.id) { mutableStateOf<String?>(null) }
    var confirm by remember(m.id) { mutableStateOf<Int?>(null) }
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            when {
                m.waiting -> Text("🤖 " + stringResource(S.string.supai_thinking), style = At.type.bodySmall, color = c.textMuted)
                m.status == "failed" -> {
                    Text(
                        stringResource(S.string.supai_failed) + (m.error?.let { " ($it)" } ?: ""),
                        style = At.type.bodySmall,
                        color = c.danger.fg
                    )
                    OutlinedButton(onClick = onRetry) { Text("🔄 " + stringResource(S.string.supchat_retry)) }
                }
                else -> {
                    Text(m.body, style = At.type.body, color = c.text)
                    if (m.data.links.isNotEmpty()) {
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            m.data.links.forEach { l ->
                                FilterPill((if (l.type == "lead") "👤 " else "🧑‍💼 ") + l.name, false, {
                                    if (l.type == "lead") onOpenLead(l.id) else onOpenPerson(l.id)
                                })
                            }
                        }
                    }
                    m.data.actions.forEachIndexed { i, a ->
                        ActionCard(a, zone, onYes = {
                            if (a.type == "hand_over") confirm = i else act(repo, m, i, true, scope, onChanged) { error = it }
                        }, onNo = { act(repo, m, i, false, scope, onChanged) { error = it } })
                    }
                    error?.let { Text(it, style = At.type.bodySmall, color = c.danger.fg) }
                    if (m.data.sources.isNotEmpty()) {
                        val names = m.data.sources.map { sourceName(it) }
                        Text(
                            stringResource(S.string.supchat_sources, names.joinToString(", ")),
                            style = At.type.label,
                            color = c.textMuted
                        )
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                        TextButton(onClick = { copyText(context, m.body) }) { Text("📋 " + stringResource(S.string.supchat_copy)) }
                        TextButton(onClick = { shareChatText(context, m.body) }) { Text("📤 " + stringResource(S.string.supchat_share)) }
                        TextButton(onClick = {
                            scope.launch { sharePdf(context, chat.questionFor(m.id).orEmpty(), m.body, chat.title) }
                        }) { Text("📄 PDF") }
                    }
                }
            }
        }
    }
    confirm?.let { i ->
        AlertDialog(
            onDismissRequest = { confirm = null },
            title = { Text(stringResource(S.string.supchat_hand_over_q)) },
            confirmButton = {
                TextButton(onClick = {
                    confirm = null
                    act(repo, m, i, true, scope, onChanged) { error = it }
                }) { Text(stringResource(S.string.supchat_hand_over_yes)) }
            },
            dismissButton = { TextButton(onClick = { confirm = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
}

private fun act(
    repo: LeadRepository,
    m: SupChatMsg,
    i: Int,
    yes: Boolean,
    scope: kotlinx.coroutines.CoroutineScope,
    onChanged: () -> Unit,
    onError: (String?) -> Unit
) {
    onError(null)
    scope.launch { repo.supervisorChatAct(m.id, i, yes).onSuccess { onChanged() }.onFailure { onError(it.message) } }
}

@Composable
private fun ActionCard(a: SupChatAction, zone: ZoneId, onYes: () -> Unit, onNo: () -> Unit) {
    val c = At.colors
    val what = when (a.type) {
        "follow_up" -> stringResource(S.string.supchat_act_follow_up, a.leadName.orEmpty(), LeadTime.dayTime(a.dueAt, zone).orEmpty())
        "hand_over" -> stringResource(S.string.supchat_act_hand_over, a.leadNames.joinToString(", "), a.toName.orEmpty())
        else -> stringResource(S.string.supchat_act_message, a.toName.orEmpty())
    }
    Column(
        Modifier.fillMaxWidth().background(c.surfaceMuted, AtShape.control).padding(10.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        Text("⚡ $what", style = At.type.name, color = c.text)
        val extra = if (a.type == "message") a.text else a.note
        if (!extra.isNullOrBlank()) Text(extra, style = At.type.bodySmall, color = c.textMuted)
        when (a.state) {
            "yes" -> Text("✅ " + stringResource(S.string.supchat_done), style = At.type.label, color = c.ok.fg)
            "no" -> Text(stringResource(S.string.supchat_skipped), style = At.type.label, color = c.textMuted)
            else -> Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Button(onClick = onYes) { Text(stringResource(S.string.supchat_yes)) }
                TextButton(onClick = onNo) { Text(stringResource(S.string.supchat_no)) }
            }
        }
    }
}

@Composable
private fun sourceName(k: String): String = stringResource(
    when (k) {
        "overview" -> S.string.supchat_src_overview
        "team" -> S.string.supchat_src_team
        "person" -> S.string.supchat_src_person
        "lead" -> S.string.supchat_src_lead
        "pipeline" -> S.string.supchat_src_pipeline
        "forecast" -> S.string.supchat_src_forecast
        "objections" -> S.string.supchat_src_objections
        "not_now" -> S.string.supchat_src_not_now
        "fees" -> S.string.supchat_src_fees
        "bank" -> S.string.supchat_src_bank
        "findings" -> S.string.supchat_src_findings
        "reports" -> S.string.supchat_src_reports
        else -> S.string.supchat_src_activity
    }
)

private fun shareChatText(context: Context, text: String) {
    val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
    runCatching { context.startActivity(Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
}

/** A4 portrait: the question as the heading, then the answer; Bangla is shaped by the system fonts. */
private suspend fun sharePdf(context: Context, question: String, answer: String, title: String) {
    val file = withContext(Dispatchers.IO) {
        val dir = File(context.cacheDir, "exports").apply { mkdirs() }
        dir.listFiles()?.forEach { it.delete() }
        File(dir, "supervisor-answer.pdf").apply { writeAnswerPdf(this, title, question, answer) }
    }
    val uri = FileProvider.getUriForFile(context, context.packageName + ".files", file)
    val send = Intent(Intent.ACTION_SEND).apply {
        type = "application/pdf"
        putExtra(Intent.EXTRA_STREAM, uri)
        putExtra(Intent.EXTRA_SUBJECT, title)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    runCatching { context.startActivity(Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
}

private fun writeAnswerPdf(file: File, title: String, question: String, answer: String) {
    val pw = 595
    val ph = 842
    val margin = 40
    val width = pw - 2 * margin
    fun paint(size: Float, bold: Boolean, color: Int = Color.BLACK) = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = size
        this.color = color
        typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
    }
    val blocks = buildList {
        add(title to paint(16f, true))
        if (question.isNotBlank()) add("❓ $question" to paint(12f, true, Color.DKGRAY))
        answer.split("\n").forEach { line ->
            val p = if (line.startsWith("#")) paint(13f, true) else paint(11f, false)
            add(line.trimStart('#', ' ') to p)
        }
    }
    val doc = PdfDocument()
    var pageNo = 1
    var page = doc.startPage(PdfDocument.PageInfo.Builder(pw, ph, pageNo).create())
    var y = margin.toFloat()
    for ((text, p) in blocks) {
        val layout = StaticLayout.Builder.obtain(text, 0, text.length, p, width).setAlignment(Layout.Alignment.ALIGN_NORMAL)
            .setIncludePad(false).build()
        if (y + layout.height > ph - margin) {
            doc.finishPage(page)
            pageNo++
            page = doc.startPage(PdfDocument.PageInfo.Builder(pw, ph, pageNo).create())
            y = margin.toFloat()
        }
        page.canvas.save()
        page.canvas.translate(margin.toFloat(), y)
        layout.draw(page.canvas)
        page.canvas.restore()
        y += layout.height + 6f
    }
    doc.finishPage(page)
    file.outputStream().use { doc.writeTo(it) }
    doc.close()
}
