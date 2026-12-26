package com.sparcleads.atracker.feature.leads

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.sparcleads.atracker.core.data.PendingCallStore
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.CallEntry
import com.sparcleads.atracker.core.model.CallFormat
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.VoiceNotes
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.Card
import com.sparcleads.atracker.core.ui.ExpandHeader
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.LinkText
import com.sparcleads.atracker.core.ui.OptionTile
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.core.ui.TextButton
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.launch

/** What the Call result sheet saves (§2.38.3). */
data class CallDraft(
    val outcome: String,
    val note: String,
    val durationSec: Int?,
    val direction: String,
    val channel: String,
    val media: String?,
    /** An instant as text, or null for "unchanged". */
    val nextAt: String?,
    val noMoreCalls: Boolean,
    val rating: String?,
    val wasLost: Boolean
) {
    /** What makes it the same call when it is saved again; the next call and the rating may change in between. */
    fun sameCall(leadId: String): List<Any?> = listOf(leadId, outcome, note, durationSec, direction, channel, media)
}

/**
 * The lead page's call area: 📞 Call (dial pad, then the result sheet when the person comes back,
 * §2.38.2), "+ Log a call made from another phone", "+ WhatsApp log", and "Calls & notes" (§2.38.5).
 * Placing calls straight from the app and reading the phone's call log come with step 2-D2.
 */
