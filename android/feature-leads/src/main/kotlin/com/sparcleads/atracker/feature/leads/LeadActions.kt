package com.sparcleads.atracker.feature.leads

import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.LeadRow
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.Stage
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.Avatar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.Tone
import java.time.ZoneId
import java.time.ZonedDateTime
import kotlinx.coroutines.launch

// The long-press action sheet of a lead card, on the list and on the pipeline board (D279, lead page correction 5).

/** What the action sheet can do; null means "not offered here" (no permission, or not on this screen). */
class LeadActionHandlers(
    val onCall: ((String) -> Unit)? = null,
    val onSms: ((LeadRow) -> Unit)? = null,
    val onGive: ((LeadRow) -> Unit)? = null,
    val onNotNow: ((String) -> Unit)? = null,
    val onOpen: (String) -> Unit = {},
    val onStar: (LeadRow) -> Unit = {},
    /** Starts marking several leads, this one first; only on the list. */
    val onSelectMany: ((String) -> Unit)? = null,
    val schedule: suspend (leadId: String, dueAt: String) -> Result<Any?> = { _, _ -> Result.success(null) },
    val move: suspend (leadId: String, stageId: String) -> Result<Any?> = { _, _ -> Result.success(null) },
    /** After a change: the message to show, and the list or board reloads. */
    val onChanged: (String) -> Unit = {}
) {
    /** The same handlers with "Select several" offered. */
    fun withSelectMany(select: (String) -> Unit) =
        LeadActionHandlers(onCall, onSms, onGive, onNotNow, onOpen, onStar, select, schedule, move, onChanged)
}

/** The quick next-call times of the sheet: this evening (before 5 PM only), tomorrow, in 2 days, in a week. */
internal object QuickNextCall {
    enum class Pick { EVENING, TOMORROW, TWO_DAYS, WEEK }

    fun times(now: ZonedDateTime): List<Pair<Pick, ZonedDateTime>> {
        val day = now.toLocalDate()
        fun at(d: java.time.LocalDate, h: Int) = d.atTime(h, 0).atZone(now.zone)
        return buildList {
            if (now.hour < 17) add(Pick.EVENING to at(day, 18))
            add(Pick.TOMORROW to at(day.plusDays(1), 10))
            add(Pick.TWO_DAYS to at(day.plusDays(2), 10))
            add(Pick.WEEK to at(day.plusDays(7), 10))
        }
    }

    fun label(p: Pick) = when (p) {
        Pick.EVENING -> S.string.la_next_evening
        Pick.TOMORROW -> S.string.la_next_tomorrow
        Pick.TWO_DAYS -> S.string.la_next_2d
        Pick.WEEK -> S.string.la_next_week
    }
}

