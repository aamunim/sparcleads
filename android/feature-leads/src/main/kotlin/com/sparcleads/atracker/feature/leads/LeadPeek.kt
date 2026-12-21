package com.sparcleads.atracker.feature.leads

import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.CallFormat
import com.sparcleads.atracker.core.model.LastTouch
import com.sparcleads.atracker.core.model.LeadRow
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.Tone
import java.time.Instant
import java.time.ZoneId

// The last call or note on a lead card, and the peek sheet behind it (D277, lead page correction 3).

/** The last call or note on a lead card: what happened, when, who, and the note. A tap opens the peek sheet. */
@Composable
internal fun LastTouchStrip(t: LastTouch, name: String, zone: ZoneId, onClick: () -> Unit) {
    val c = At.colors
    val (icon, tone) = touchLook(t)
    Row(
        Modifier
            .fillMaxWidth()
            .clip(AtShape.tile)
            .background(c.surfaceMuted)
            .clickable(onClickLabel = stringResource(S.string.lt_open_a11y, name), onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Icon(icon, null, Modifier.padding(top = 2.dp).size(16.dp), tint = tone.fg)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            // the date always shows; a long title gives way
            Row {
                Text(
                    touchTitle(t, short = true),
                    style = At.type.bodySmall,
                    color = c.textMuted,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, false)
                )
                Text(" · " + shortWhen(t.at, zone), style = At.type.bodySmall, color = c.textMuted, maxLines = 1)
            }
            t.text?.let { Text(it, style = At.type.bodySmall, color = c.textBody, maxLines = 2, overflow = TextOverflow.Ellipsis) }
        }
    }
}

/** Today: the time only; earlier: the day only, so the card line stays short. */
private fun shortWhen(at: String, zone: ZoneId): String {
    val t = LeadTime.parse(at)?.atZone(zone) ?: return ""
    return if (t.toLocalDate() == java.time.LocalDate.now(zone)) {
        t.format(java.time.format.DateTimeFormatter.ofPattern("h:mm a", java.util.Locale.ENGLISH))
    } else {
        LeadTime.day(at, zone).orEmpty()
    }
}

/** "Call · Connected · 1m 35s", "WhatsApp call · No answer", or "Note"; [short] leaves out "Call" (the icon says it) and the length. */
@Composable
internal fun touchTitle(t: LastTouch, short: Boolean = false): String {
    if (t.isNote) return stringResource(S.string.lt_note)
    val kind = if (short && !t.isWhatsApp) null else stringResource(if (t.isWhatsApp) S.string.lt_wa_call else S.string.lt_call)
    val outcome = t.outcome?.let { stringResource(outcomeLabel(it)) }
    val length = if (t.outcome == "connected" && !short) CallFormat.duration(t.durationSec) else null
    return listOfNotNull(kind, outcome, length).joinToString(" · ")
}

@Composable
private fun touchLook(t: LastTouch): Pair<ImageVector, Tone> {
    val c = At.colors
    return when {
        t.isNote -> AtIcons.FileText to c.info
        t.isWhatsApp -> AtIcons.MessageCircle to c.whatsapp
        t.direction == "missed" || t.direction == "rejected" -> AtIcons.PhoneMissed to c.danger
        t.direction == "incoming" -> AtIcons.PhoneIncoming to c.sky
        t.outcome == "connected" -> AtIcons.PhoneOutgoing to c.ok
        else -> AtIcons.PhoneOutgoing to c.warn
    }
}

