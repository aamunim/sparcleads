package com.sparcleads.atracker.feature.leads

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.CallEntry
import com.sparcleads.atracker.core.model.CallFormat
import com.sparcleads.atracker.core.model.Lookups
import java.time.Instant
import java.time.ZoneId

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
)

/**
 * The lead page's call area: 📞 Call (dial pad, then the result sheet when the person comes back,
 * §2.38.2), "+ Log a call made from another phone", "+ WhatsApp log", and "Calls & notes" (§2.38.5).
 * Placing calls straight from the app and reading the phone's call log come with step 2-D2.
 */
@Composable
internal fun CallsCard(vm: LeadPageViewModel, state: LeadPageState, lookups: Lookups, zone: ZoneId) {
    val d = state.detail ?: return
    val lead = d.lead ?: return
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val stageKind = lookups.stage(lead.stageId)?.kind ?: "open"
    var startedAt by rememberSaveable { mutableLongStateOf(0L) }
    var leftApp by rememberSaveable { mutableStateOf(false) }
    // the sheet: null closed; "phone" after a call or by hand; "whatsapp" for the WhatsApp log
    var sheet by rememberSaveable { mutableStateOf<String?>(null) }
    var estimated by rememberSaveable { mutableStateOf<Int?>(null) }
    var deleting by remember { mutableStateOf<Pair<CallEntry, Boolean>?>(null) }
    val couldNotOpen = stringResource(S.string.call_could_not_open)
    var openError by remember { mutableStateOf<String?>(null) }

    // back from the dialler: open the result sheet with the time away as the estimate
    DisposableEffect(lifecycle) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_STOP && startedAt > 0) leftApp = true
            if (event == Lifecycle.Event.ON_START && leftApp && startedAt > 0) {
                estimated = ((System.currentTimeMillis() - startedAt) / 1000).toInt()
                startedAt = 0
                leftApp = false
                sheet = "phone"
                vm.releaseLock()
            }
        }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }

    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            val canCall = lead.deletedAt == null && !state.busy
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                if (lead.phone != null) {
                    Button(enabled = canCall, onClick = {
                        openError = null
                        vm.startCall()
                    }) { Text(stringResource(S.string.call_button)) }
                }
            }
            openError?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            if (lead.phone != null) {
                TextButton(enabled = canCall, onClick = {
                    estimated = null
                    sheet = "phone"
                }) { Text(stringResource(S.string.call_log_other_phone)) }
            }
            TextButton(enabled = canCall, onClick = {
                estimated = null
                sheet = "whatsapp"
            }) { Text(stringResource(S.string.call_whatsapp_log)) }
            state.undoId?.let {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(S.string.calls_deleted), modifier = Modifier.weight(1f))
                    TextButton(onClick = vm::undo) { Text(stringResource(S.string.calls_undo)) }
                }
            }
            HorizontalDivider()
            val c = state.calls
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    stringResource(S.string.calls_section, c.calls.size),
                    style = MaterialTheme.typography.titleSmall,
                    modifier = Modifier.weight(1f)
                )
                if (c.stats.talkSec > 0) {
                    Text(
                        stringResource(S.string.calls_talk_time, CallFormat.duration(c.stats.talkSec).orEmpty()),
                        style = MaterialTheme.typography.bodySmall
                    )
                }
            }
            if (c.stats.calls > 0) {
                Text(
                    stringResource(S.string.calls_stats, c.stats.calls, c.stats.answered) +
                        (c.stats.avgSec?.let { stringResource(S.string.calls_stats_avg, CallFormat.duration(it).orEmpty()) } ?: "") +
                        (c.stats.everyDays?.let { stringResource(S.string.calls_stats_every, it.toString()) } ?: ""),
                    style = MaterialTheme.typography.bodySmall
                )
            }
            c.calls.forEach { call ->
                Column(Modifier.padding(vertical = 4.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            stringResource(directionLabel(call.direction)) + " · " + callTitle(call) +
                                (CallFormat.duration(call.durationSec)?.let { " · $it" } ?: "") +
                                if (call.source == "phone" || call.phoneVerified) " 📱" else "",
                            modifier = Modifier.weight(1f)
                        )
                        if (call.canDelete || call.canDeleteNote) {
                            TextButton(onClick = { deleting = call to !call.canDelete }) { Text("⋯") }
                        }
                    }
                    call.notes?.let { Text(it, style = MaterialTheme.typography.bodySmall) }
                    Text(
                        listOfNotNull(LeadTime.dayTime(call.calledAt, zone), call.by, call.simLabel).joinToString(" · "),
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.outline
                    )
                }
            }
        }
    }

    // the checks passed: open the dial pad
    LaunchedEffect(state.dialNow) {
        if (!state.dialNow) return@LaunchedEffect
        vm.dialed()
        try {
            startedAt = System.currentTimeMillis()
            context.startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:" + lead.phone)))
        } catch (e: ActivityNotFoundException) {
            startedAt = 0
            openError = couldNotOpen
            vm.releaseLock()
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
                    r.lastNote?.let { Text("📝 \u201c" + it + "\u201d", style = MaterialTheme.typography.bodySmall) }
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
            onSkip = { sheet = null }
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

/** The Call result sheet in its manual modes (§2.38.3 A and D). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun CallResultSheet(
    name: String,
    phone: String?,
    channel: String,
    estimatedSec: Int?,
    stageKind: String,
    rating: String?,
    zone: ZoneId,
    busy: Boolean,
    onSave: (CallDraft) -> Unit,
    onSkip: () -> Unit
) {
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

    AlertDialog(
        onDismissRequest = onSkip,
        title = {
            Column {
                Text(stringResource(if (whatsapp) S.string.call_sheet_wa_title else S.string.call_sheet_title))
                Text(listOfNotNull(name, phone).joinToString(" · "), style = MaterialTheme.typography.bodySmall)
            }
        },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                when (stageKind) {
                    "won" -> Text(stringResource(S.string.call_badge_won), style = MaterialTheme.typography.bodySmall)
                    "lost" -> Text(stringResource(S.string.call_badge_lost), style = MaterialTheme.typography.bodySmall)
                    "cancelled" -> Text(stringResource(S.string.call_badge_cancelled), style = MaterialTheme.typography.bodySmall)
                }
                if (whatsapp) {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        listOf(
                            "message" to S.string.wa_media_message,
                            "voice" to S.string.wa_media_voice,
                            "video" to S.string.wa_media_video
                        )
                            .forEach { (m, label) ->
                                FilterChip(selected = media == m, onClick = {
                                    media = m
                                    if (m == "message") pick("connected")
                                }, label = { Text(stringResource(label)) })
                            }
                    }
                    if (media != null) {
                        val msg = media == "message"
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            FilterChip(!incoming, onClick = { incoming = false }, label = {
                                Text(stringResource(if (msg) S.string.wa_i_sent else S.string.wa_i_called))
                            })
                            FilterChip(incoming, onClick = { incoming = true }, label = {
                                Text(stringResource(if (msg) S.string.wa_they_sent else S.string.wa_they_called))
                            })
                        }
                    }
                }
                if (!whatsapp || (media != null && media != "message")) {
                    if (estimatedSec != null && estimatedSec > 0 && outcome == "connected") {
                        Text(
                            stringResource(S.string.call_about, CallFormat.duration(estimatedSec).orEmpty()),
                            style = MaterialTheme.typography.bodySmall
                        )
                    }
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        outcomes.forEach { o ->
                            FilterChip(outcome == o, onClick = { pick(o) }, label = { Text(stringResource(outcomeLabel(o))) })
                        }
                    }
                }
                if (chosen != null) {
                    Text(stringResource(S.string.call_next), style = MaterialTheme.typography.labelMedium)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        LeadTime.afterCallChips(now, zone).forEach { (p, at) ->
                            FilterChip(next == at && !noMore, onClick = {
                                next = at
                                noMore = false
                            }, label = { Text(stringResource(presetLabel(p))) })
                        }
                        FilterChip(noMore, onClick = {
                            noMore = true
                            next = null
                        }, label = { Text(stringResource(S.string.call_no_more)) })
                    }
                    Text(
                        when {
                            noMore -> stringResource(S.string.call_no_follow_up)
                            next != null -> stringResource(S.string.call_reminder, LeadTime.dayTime(next.toString(), zone).orEmpty())
                            else -> stringResource(S.string.call_choose_when)
                        },
                        style = MaterialTheme.typography.bodySmall
                    )
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        listOf("hot", "warm", "cold").forEach { r ->
                            FilterChip(newRating == r, onClick = { newRating = if (newRating == r) null else r }, label = {
                                Text(ratingIcon(r) + " " + stringResource(ratingText(r)))
                            })
                        }
                    }
                    OutlinedTextField(
                        value = note,
                        onValueChange = { note = it.take(5000) },
                        placeholder = { Text(stringResource(S.string.call_note_hint)) },
                        minLines = 2
                    )
                }
                problem?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            }
        },
        confirmButton = {
            Button(enabled = !busy, onClick = {
                problem = when {
                    whatsapp && media == null -> errMedia
                    chosen == null -> errOutcome
                    else -> null
                }
                val o = chosen ?: return@Button
                if (problem != null) return@Button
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
            }) { Text(stringResource(S.string.common_save)) }
        },
        dismissButton = { OutlinedButton(onClick = onSkip) { Text(stringResource(S.string.call_skip)) } }
    )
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
    call.channel == "whatsapp" && call.media == "message" -> "💬 WhatsApp"
    call.channel == "whatsapp" -> "💬 WhatsApp · " + stringResource(outcomeLabel(call.outcome))
    else -> stringResource(outcomeLabel(call.outcome))
}