@Composable
internal fun CallsCard(
    vm: LeadPageViewModel,
    state: LeadPageState,
    lookups: Lookups,
    zone: ZoneId,
    sheetRequest: String? = null,
    onRequestHandled: () -> Unit = {},
    /** False on the lead page's other tabs (D283): the card hides, but the call flow keeps working. */
    visible: Boolean = true
) {
    val d = state.detail ?: return
    val lead = d.lead ?: return
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val stageKind = lookups.stage(lead.stageId)?.kind ?: "open"
    // the sheet: null closed; "phone" after a call or by hand; "whatsapp" for the WhatsApp log
    var sheet by rememberSaveable { mutableStateOf<String?>(null) }
    var estimated by rememberSaveable { mutableStateOf<Int?>(null) }
    var deleting by remember { mutableStateOf<Pair<CallEntry, Boolean>?>(null) }
    val couldNotOpen = stringResource(S.string.call_could_not_open)
    var openError by remember { mutableStateOf<String?>(null) }

    val scope = rememberCoroutineScope()

    // back from the call: open the result sheet. The pending call is kept on the phone (D276), so this
    // also works when the page was rebuilt (app lock, a fresh sign-in, the phone closing the app).
    DisposableEffect(lifecycle, lead.id) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_STOP) PendingCallStore.markLeft(context)
            if (event == Lifecycle.Event.ON_START) {
                val now = System.currentTimeMillis()
                val p = PendingCallStore.get(context)
                if (p != null && p.leadId == lead.id && p.ready(now)) {
                    PendingCallStore.clear(context)
                    estimated = p.secondsAway(now)
                    sheet = "phone"
                    vm.releaseLock()
                    // the phone's call log knows the real length when the app may read it
                    scope.launch { PendingCallStore.loggedSeconds(context, p)?.let { estimated = it } }
                }
            }
        }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }

    // "Log call" and "WhatsApp log" at the bottom of the lead page
    LaunchedEffect(sheetRequest) {
        if (sheetRequest != null) {
            estimated = null
            sheet = sheetRequest
            onRequestHandled()
        }
    }
    var expanded by rememberSaveable { mutableStateOf(false) }
    val col = At.colors
    if (visible) {
        Card(Modifier.fillMaxWidth()) {
            Column(Modifier.padding(AtSpace.inCard), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                val c = state.calls
                val desk = LocalVoice.current
                val voice = if (desk != null) rememberVoiceRows(desk, lead.id, c) else emptyList()
                val entries = VoiceNotes.timeline(c.calls, voice)
                ExpandHeader(
                    stringResource(S.string.lead_timeline),
                    stringResource(S.string.lp_calls_sub, c.calls.size) +
                        if (c.stats.talkSec >
                            0
                        ) {
                            " · " + stringResource(S.string.calls_talk_time, CallFormat.duration(c.stats.talkSec).orEmpty())
                        } else {
                            ""
                        },
                    expanded || entries.size <= 3,
                    { expanded = !expanded }
                )
                openError?.let { Banner(it, col.danger, icon = AtIcons.TriangleAlert) }
                state.undoId?.let {
                    Banner(
                        stringResource(S.string.calls_deleted),
                        col.neutral,
                        icon = AtIcons.Trash2,
                        action = stringResource(S.string.calls_undo),
                        onAction = vm::undo
                    )
                }
                if (desk != null) {
                    VoiceNotices(desk, lead.id)
                    if (lead.deletedAt == null) VoiceNoteButton(lead.id, "note", inSheet = false)
                }
                if (c.stats.calls > 0) {
                    Text(
                        stringResource(S.string.calls_stats, c.stats.calls, c.stats.answered) +
                            (c.stats.avgSec?.let { stringResource(S.string.calls_stats_avg, CallFormat.duration(it).orEmpty()) } ?: "") +
                            (c.stats.everyDays?.let { stringResource(S.string.calls_stats_every, it.toString()) } ?: ""),
                        style = At.type.bodySmall,
                        color = col.textBody,
                        modifier = Modifier.fillMaxWidth().clip(
                            AtShape.control
                        ).background(col.surfaceMuted).padding(horizontal = 12.dp, vertical = 8.dp)
                    )
                }
                val shown = if (expanded) entries else entries.take(3)
                shown.forEachIndexed { i, (call, own) ->
                    if (i > 0) HorizontalDivider(color = col.divider)
                    if (own != null && desk != null) VoiceEntry(desk, lead.id, own, zone, title = true)
                    if (call == null) return@forEachIndexed
                    TimelineRow(
                        call,
                        zone,
                        onMore = if (call.canDelete ||
                            call.canDeleteNote
                        ) {
                            ({ deleting = call to !call.canDelete })
                        } else {
                            null
                        }
                    )
                    if (desk != null) {
                        voice.filter { it.callId == call.id }.forEach { v ->
                            Box(Modifier.padding(start = 46.dp)) { VoiceEntry(desk, lead.id, v, zone, title = false) }
                        }
                    }
                }
                if (entries.size > 3) {
                    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                        LinkText(stringResource(if (expanded) S.string.lp_view_less else S.string.lp_view_more), { expanded = !expanded })
                    }
                }
            }
        }
    }

    // the checks passed: call straight away when the app may place calls, else open the dial pad (D276)
    val place: (Boolean) -> Unit = { direct ->
        val uri = Uri.parse("tel:" + lead.phone)
        PendingCallStore.start(context, lead.id, lead.phone)
        try {
            try {
                context.startActivity(Intent(if (direct) Intent.ACTION_CALL else Intent.ACTION_DIAL, uri))
            } catch (e: SecurityException) {
                context.startActivity(Intent(Intent.ACTION_DIAL, uri))
            }
        } catch (e: ActivityNotFoundException) {
            PendingCallStore.clear(context)
            openError = couldNotOpen
            vm.releaseLock()
        }
    }
    val askCall = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted -> place(granted) }
    LaunchedEffect(state.dialNow) {
        if (!state.dialNow) return@LaunchedEffect
        vm.dialed()
        if (context.checkSelfPermission(Manifest.permission.CALL_PHONE) == PackageManager.PERMISSION_GRANTED) {
            place(true)
        } else {
            askCall.launch(Manifest.permission.CALL_PHONE)
        }
    }

    state.lockedBy?.let { lock ->
        val warn = lock.mode == "warn"
        val who = lock.byName?.trim()?.split(Regex("\\s+"))?.firstOrNull().orEmpty()
        AlertDialog(
            onDismissRequest = vm::cancelCall,
            title = { Text(stringResource(if (warn) S.string.lock_title_warn else S.string.lock_title, who)) },
            text = { Text(stringResource(if (warn) S.string.lock_body_warn else S.string.lock_body, lock.minutes ?: 0)) },
            confirmButton = {
                if (lock.canOverride) {
                    TextButton(onClick = { vm.startCall(force = true) }) { Text(stringResource(S.string.call_anyway)) }
                } else {
                    TextButton(onClick = vm::cancelCall) { Text(stringResource(S.string.common_ok)) }
                }
            },
            dismissButton = if (lock.canOverride) {
                { TextButton(onClick = vm::cancelCall) { Text(stringResource(S.string.common_cancel)) } }
            } else {
                null
            }
        )
    }

    state.recent?.let { r ->
        val ago = if (r.minutesAgo < 1) stringResource(S.string.ago_just_now) else stringResource(S.string.ago_minutes, r.minutesAgo)
        AlertDialog(
            onDismissRequest = vm::cancelCall,
            title = { Text(stringResource(if (r.kind == "call") S.string.double_called else S.string.double_note, r.firstName, ago)) },
            text = {
                Column {
                    r.lastNote?.let { Text("\u201c" + it + "\u201d", style = At.type.bodySmall) }
                    Text(stringResource(S.string.double_body))
                }
            },
            confirmButton = { TextButton(onClick = vm::callAnyway) { Text(stringResource(S.string.call_anyway)) } },
            dismissButton = { TextButton(onClick = vm::cancelCall) { Text(stringResource(S.string.common_cancel)) } }
        )
    }

    deleting?.let { (call, noteOnly) ->
        AlertDialog(
            onDismissRequest = { deleting = null },
            text = { Text(stringResource(S.string.calls_delete_confirm)) },
            confirmButton = {
                Column {
                    if (call.canDelete) {
                        TextButton(onClick = {
                            deleting = null
                            vm.deleteCall(call.id, noteOnly = false)
                        }) { Text(stringResource(S.string.calls_delete)) }
                    }
                    if (call.canDeleteNote) {
                        TextButton(onClick = {
                            deleting = null
                            vm.deleteCall(call.id, noteOnly = true)
                        }) { Text(stringResource(S.string.calls_delete_note)) }
                    }
                }
            },
            dismissButton = { TextButton(onClick = { deleting = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }

    sheet?.let { channel ->
        CallResultSheet(
            name = lead.name,
            phone = lead.phone,
            channel = channel,
            estimatedSec = estimated,
            stageKind = stageKind,
            rating = lead.rating,
            zone = zone,
            busy = state.busy,
            onSave = { draft -> vm.saveCall(draft) { sheet = null } },
            onSkip = { sheet = null },
            leadId = lead.id
        )
    }

    if (state.reopenOffer) {
        AlertDialog(
            onDismissRequest = vm::dismissReopenOffer,
            title = { Text(stringResource(S.string.call_reopen_title)) },
            text = { Text(stringResource(S.string.call_reopen_body, lead.name)) },
            confirmButton = {
                TextButton(onClick = {
                    vm.dismissReopenOffer()
                    vm.reopen(null, "Talked on a call") {}
                }) { Text(stringResource(S.string.pipe_reopen)) }
            },
            dismissButton = { TextButton(onClick = vm::dismissReopenOffer) { Text(stringResource(S.string.lost_no)) } }
        )
    }
}

/** One call or note in the timeline: a tinted icon by direction and result, the note, then when and who. */
@Composable
private fun TimelineRow(call: CallEntry, zone: ZoneId, onMore: (() -> Unit)?) {
    val c = At.colors
    val (icon, tone) = when {
        call.channel == "whatsapp" -> AtIcons.MessageCircle to c.whatsapp
        call.direction == "missed" -> AtIcons.PhoneMissed to c.danger
        call.outcome == "connected" && call.direction == "incoming" -> AtIcons.ArrowDownLeft to c.ok
        call.outcome == "connected" -> AtIcons.ArrowUpRight to c.ok
        call.outcome == "wrong_number" -> AtIcons.PhoneOff to c.danger
        else -> AtIcons.ArrowUpRight to c.warn
    }
    Row(Modifier.fillMaxWidth().padding(vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Box(Modifier.size(34.dp).clip(CircleShape).background(tone.bg), contentAlignment = Alignment.Center) {
            Icon(icon, null, Modifier.size(18.dp), tint = tone.fg)
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(
                    callTitle(call) + (CallFormat.duration(call.durationSec)?.let { " · $it" } ?: ""),
                    style = At.type.name,
                    color = c.text,
                    modifier = Modifier.weight(1f, false)
                )
                if (call.source == "phone" || call.phoneVerified) Icon(AtIcons.Smartphone, null, Modifier.size(14.dp), tint = c.textMuted)
            }
            call.notes?.let { Text(it, style = At.type.bodySmall.copy(fontSize = 14.sp), color = c.textBody) }
            Text(
                listOfNotNull(
                    stringResource(directionLabel(call.direction)),
                    LeadTime.dayTime(call.calledAt, zone),
                    call.by,
                    call.simLabel
                ).joinToString(" · "),
                style = At.type.caption,
                color = c.textMuted
            )
        }
        if (onMore != null) IconAction(AtIcons.EllipsisVertical, stringResource(S.string.lp_more_a11y), onMore, tint = c.textMuted)
    }
}

/** The Call result sheet (§2.38.3, mockup #5): outcome tiles, next call, rating and a note. */
@OptIn(ExperimentalLayoutApi::class, ExperimentalMaterial3Api::class)
@Composable
internal fun CallResultSheet(
    name: String,
    phone: String?,
    channel: String,
    estimatedSec: Int?,
    stageKind: String,
    rating: String?,
    zone: ZoneId,
    busy: Boolean,
    onSave: (CallDraft) -> Unit,
    onSkip: () -> Unit,
    /** From the Leads list (D281): a way to the lead page instead of writing the result here. */
    onOpenLead: (() -> Unit)? = null,
    error: String? = null,
    /** For voice notes about this call (D369). */
    leadId: String? = null
) {
    val col = At.colors
    val desk = LocalVoice.current
    LaunchedEffect(leadId) { if (leadId != null) desk?.store?.newCall(leadId) }
    val whatsapp = channel == "whatsapp"
    var outcome by remember { mutableStateOf<String?>(null) }
    var media by remember { mutableStateOf<String?>(null) }
    var incoming by remember { mutableStateOf(false) }
    var next by remember { mutableStateOf<Instant?>(null) }
    var noMore by remember { mutableStateOf(false) }
    var newRating by remember { mutableStateOf(rating) }
    var note by remember { mutableStateOf("") }
    var problem by remember { mutableStateOf<String?>(null) }
    val now = remember { Instant.now() }
    val errOutcome = stringResource(S.string.call_err_outcome)
    val errMedia = stringResource(S.string.call_err_media)
    val outcomes = if (whatsapp) {
        listOf("connected", "no_answer", "busy", "call_back")
    } else {
        listOf("connected", "no_answer", "busy", "switched_off", "wrong_number", "call_back")
    }
    val chosen = if (whatsapp && media == "message") "message" else outcome

    fun pick(o: String) {
        outcome = o
        noMore = false
        next = LeadTime.defaultAfterCall(o, now, zone)
        if (next == null) noMore = true
    }

    fun save() {
        problem = when {
            whatsapp && media == null -> errMedia
            chosen == null -> errOutcome
            else -> null
        }
        val o = chosen ?: return
        if (problem != null) return
        // still recording: it is saved with the call
        desk?.keep()
        val direction = if (incoming) {
            if (o == "connected" || o == "message") "incoming" else "missed"
        } else {
            "outgoing"
        }
        onSave(
            CallDraft(
                outcome = o,
                note = note,
                durationSec = if (o == "connected" && !whatsapp) estimatedSec else null,
                direction = direction,
                channel = channel,
                media = if (whatsapp) media else null,
                nextAt = if (noMore) null else next?.toString(),
                noMoreCalls = noMore,
                rating = newRating,
                wasLost = stageKind == "lost"
            )
        )
    }

    ModalBottomSheet(
        onDismissRequest = onSkip,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        shape = AtShape.sheet,
        containerColor = col.surface
    ) {
        Column(
            Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp)
                .padding(bottom = 16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Column {
                Text(
                    stringResource(if (whatsapp) S.string.call_sheet_wa_title else S.string.call_sheet_title),
                    style = At.type.title,
                    color = col.text
                )
                Text(
                    listOfNotNull(name, phone).joinToString(" · "),
                    style = At.type.bodySmall.copy(fontSize = 14.sp),
                    color = col.textMuted
                )
            }
            when (stageKind) {
                "won" -> Banner(stringResource(S.string.call_badge_won), col.ok, icon = AtIcons.GraduationCap)
                "lost" -> Banner(stringResource(S.string.call_badge_lost), col.warn, icon = AtIcons.Ban)
                "cancelled" -> Banner(stringResource(S.string.call_badge_cancelled), col.neutral, icon = AtIcons.Undo2)
            }
            if (whatsapp) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    listOf(
                        "message" to S.string.wa_media_message,
                        "voice" to S.string.wa_media_voice,
                        "video" to S.string.wa_media_video
                    ).forEach { (m, label) ->
                        FilterPill(stringResource(label), media == m, {
                            media = m
                            if (m == "message") pick("connected")
                        })
                    }
                }
                if (media != null) {
                    val msg = media == "message"
                    Segmented(
                        listOf(
                            "out" to stringResource(if (msg) S.string.wa_i_sent else S.string.wa_i_called),
                            "in" to stringResource(if (msg) S.string.wa_they_sent else S.string.wa_they_called)
                        ),
                        if (incoming) "in" else "out",
                        { incoming = it == "in" }
                    )
                }
            }
            if (!whatsapp || (media != null && media != "message")) {
                outcomes.chunked(2).forEach { pair ->
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        pair.forEach { o ->
                            OptionTile(stringResource(outcomeLabel(o)), outcomeDot(o), outcome == o, { pick(o) }, Modifier.weight(1f))
                        }
                        if (pair.size == 1) Spacer(Modifier.weight(1f))
                    }
                }
                if (estimatedSec != null && estimatedSec > 0 && outcome == "connected") {
                    Text(
                        stringResource(S.string.call_about, CallFormat.duration(estimatedSec).orEmpty()),
                        style = At.type.bodySmall,
                        color = col.textBody,
                        modifier = Modifier.fillMaxWidth().clip(
                            AtShape.control
                        ).background(col.surfaceMuted).padding(horizontal = 12.dp, vertical = 10.dp)
                    )
                }
            }
            if (chosen != null) {
                CapText(stringResource(S.string.call_next))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    LeadTime.afterCallChips(now, zone).forEach { (p, at) ->
                        FilterPill(stringResource(presetLabel(p)), next == at && !noMore, {
                            next = at
                            noMore = false
                        })
                    }
                    FilterPill(stringResource(S.string.call_no_more), noMore, {
                        noMore = true
                        next = null
                    })
                }
                Text(
                    when {
                        noMore -> stringResource(S.string.call_no_follow_up)
                        next != null -> stringResource(S.string.call_reminder, LeadTime.dayTime(next.toString(), zone).orEmpty())
                        else -> stringResource(S.string.call_choose_when)
                    },
                    style = At.type.bodySmall,
                    color = col.textMuted
                )
                CapText(stringResource(S.string.lead_rating))
                Segmented(
                    listOf(
                        "hot" to stringResource(ratingText("hot")),
                        "warm" to stringResource(ratingText("warm")),
                        "cold" to stringResource(ratingText("cold"))
                    ),
                    newRating,
                    { r -> newRating = if (newRating == r) null else r },
                    selectedColor = { r ->
                        if (r == "hot") {
                            col.danger.fg
                        } else if (r == "warm") {
                            col.warn.fg
                        } else {
                            col.sky.fg
                        }
                    }
                )
                CapText(stringResource(S.string.lead_notes))
                OutlinedTextField(
                    value = note,
                    onValueChange = { note = it.take(5000) },
                    placeholder = { Text(stringResource(S.string.call_note_hint)) },
                    minLines = 3,
                    shape = AtShape.control,
                    modifier = Modifier.fillMaxWidth()
                )
                VoiceNoteButton(leadId, if (whatsapp) "whatsapp" else "call")
            }
            (problem ?: error)?.let { Text(it, color = col.danger.fg, style = At.type.bodySmall) }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.padding(top = 4.dp)) {
                if (onOpenLead != null) {
                    AtButton(stringResource(S.string.qc_open_lead), onOpenLead, kind = ButtonKind.Outline)
                } else {
                    AtButton(stringResource(S.string.call_skip), onSkip, kind = ButtonKind.Outline)
                }
                AtButton(stringResource(S.string.common_save), ::save, Modifier.weight(1f), enabled = !busy)
            }
        }
    }
}