/** The peek sheet of a lead card: stage, next call, the newest calls and notes, a quick note, and Call / WhatsApp / Open. */
@Composable
internal fun LeadPeekSheet(
    row: LeadRow,
    state: LeadsState,
    peek: LeadPeek,
    zone: ZoneId,
    onDismiss: () -> Unit,
    onNote: (String) -> Unit,
    onCall: ((String) -> Unit)?,
    onOpen: (String) -> Unit
) {
    val context = LocalContext.current
    val closed = row.closedAt != null
    val wa = row.whatsappNumber ?: row.phone
    AtSheet(
        title = row.name,
        subtitle = row.contact,
        onDismiss = onDismiss,
        buttons = {
            if (!closed && row.phone != null && onCall != null) {
                OutlinedButton(onClick = {
                    onDismiss()
                    onCall(row.id)
                }) { Icon(AtIcons.Phone, stringResource(S.string.lcard_call_a11y, row.name), tint = At.colors.ok.fg) }
            }
            if (!closed && (wa != null || row.whatsappUsername != null)) {
                OutlinedButton(onClick = {
                    openLeadWhatsApp(context, wa, row.whatsappUsername, null, WaTrack(row.id, row.name, "lead_list")).message?.let {
                        Toast.makeText(context, it, Toast.LENGTH_SHORT).show()
                    }
                }) { Icon(AtIcons.MessageCircle, stringResource(S.string.lcard_wa_a11y, row.name), tint = At.colors.whatsapp.fg) }
            }
            Button(onClick = {
                onDismiss()
                onOpen(row.id)
            }) { Text(stringResource(S.string.peek_open)) }
        }
    ) {
        LeadPeekBody(row, state, peek, zone, Instant.now(), onNote)
    }
}

/** The inside of the peek sheet, without the sheet itself, for screenshots. */
@Composable
internal fun ColumnScope.LeadPeekBody(
    row: LeadRow,
    state: LeadsState,
    peek: LeadPeek,
    zone: ZoneId,
    now: Instant,
    onNote: (String) -> Unit
) {
    val c = At.colors
    var note by rememberSaveable(row.id) { mutableStateOf("") }
    LaunchedEffect(peek.noteSaved) { if (peek.noteSaved > 0) note = "" }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        state.lookups.stage(row.stageId)?.let { st ->
            val col = stageColor(st.color)
            Pill(st.displayName(), if (col != null) Tone(col.darken(), col.copy(alpha = 0.16f)) else c.sky)
        }
        if (row.closedAt == null) {
            val next = LeadTime.parse(row.nextFollowUpAt)
            if (next != null) {
                Pill(
                    stringResource(S.string.peek_next_call, LeadTime.dayTime(row.nextFollowUpAt, zone).orEmpty()),
                    if (next.isBefore(now)) c.danger else c.warn,
                    icon = AtIcons.Clock
                )
            } else {
                Text(stringResource(S.string.peek_no_next), style = At.type.bodySmall, color = c.textMuted)
            }
        }
    }
    CapText(stringResource(S.string.peek_recent))
    val touches = peek.touches
    when {
        peek.error -> Banner(stringResource(S.string.peek_load_error), At.colors.danger, icon = AtIcons.WifiOff)
        touches == null -> Box(Modifier.fillMaxWidth().padding(8.dp), contentAlignment = Alignment.Center) {
            CircularProgressIndicator(color = c.primary)
        }
        touches.isEmpty() -> Text(stringResource(S.string.peek_none), style = At.type.body, color = c.textMuted)
        else -> touches.forEach { TouchRow(it, zone) }
    }
    OutlinedTextField(
        value = note,
        onValueChange = { note = it.take(2000) },
        modifier = Modifier.fillMaxWidth(),
        placeholder = { Text(stringResource(S.string.peek_note_hint)) },
        minLines = 2
    )
    peek.noteError?.let { e ->
        Banner(e.ifBlank { stringResource(S.string.peek_note_not_allowed) }, At.colors.danger, icon = AtIcons.TriangleAlert)
    }
    Button(
        onClick = { onNote(note) },
        enabled = note.isNotBlank() && !peek.saving,
        modifier = Modifier.fillMaxWidth()
    ) { Text(stringResource(S.string.peek_note_save)) }
}

/** One call or note in the peek sheet. */
@Composable
private fun TouchRow(t: LastTouch, zone: ZoneId) {
    val c = At.colors
    val (icon, tone) = touchLook(t)
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Box(Modifier.size(34.dp).clip(CircleShape).background(tone.bg), contentAlignment = Alignment.Center) {
            Icon(icon, null, Modifier.size(18.dp), tint = tone.fg)
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(touchTitle(t), style = At.type.name, color = c.text)
            t.text?.let { Text(it, style = At.type.body, color = c.textBody) }
            Text(
                listOfNotNull(LeadTime.dayTime(t.at, zone), t.by).joinToString(" · "),
                style = At.type.bodySmall,
                color = c.textMuted
            )
        }
    }
}
