package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.EventStore
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.data.UserFacingException
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.EventDraft
import com.sparcleads.atracker.core.model.EventFollow
import com.sparcleads.atracker.core.model.EventFollowOptions
import com.sparcleads.atracker.core.model.EventOffline
import com.sparcleads.atracker.core.model.EventRow
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.RowGroup
import java.time.Instant
import java.time.ZoneId

// After the event, and the event on Home (§6.5.2, §6.5.5, D334).

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun EventFollowEdit(f: EventFollow, options: EventFollowOptions?, onChange: (EventFollow) -> Unit) {
    val c = At.colors
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        CapText(stringResource(S.string.evf_title))
        RowGroup(
            rows = listOfNotNull<@Composable () -> Unit>(
                {
                    SwitchLine(stringResource(S.string.evf_call), stringResource(S.string.evf_call_d), f.callAt != null) {
                        onChange(f.copy(callAt = if (it) EventDraft.CALL_TIMES[1] else null))
                    }
                },
                if (f.callAt != null) {
                    {
                        SwitchLine(stringResource(S.string.evf_hot), stringResource(S.string.evf_hot_d), f.hotToday) {
                            onChange(f.copy(hotToday = it))
                        }
                    }
                } else {
                    null
                }
            )
        )
        if (f.callAt != null) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                (EventDraft.CALL_TIMES + f.callAt!!).distinct().sorted().forEach { t ->
                    FilterPill(t, selected = f.callAt == t, onClick = { onChange(f.copy(callAt = t)) })
                }
            }
        }
        Text(stringResource(S.string.evf_sms), style = At.type.body, color = c.text)
        if (options != null && !options.sms) {
            Text(stringResource(S.string.evf_sms_off), style = At.type.bodySmall, color = c.textMuted)
        } else if (options != null && options.templates.isEmpty()) {
            Text(stringResource(S.string.evf_no_template), style = At.type.bodySmall, color = c.textMuted)
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            FilterPill(stringResource(S.string.evf_sms_none), selected = f.sms == null, onClick = { onChange(f.copy(sms = null)) })
            options?.templates.orEmpty().forEach { t ->
                FilterPill(t.name, selected = f.sms == t.id, onClick = { onChange(f.copy(sms = t.id, smsName = t.name)) })
            }
        }
        options?.templates?.firstOrNull { it.id == f.sms }?.let {
            Text(it.body, style = At.type.bodySmall, color = c.textMuted, maxLines = 4)
        }
    }
}

/** What was set for after the event and what became of it. */
@Composable
internal fun EventFollowCard(f: EventFollow) {
    val c = At.colors
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            CapText(stringResource(S.string.evf_title))
            f.callAt?.let { t ->
                Text(
                    if (f.calls > 0) stringResource(S.string.evf_calls_done, f.calls) else stringResource(S.string.evf_calls_plan, t),
                    style = At.type.body,
                    color = c.text
                )
            }
            f.sms?.let {
                Text(
                    if (f.sent + f.notSent > 0) {
                        stringResource(S.string.evf_sent, f.sent)
                    } else {
                        stringResource(S.string.evf_sms_plan, f.smsName.orEmpty())
                    },
                    style = At.type.body,
                    color = c.text
                )
                if (f.notSent > 0) {
                    Text(stringResource(S.string.evf_not_sent, f.notSent), style = At.type.bodySmall, color = c.textMuted)
                }
            }
        }
    }
}

/** Home: the events this person works at today. Opening Home also keeps them on the phone for a stall without internet. */
@Composable
fun EventTodayCard(repo: LeadRepository, zone: ZoneId, onOpen: (String) -> Unit) {
    val context = LocalContext.current
    val store = remember { EventStore.get(context) }
    var rows by remember { mutableStateOf<List<EventRow>>(emptyList()) }
    LaunchedEffect(Unit) {
        repo.eventsToday().onSuccess { list ->
            rows = list
            if (list.isNotEmpty()) {
                repo.lookups().onSuccess { l ->
                    list.take(3).forEach { r -> repo.event(r.id).onSuccess { keepEvent(store, it, l.courses) } }
                }
            }
        }.onFailure {
            if (it !is UserFacingException) {
                rows = store.box.value.events.filter { s -> EventOffline.live(s.event, Instant.now()) }.map { s -> savedRow(s.event) }
            }
        }
    }
    rows.forEach { EventTodayLine(it, zone, onOpen) }
}

@Composable
internal fun EventTodayLine(e: EventRow, zone: ZoneId, onOpen: (String) -> Unit) {
    val c = At.colors
    AtCard(Modifier.fillMaxWidth(), onClick = { onOpen("event/${e.id}") }) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            CapText("🎪 " + stringResource(if (e.state == "live") S.string.evf_live else S.string.evf_today))
            Text(e.name, style = At.type.heading, color = c.text)
            Text(
                listOfNotNull(LeadTime.dayTime(e.startAt, zone), e.venue, stringResource(S.string.evf_leads, e.leads)).joinToString(" · "),
                style = At.type.bodySmall,
                color = c.textMuted
            )
            if (e.live) {
                AtButton(stringResource(S.string.ev_start_capture), { onOpen("eventcapture/${e.id}") }, Modifier.fillMaxWidth())
            }
        }
    }
}
