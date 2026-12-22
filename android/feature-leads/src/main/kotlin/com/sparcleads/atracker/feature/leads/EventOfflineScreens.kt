package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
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
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.EventDetail
import com.sparcleads.atracker.core.model.EventOffline
import com.sparcleads.atracker.core.model.EventRow
import com.sparcleads.atracker.core.model.LookupItem
import com.sparcleads.atracker.core.model.WaitingCapture
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.RowGroup
import java.time.Instant
import java.time.ZoneId

// Capturing at an event without internet (§6.5.4, D319).

/** How long a visitor waits for the server before the lead is kept on the phone. */
internal const val SEND_WAIT_MS = 8_000L

internal fun eventCourses(d: EventDetail, all: List<LookupItem>): List<LookupItem> =
    all.filter { it.isActive && (d.courseIds.isEmpty() || it.id in d.courseIds) }

/** Keeps an event this person may capture at; the phone may be full, and that must not stop anything. */
internal fun keepEvent(store: EventStore, d: EventDetail, courses: List<LookupItem>) {
    val staff = d.canCapture || d.canManage || d.staff.any { it.id == store.owner?.userId }
    if (staff && courses.isNotEmpty()) runCatching { store.putEvent(d, eventCourses(d, courses)) }
}

internal fun savedRow(d: EventDetail): EventRow {
    val live = EventOffline.live(d, Instant.now())
    return EventRow(d.id, d.name, d.startAt, d.endAt, d.venue, live, if (live) "live" else "planned", d.captured, mine = true)
}

/** The leads that wait on this phone, and why the server did not take one. */
@Composable
internal fun WaitingCaptures(rows: List<WaitingCapture>, onSend: () -> Unit, onDelete: (String) -> Unit) {
    val c = At.colors
    var asking by remember { mutableStateOf<String?>(null) }
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(AtSpace.gap)) {
        Text(stringResource(S.string.ev_off_hint), style = At.type.bodySmall, color = c.textMuted)
        if (rows.isNotEmpty()) {
            RowGroup(
                rows = rows.map<_, @Composable () -> Unit> { w ->
                    {
                        Column {
                            ListLine(
                                title = w.name.ifBlank { w.phone },
                                sub = listOfNotNull(
                                    w.phone.takeIf { w.name.isNotBlank() },
                                    LeadTime.dayTime(w.at, ZoneId.systemDefault())
                                ).joinToString(" · ")
                            ) {
                                // the second tap deletes: this is the only copy
                                IconAction(AtIcons.Trash2, stringResource(S.string.lead_delete), {
                                    if (asking == w.clientId) onDelete(w.clientId) else asking = w.clientId
                                })
                            }
                            // in full: the reason and the warning must not be cut off
                            listOfNotNull(
                                w.error?.let { e -> stringResource(S.string.ev_off_refused_x, e) },
                                if (asking == w.clientId) stringResource(S.string.ev_off_delete_again) else null
                            ).forEach {
                                Text(
                                    it,
                                    Modifier.padding(start = 14.dp, end = 14.dp, bottom = 10.dp),
                                    style = At.type.bodySmall,
                                    color = At.colors.danger.fg
                                )
                            }
                        }
                    }
                }
            )
        }
        AtButton(stringResource(S.string.ev_off_send), onSend, Modifier.fillMaxWidth(), enabled = rows.isNotEmpty())
    }
}

/** From the "no internet" screen at start-up: pick an event kept on this phone and capture. */
@Composable
fun OfflineCapture(repo: LeadRepository, onClose: () -> Unit) {
    val context = LocalContext.current
    val store = remember { EventStore.get(context) }
    val box by store.box.collectAsState()
    var open by remember { mutableStateOf<String?>(null) }
    open?.let { id ->
        EventCaptureScreen(repo, id, box.events.firstOrNull { it.event.id == id }?.courses.orEmpty(), onOpenLead = {}, onBack = {
            open =
                null
        })
        return
    }
    BackHandler(onBack = onClose)
    val live = box.events.map { it.event }.filter { EventOffline.live(it, Instant.now()) }
    AtScreen(stringResource(S.string.ev_off_open), onBack = onClose, subtitle = stringResource(S.string.ev_off_list)) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (box.waiting.isNotEmpty()) {
                Banner(stringResource(S.string.ev_off_waiting_x, box.waiting.size), At.colors.warn, icon = AtIcons.Info)
            }
            if (live.isEmpty()) EmptyState(stringResource(S.string.ev_off_none), icon = AtIcons.CalendarDays)
            if (live.isNotEmpty()) {
                RowGroup(
                    rows = live.map<_, @Composable () -> Unit> { e ->
                        {
                            ListLine(
                                title = e.name,
                                sub = listOfNotNull(LeadTime.dayTime(e.startAt, ZoneId.systemDefault()), e.venue).joinToString(" · "),
                                onClick = { open = e.id }
                            )
                        }
                    }
                )
            }
        }
    }
}