/** The dot colour of each call result (mockup #5). */
@Composable
private fun outcomeDot(outcome: String) = when (outcome) {
    "connected" -> At.colors.ok.fg
    "no_answer", "busy" -> At.colors.warn.strong
    "wrong_number" -> At.colors.danger.strong
    "call_back" -> At.colors.sky.strong
    else -> At.colors.textFaint
}

internal fun outcomeLabel(outcome: String) = when (outcome) {
    "connected" -> S.string.outcome_connected
    "no_answer" -> S.string.outcome_no_answer
    "busy" -> S.string.outcome_busy
    "switched_off" -> S.string.outcome_switched_off
    "wrong_number" -> S.string.outcome_wrong_number
    "call_back" -> S.string.outcome_call_back
    "missed" -> S.string.outcome_missed
    "rejected" -> S.string.outcome_rejected
    else -> S.string.outcome_message
}

internal fun directionLabel(direction: String) = when (direction) {
    "incoming" -> S.string.dir_incoming
    "missed" -> S.string.dir_missed
    "rejected" -> S.string.dir_rejected
    else -> S.string.dir_outgoing
}

@Composable
private fun callTitle(call: CallEntry): String = when {
    call.channel == "whatsapp" && call.media == "message" -> "WhatsApp"
    call.channel == "whatsapp" -> "WhatsApp · " + stringResource(outcomeLabel(call.outcome))
    else -> stringResource(outcomeLabel(call.outcome))
}