/** One icon tile: a round icon with its label under it. */
@Composable
internal fun ActionTile(
    icon: ImageVector,
    label: String,
    tone: Tone,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    width: Dp? = null
) {
    val c = At.colors
    Column(
        modifier
            .then(if (width != null) Modifier.width(width) else Modifier)
            .clip(AtShape.tile)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(vertical = 8.dp, horizontal = 4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Box(Modifier.size(48.dp).clip(CircleShape).background(tone.bg), contentAlignment = Alignment.Center) {
            Icon(icon, null, Modifier.size(22.dp), tint = tone.fg)
        }
        Text(label, style = At.type.bodySmall, color = c.text, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

/** The long-press sheet: who the lead is, then Call, WhatsApp, SMS, Next call, Move stage, Star, Give to, Not Now; "Select several" under it. */
@Composable
internal fun LeadActionSheet(
    row: LeadRow,
    lookups: Lookups,
    zone: ZoneId,
    h: LeadActionHandlers,
    /** "next" opens it at the next-call times (the card's own button, D307). */
    startMode: String = "main",
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var mode by remember { mutableStateOf(startMode) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    fun run(done: String, call: suspend () -> Result<Any?>) {
        busy = true
        error = null
        scope.launch {
            call().onSuccess {
                onDismiss()
                h.onChanged(done)
            }.onFailure { error = it.message }
            busy = false
        }
    }
    val wa = row.whatsappNumber ?: row.phone
    val doneNext = stringResource(S.string.la_next_done)
    val doneStage = stringResource(S.string.la_stage_done)
    val many = h.onSelectMany
    val buttons: (@Composable () -> Unit)? = when {
        mode != "main" -> {
            { OutlinedButton(onClick = { mode = "main" }) { Text(stringResource(S.string.la_back)) } }
        }
        many != null -> {
            {
                OutlinedButton(onClick = {
                    onDismiss()
                    many(row.id)
                }) {
                    Icon(AtIcons.ListChecks, null, Modifier.size(18.dp))
                    Spacer(Modifier.width(8.dp))
                    Text(stringResource(S.string.la_select_many))
                }
            }
        }
        else -> null
    }
    AtSheet(
        title = row.name,
        subtitle = row.contact,
        onDismiss = onDismiss,
        buttons = buttons
    ) {
        LeadActionBody(
            row = row,
            lookups = lookups,
            zone = zone,
            mode = mode,
            busy = busy,
            error = error,
            h = h,
            onMode = { mode = it },
            onWhatsApp = if (wa != null || row.whatsappUsername != null) {
                {
                    onDismiss()
                    openLeadWhatsApp(context, wa, row.whatsappUsername, null, WaTrack(row.id, row.name, "lead_list")).message?.let {
                        Toast.makeText(context, it, Toast.LENGTH_SHORT).show()
                    }
                }
            } else {
                null
            },
            onSchedule = { at -> run(doneNext) { h.schedule(row.id, at.toInstant().toString()) } },
            onMove = { s ->
                if (s.askDate || s.noteRequired) {
                    // this stage asks for a date or a note: the lead page has the full form
                    onDismiss()
                    h.onOpen(row.id)
                } else {
                    run(doneStage) { h.move(row.id, s.id) }
                }
            },
            onDismiss = onDismiss
        )
    }
}

/** The inside of the action sheet, without the sheet, for screenshots. */
@Composable
internal fun ColumnScope.LeadActionBody(
    row: LeadRow,
    lookups: Lookups,
    zone: ZoneId,
    mode: String,
    busy: Boolean,
    error: String?,
    h: LeadActionHandlers,
    onMode: (String) -> Unit,
    onWhatsApp: (() -> Unit)?,
    onSchedule: (ZonedDateTime) -> Unit,
    onMove: (Stage) -> Unit,
    onDismiss: () -> Unit,
    now: ZonedDateTime = ZonedDateTime.now(zone)
) {
    val c = At.colors
    val closed = row.closedAt != null
    val stage = lookups.stage(row.stageId)
    // who: avatar, stage, last contact
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Avatar(row.name)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            stage?.let { st ->
                val col = stageColor(st.color)
                Pill(st.displayName(), if (col != null) stageTone(col, c.isDark) else c.sky)
            }
            val lastAt = row.lastTouch?.at ?: row.lastContactedAt
            Text(
                if (lastAt != null) {
                    stringResource(S.string.la_last_contact, LeadTime.dayTime(lastAt, zone).orEmpty())
                } else {
                    stringResource(S.string.lcard_not_called)
                },
                style = At.type.bodySmall,
                color = c.textMuted
            )
        }
    }
    if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
    Box(Modifier.alpha(if (busy) 0.5f else 1f)) {
        when (mode) {
            "next" -> Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                CapText(stringResource(S.string.la_next_title))
                QuickNextCall.times(now).forEach { (p, at) ->
                    ChoiceRow(AtIcons.Clock, stringResource(QuickNextCall.label(p)), LeadTime.dayTime(at.toInstant().toString(), zone)) {
                        if (!busy) onSchedule(at)
                    }
                }
                ChoiceRow(AtIcons.CalendarDays, stringResource(S.string.la_next_other), null) {
                    onDismiss()
                    h.onOpen(row.id)
                }
            }
            "stage" -> Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                CapText(stringResource(S.string.la_stage_title))
                lookups.stages.filter { it.isOpen && it.isActive && it.id != row.stageId }.sortedBy { it.sortOrder }.forEach { s ->
                    ChoiceRow(
                        AtIcons.Layers,
                        s.displayName(),
                        if (s.askDate || s.noteRequired) stringResource(S.string.la_stage_more) else null,
                        tint = stageColor(s.color)?.darken()
                    ) { if (!busy) onMove(s) }
                }
            }
            else -> {
                val tiles = buildList<Triple<ImageVector, String, Pair<Tone, () -> Unit>>> {
                    if (!closed && row.phone != null && h.onCall != null) {
                        add(
                            Triple(
                                AtIcons.Phone,
                                stringResource(S.string.la_call),
                                c.ok to {
                                    onDismiss()
                                    h.onCall.invoke(row.id)
                                }
                            )
                        )
                    }
                    if (!closed &&
                        onWhatsApp != null
                    ) {
                        add(Triple(AtIcons.MessageCircle, stringResource(S.string.la_whatsapp), c.whatsapp to onWhatsApp))
                    }
                    if (!closed && row.phone != null && h.onSms != null) {
                        add(
                            Triple(
                                AtIcons.MessageSquare,
                                stringResource(S.string.la_sms),
                                c.sky to {
                                    onDismiss()
                                    h.onSms.invoke(row)
                                }
                            )
                        )
                    }
                    if (!closed) add(Triple(AtIcons.Clock, stringResource(S.string.la_next), c.warn to { onMode("next") }))
                    if (!closed) add(Triple(AtIcons.Layers, stringResource(S.string.la_stage), c.info to { onMode("stage") }))
                    add(
                        Triple(
                            AtIcons.Star,
                            stringResource(if (row.starred) S.string.la_unstar else S.string.la_star),
                            c.warn to {
                                onDismiss()
                                h.onStar(row)
                            }
                        )
                    )
                    if (h.onGive !=
                        null
                    ) {
                        add(
                            Triple(
                                AtIcons.Handshake,
                                stringResource(S.string.la_give),
                                c.ai to {
                                    onDismiss()
                                    h.onGive.invoke(row)
                                }
                            )
                        )
                    }
                    if (!closed && h.onNotNow != null) {
                        add(
                            Triple(
                                AtIcons.Ban,
                                stringResource(S.string.la_not_now),
                                c.danger to {
                                    onDismiss()
                                    h.onNotNow.invoke(row.id)
                                }
                            )
                        )
                    }
                    if (closed) {
                        add(
                            Triple(
                                AtIcons.ExternalLink,
                                stringResource(S.string.peek_open),
                                c.neutral to {
                                    onDismiss()
                                    h.onOpen(row.id)
                                }
                            )
                        )
                    }
                }
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    tiles.chunked(4).forEach { line ->
                        Row(Modifier.fillMaxWidth()) {
                            line.forEach { (icon, label, act) -> ActionTile(icon, label, act.first, act.second, Modifier.weight(1f)) }
                            repeat(4 - line.size) { Spacer(Modifier.weight(1f)) }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ChoiceRow(
    icon: ImageVector,
    title: String,
    sub: String?,
    tint: androidx.compose.ui.graphics.Color? = null,
    onClick: () -> Unit
) {
    val c = At.colors
    Row(
        Modifier
            .fillMaxWidth()
            .clip(AtShape.tile)
            .background(c.surfaceMuted)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Icon(icon, null, Modifier.size(20.dp), tint = tint ?: c.primary)
        Text(title, style = At.type.body, color = c.text, modifier = Modifier.weight(1f))
        if (sub != null) Text(sub, style = At.type.bodySmall, color = c.textMuted)
    }
}
