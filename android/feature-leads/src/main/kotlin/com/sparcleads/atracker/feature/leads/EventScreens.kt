package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel
import com.sparcleads.atracker.core.data.EventStore
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.data.UserFacingException
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.CaptureResult
import com.sparcleads.atracker.core.model.ClosePlan
import com.sparcleads.atracker.core.model.EventDetail
import com.sparcleads.atracker.core.model.EventDraft
import com.sparcleads.atracker.core.model.EventFollowOptions
import com.sparcleads.atracker.core.model.EventLeadRow
import com.sparcleads.atracker.core.model.EventLink
import com.sparcleads.atracker.core.model.EventOffline
import com.sparcleads.atracker.core.model.EventReport
import com.sparcleads.atracker.core.model.EventRow
import com.sparcleads.atracker.core.model.EventsAccess
import com.sparcleads.atracker.core.model.HandoverPerson
import com.sparcleads.atracker.core.model.LookupItem
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.PhoneHint
import com.sparcleads.atracker.core.model.RecentCapture
import com.sparcleads.atracker.core.model.WhatsAppLink
import com.sparcleads.atracker.core.model.latinDigits
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtFab
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.core.ui.StatTile
import com.sparcleads.atracker.core.ui.TextButton
import java.time.Instant
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

// Fair / event mode (§6.5): the events list, the editor, the event page with its report, fast
// capture at the stall and the QR for self-registration.

private fun courseLabel(c: LookupItem, bangla: Boolean) = if (bangla && !c.nameBn.isNullOrBlank()) c.nameBn!! else c.name

@Composable
private fun stateLabel(state: String) = stringResource(
    when (state) {
        "live" -> S.string.ev_state_live
        "ended" -> S.string.ev_state_ended
        "closed" -> S.string.ev_state_closed
        else -> S.string.ev_state_planned
    }
)

// ---------------------------------------------------------------------------
// A. Events list
// ---------------------------------------------------------------------------

@Composable
fun EventsScreen(
    repo: LeadRepository,
    zone: ZoneId,
    courses: List<LookupItem>,
    onOpen: (String) -> Unit,
    onNew: () -> Unit,
    onCompare: () -> Unit,
    onBack: () -> Unit
) {
    val context = LocalContext.current
    val store = remember { EventStore.get(context) }
    val box by store.box.collectAsState()
    var access by remember { mutableStateOf<EventsAccess?>(null) }
    var tab by remember { mutableStateOf("all") }
    var rows by remember { mutableStateOf<List<EventRow>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    val c = At.colors
    BackHandler(onBack = onBack)
    LaunchedEffect(Unit) { repo.eventsAccess().onSuccess { access = it } }
    LaunchedEffect(tab) {
        rows = null
        error = null
        repo.events(tab).onSuccess { rows = it }.onFailure {
            if (it is UserFacingException || box.events.isEmpty()) {
                error = it.message
            } else {
                rows = box.events.map { s -> savedRow(s.event) }
                error = context.getString(S.string.ev_off_list)
            }
        }
    }
    // my live and coming events stay on the phone, for a stall without internet (D319)
    LaunchedEffect(rows, courses) {
        val soon = Instant.now().plus(2, ChronoUnit.DAYS)
        rows.orEmpty().filter {
            it.mine &&
                (
                    it.live ||
                        (it.state == "planned" && runCatching { OffsetDateTime.parse(it.startAt).toInstant() < soon }.getOrDefault(false))
                    )
        }.take(5).forEach { r -> repo.event(r.id).onSuccess { keepEvent(store, it, courses) } }
    }
    Box(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        Column(Modifier.fillMaxSize()) {
            AtTopBar(stringResource(S.string.ev_title), onBack = onBack) {
                if (access?.report == true || access?.manage == true) {
                    IconAction(AtIcons.ChartColumn, stringResource(S.string.ev_cmp_title), onClick = onCompare)
                }
            }
            Segmented(
                listOf(
                    "all" to stringResource(S.string.ev_tab_all),
                    "upcoming" to stringResource(S.string.ev_tab_upcoming),
                    "live" to stringResource(S.string.ev_tab_live),
                    "past" to stringResource(S.string.ev_tab_past)
                ),
                tab,
                { tab = it },
                Modifier.padding(horizontal = 16.dp, vertical = 8.dp)
            )
            error?.let { Banner(it, if (rows == null) c.danger else c.warn, Modifier.padding(16.dp), icon = AtIcons.TriangleAlert) }
            if (box.waiting.isNotEmpty()) {
                Banner(
                    stringResource(S.string.ev_off_waiting_x, box.waiting.size),
                    c.warn,
                    Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                    icon = AtIcons.Info
                )
            }
            val r = rows
            when {
                r == null -> Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator()
                }
                r.isEmpty() -> EmptyState(stringResource(S.string.ev_empty), icon = AtIcons.CalendarDays)
                else -> Column(
                    Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 16.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    r.forEach { e ->
                        ListLine(
                            e.name + " · " + stateLabel(e.state),
                            listOfNotNull(
                                LeadTime.dayTime(e.startAt, zone),
                                e.venue,
                                stringResource(S.string.ev_counts_x, e.leads, e.admitted)
                            ).joinToString(" · "),
                            onClick = { onOpen(e.id) }
                        )
                    }
                }
            }
        }
        if (access?.manage == true) {
            AtFab(
                onClick = onNew,
                contentDescription = stringResource(S.string.ev_new),
                text = stringResource(S.string.ev_new),
                modifier = Modifier.align(Alignment.BottomEnd).padding(16.dp)
            )
        }
    }
}

// ---------------------------------------------------------------------------
// B. Event editor
// ---------------------------------------------------------------------------

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun EventEditScreen(repo: LeadRepository, id: String?, lookups: Lookups, zone: ZoneId, onSaved: (String) -> Unit, onBack: () -> Unit) {
    val bangla = LocalConfiguration.current.locales[0].language == "bn"
    var draft by remember { mutableStateOf<EventDraft?>(null) }
    var start by remember { mutableStateOf("") }
    var end by remember { mutableStateOf("") }
    var people by remember { mutableStateOf<List<HandoverPerson>>(emptyList()) }
    var error by remember { mutableStateOf<String?>(null) }
    var options by remember { mutableStateOf<EventFollowOptions?>(null) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val c = At.colors
    BackHandler(onBack = onBack)
    LaunchedEffect(id) {
        repo.handoverPeople().onSuccess { people = it }
        repo.eventFollowOptions().onSuccess { options = it }
        if (id == null) {
            val today = LocalDate.now(zone)
            start = "$today 10:00"
            end = "$today 17:00"
            draft = EventDraft(
                courseIds = lookups.courses.filter { it.isActive }.map { it.id },
                staff = emptyList()
            )
        } else {
            repo.event(id).onSuccess { d ->
                draft = EventDraft.from(d)
                start = EventLink.toLocal(d.startAt, zone)
                end = EventLink.toLocal(d.endAt, zone)
            }.onFailure { error = it.message }
        }
    }
    LaunchedEffect(people, draft == null) {
        val d = draft
        if (id == null && d != null &&
            d.staff.isEmpty()
        ) {
            people.firstOrNull { it.isMe }?.let { me -> draft = d.copy(staff = listOf(me.userId)) }
        }
    }
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(if (id == null) S.string.ev_new else S.string.ev_edit), onBack = onBack)
        val d = draft
        if (d == null) {
            error?.let { Banner(it, c.danger, Modifier.padding(16.dp), icon = AtIcons.TriangleAlert) }
                ?: Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Column
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            OutlinedTextField(d.name, {
                draft = d.copy(name = it.take(80))
            }, Modifier.fillMaxWidth(), label = { Text(stringResource(S.string.ev_f_name) + " *") }, singleLine = true)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(start, {
                    start = it
                }, Modifier.weight(1f), label = { Text(stringResource(S.string.ev_f_start)) }, singleLine = true)
                OutlinedTextField(end, {
                    end = it
                }, Modifier.weight(1f), label = { Text(stringResource(S.string.ev_f_end)) }, singleLine = true)
            }
            Text(stringResource(S.string.ev_time_hint), style = At.type.bodySmall, color = c.textMuted)
            OutlinedTextField(d.venue, {
                draft = d.copy(venue = it.take(120))
            }, Modifier.fillMaxWidth(), label = { Text(stringResource(S.string.ev_f_venue)) }, singleLine = true)
            OutlinedTextField(d.mapLink, {
                draft = d.copy(mapLink = it)
            }, Modifier.fillMaxWidth(), label = { Text(stringResource(S.string.ev_f_map)) }, singleLine = true)
            CapText(stringResource(S.string.ev_f_courses))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                lookups.courses.filter { it.isActive }.forEach { co ->
                    FilterChip(
                        selected = co.id in d.courseIds,
                        onClick = { draft = d.copy(courseIds = if (co.id in d.courseIds) d.courseIds - co.id else d.courseIds + co.id) },
                        label = { Text(courseLabel(co, bangla)) }
                    )
                }
            }
            CapText(stringResource(S.string.ev_f_staff))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                people.forEach { p ->
                    FilterChip(
                        selected = p.userId in d.staff,
                        onClick = { draft = d.copy(staff = if (p.userId in d.staff) d.staff - p.userId else d.staff + p.userId) },
                        label = { Text(p.name) }
                    )
                }
            }
            CapText(stringResource(S.string.ev_f_fields))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                EventDraft.FIELDS.forEach { f ->
                    FilterChip(
                        selected = f in d.captureFields,
                        onClick = {
                            draft = d.copy(
                                captureFields = if (f in
                                    d.captureFields
                                ) {
                                    d.captureFields - f
                                } else {
                                    d.captureFields + f
                                }
                            )
                        },
                        label = { Text(fieldLabel(f)) }
                    )
                }
            }
            CapText(stringResource(S.string.ev_f_assign))
            listOf(
                "capturer" to S.string.ev_assign_capturer,
                "share" to S.string.ev_assign_share,
                "manager" to S.string.ev_assign_manager
            ).forEach { (k, label) ->
                FilterChip(selected = d.assignMode == k, onClick = {
                    draft = d.copy(assignMode = k)
                }, label = { Text(stringResource(label)) })
            }
            EventFollowEdit(d.follow, options) { draft = d.copy(follow = it) }
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(S.string.ev_f_qr), Modifier.weight(1f), style = At.type.body, color = c.text)
                Switch(checked = d.qrEnabled, onCheckedChange = { draft = d.copy(qrEnabled = it) })
            }
            OutlinedTextField(
                d.cost,
                { draft = d.copy(cost = it.latinDigits().filter { ch -> ch.isDigit() || ch == '.' }.take(12)) },
                Modifier.fillMaxWidth(),
                label = { Text(stringResource(S.string.ev_f_cost)) },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal)
            )
            OutlinedTextField(d.notes, {
                draft = d.copy(notes = it.take(1000))
            }, Modifier.fillMaxWidth(), label = { Text(stringResource(S.string.ev_f_notes)) })
        }
        val badTime = stringResource(S.string.ev_bad_time)
        Button(onClick = {
            val s = EventLink.fromLocal(start, zone)
            val e = EventLink.fromLocal(end, zone)
            if (s == null || e == null) {
                error = badTime
            } else {
                busy = true
                error = null
                scope.launch {
                    repo.eventSave(id, d.copy(startAt = s, endAt = e).toJson()).onSuccess(onSaved).onFailure { error = it.message }
                    busy = false
                }
            }
        }, enabled = !busy && d.name.isNotBlank(), modifier = Modifier.fillMaxWidth().padding(16.dp)) {
            Text(stringResource(S.string.common_save))
        }
    }
}

@Composable
private fun fieldLabel(f: String) = stringResource(
    when (f) {
        "course" -> S.string.ev_fl_course
        "area" -> S.string.ev_fl_area
        "education" -> S.string.ev_fl_education
        "guardian_phone" -> S.string.ev_fl_guardian
        "note" -> S.string.ev_fl_note
        else -> S.string.ev_fl_rating
    }
)

// ---------------------------------------------------------------------------
// E. Event page: summary, actions, report, leads
// ---------------------------------------------------------------------------

@Composable
fun EventScreen(
    repo: LeadRepository,
    id: String,
    zone: ZoneId,
    courses: List<LookupItem>,
    resultsBase: String?,
    onEdit: () -> Unit,
    onCapture: () -> Unit,
    onOpenLead: (String) -> Unit,
    onBack: () -> Unit
) {
    val bangla = LocalConfiguration.current.locales[0].language == "bn"
    val context = LocalContext.current
    val store = remember { EventStore.get(context) }
    var d by remember { mutableStateOf<EventDetail?>(null) }
    var report by remember { mutableStateOf<EventReport?>(null) }
    var leads by remember { mutableStateOf<List<EventLeadRow>>(emptyList()) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var showQr by remember { mutableStateOf(false) }
    var closing by remember { mutableStateOf<ClosePlan?>(null) }
    var deleting by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val c = At.colors
    BackHandler(onBack = onBack)
    LaunchedEffect(id, reload) {
        repo.event(id).onSuccess {
            d = it
            keepEvent(store, it, courses)
        }.onFailure {
            error = it.message
            if (it !is UserFacingException) {
                store.event(id)?.event?.let { s ->
                    d = s.copy(canCapture = s.canCapture || EventOffline.live(s, Instant.now()), canManage = false)
                    error = context.getString(S.string.ev_off_list)
                }
            }
        }
        repo.eventReport(id).onSuccess { report = it }
        repo.eventLeads(id, 0).onSuccess { leads = it }
    }
    fun act(block: suspend () -> Result<*>) {
        error = null
        scope.launch { block().onSuccess { reload++ }.onFailure { error = it.message } }
    }
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        val e = d
        AtTopBar(e?.name ?: stringResource(S.string.ev_title), onBack = onBack) {
            if (e?.canManage == true) IconAction(AtIcons.Pencil, stringResource(S.string.ev_edit), onClick = onEdit)
        }
        if (e == null) {
            error?.let { Banner(it, c.danger, Modifier.padding(16.dp), icon = AtIcons.TriangleAlert) }
                ?: Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Column
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            AtCard(Modifier.fillMaxWidth()) {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(
                        listOfNotNull(LeadTime.dayTime(e.startAt, zone), LeadTime.dayTime(e.endAt, zone)).joinToString(" – "),
                        style = At.type.body,
                        color = c.text
                    )
                    e.venue?.let { Text(it, style = At.type.bodySmall, color = c.textMuted) }
                    Text(e.staff.mapNotNull { it.name }.joinToString(", "), style = At.type.bodySmall, color = c.textMuted)
                    if (e.status == "closed") Text(stringResource(S.string.ev_state_closed), style = At.type.bodySmall, color = c.warn.fg)
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                StatTile(e.captured.toString(), stringResource(S.string.ev_captured), Modifier.weight(1f))
                StatTile(e.mine.toString(), stringResource(S.string.ev_mine), Modifier.weight(1f))
                StatTile(e.pool.toString(), stringResource(S.string.ev_pool), Modifier.weight(1f))
            }
            if (e.canCapture) {
                Button(onClick = onCapture, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.ev_start_capture)) }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (e.qrEnabled && e.status == "open") {
                    OutlinedButton(onClick = {
                        showQr = true
                    }, modifier = Modifier.weight(1f)) { Text(stringResource(S.string.ev_show_qr)) }
                }
                if (e.canManage && e.status == "open") {
                    OutlinedButton(onClick = {
                        scope.launch { repo.eventClose(id, true).onSuccess { closing = it }.onFailure { error = it.message } }
                    }, modifier = Modifier.weight(1f)) { Text(stringResource(S.string.ev_close)) }
                }
            }
            e.follow?.takeIf { it.on }?.let { EventFollowCard(it) }
            report?.let { r -> EventReportCard(r, bangla) }
            if (leads.isNotEmpty()) {
                CapText(stringResource(S.string.ev_leads))
                leads.forEach { l ->
                    ListLine(
                        l.name + if (l.channel == "qr") " · QR" else "",
                        listOfNotNull(
                            LeadTime.dayTime(l.at, zone),
                            l.by,
                            if (!l.isNew) stringResource(S.string.ev_met_again) else null,
                            l.assigned?.let { stringResource(S.string.ev_with_x, it) },
                            if (l.admitted) stringResource(S.string.ev_admitted) else null
                        ).joinToString(" · "),
                        onClick = { onOpenLead(l.leadId) }
                    )
                }
            }
            if (e.canManage && e.captured == 0) {
                TextButton(onClick = { deleting = true }) { Text(stringResource(S.string.ev_delete), color = c.danger.fg) }
            }
        }
        if (showQr) {
            EventLink.url(resultsBase, e.code)?.let { url ->
                QrDialog(
                    url,
                    e.name,
                    onPoster = { a5 ->
                        showQr = false
                        scope.launch {
                            val i = e.institution
                            val logo = i?.logoPath?.let { p -> repo.brandingLogo(i.id, p).getOrNull() }?.let(EventPoster::logo)
                            val poster = PosterText(
                                institution = i?.nameBn?.takeIf { it.isNotBlank() } ?: i?.name.orEmpty(),
                                event = e.name,
                                whereWhen = listOfNotNull(LeadTime.dayTime(e.startAt, zone), e.venue).joinToString(" · "),
                                url = url,
                                accent = i?.accent?.let { runCatching { android.graphics.Color.parseColor(it) }.getOrNull() },
                                logo = logo
                            )
                            runCatching { DocumentPdf.share(context, EventPoster.write(context, poster, a5), e.name) }
                                .onFailure { error = it.message }
                        }
                    }
                ) { showQr = false }
            }
                ?: run { showQr = false }
        }
        closing?.let { p ->
            AlertDialog(
                onDismissRequest = { closing = null },
                title = { Text(stringResource(S.string.ev_close_q)) },
                text = {
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(stringResource(S.string.ev_close_body))
                        p.plan.forEach { r -> Text(stringResource(S.string.ev_plan_x, r.name ?: "—", r.leads), style = At.type.bodySmall) }
                    }
                },
                confirmButton = {
                    TextButton(onClick = {
                        closing = null
                        act { repo.eventClose(id, false) }
                    }) { Text(stringResource(S.string.ev_close)) }
                },
                dismissButton = { TextButton(onClick = { closing = null }) { Text(stringResource(S.string.common_cancel)) } }
            )
        }
        if (deleting) {
            AlertDialog(
                onDismissRequest = { deleting = false },
                text = { Text(stringResource(S.string.ev_delete_q)) },
                confirmButton = {
                    TextButton(onClick = {
                        deleting = false
                        scope.launch { repo.eventDelete(id).onSuccess { onBack() }.onFailure { error = it.message } }
                    }) { Text(stringResource(S.string.ev_delete), color = c.danger.fg) }
                },
                dismissButton = { TextButton(onClick = { deleting = false }) { Text(stringResource(S.string.common_cancel)) } }
            )
        }
    }
}

@Composable
private fun EventReportCard(r: EventReport, bangla: Boolean) {
    val c = At.colors
    CapText(stringResource(S.string.ev_report))
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(stringResource(S.string.ev_r_leads_x, r.total, r.new, r.metAgain, r.qr), style = At.type.body, color = c.text)
            Text(
                stringResource(S.string.ev_r_funnel_x, r.funnel.contacted, r.funnel.admitted, r.funnel.notNow),
                style = At.type.bodySmall,
                color = c.textMuted
            )
            if (r.metAgainAdmitted >
                0
            ) {
                Text(stringResource(S.string.ev_r_met_admitted_x, r.metAgainAdmitted), style = At.type.bodySmall, color = c.textMuted)
            }
            Text(
                listOfNotNull(
                    stringResource(S.string.ev_r_cost_x, taka(r.cost)),
                    r.costPerLead?.let { stringResource(S.string.ev_r_per_lead_x, taka(it)) },
                    r.costPerAdmission?.let { stringResource(S.string.ev_r_per_admission_x, taka(it)) }
                ).joinToString(" · "),
                style = At.type.bodySmall,
                color = c.textMuted
            )
            if (r.byStaff.isNotEmpty()) {
                Text(
                    stringResource(S.string.ev_r_by_staff) + ": " + r.byStaff.joinToString(", ") {
                        "${it.name ?: "QR"} ${it.n}"
                    },
                    style = At.type.bodySmall,
                    color = c.text
                )
            }
            if (r.byCourse.isNotEmpty()) {
                Text(
                    stringResource(S.string.ev_r_by_course) + ": " +
                        r.byCourse.joinToString(", ") {
                            "${(if (bangla && !it.nameBn.isNullOrBlank()) it.nameBn else it.name) ?: "—"} ${it.n}"
                        },
                    style = At.type.bodySmall,
                    color = c.text
                )
            }
            if (r.byHour.isNotEmpty()) {
                Text(
                    stringResource(S.string.ev_r_by_hour) + ": " + r.byHour.joinToString(", ") {
                        "${it.hour}:00 ${it.n}"
                    },
                    style = At.type.bodySmall,
                    color = c.text
                )
            }
        }
    }
}

@Composable
internal fun QrDialog(url: String, title: String, onPoster: ((a5: Boolean) -> Unit)? = null, onDismiss: () -> Unit) {
    val matrix = remember(url) {
        QRCodeWriter().encode(
            url,
            BarcodeFormat.QR_CODE,
            0,
            0,
            mapOf(
                EncodeHintType.ERROR_CORRECTION to ErrorCorrectionLevel.M,
                EncodeHintType.MARGIN to 2
            )
        )
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = {
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Canvas(Modifier.fillMaxWidth().aspectRatio(1f).background(Color.White)) {
                    val cell = size.width / matrix.width
                    for (x in 0 until matrix.width) {
                        for (y in 0 until matrix.height) {
                            if (matrix[x, y]) drawRect(Color.Black, Offset(x * cell, y * cell), Size(cell + 0.5f, cell + 0.5f))
                        }
                    }
                }
                Text(stringResource(S.string.ev_scan), style = At.type.body)
                Text(url, style = At.type.bodySmall, color = At.colors.textMuted)
                if (onPoster != null) {
                    Text(stringResource(S.string.ev_poster), style = At.type.label)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(onClick = { onPoster(false) }) { Text("A4") }
                        OutlinedButton(onClick = { onPoster(true) }) { Text("A5") }
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_close)) } }
    )
}

// ---------------------------------------------------------------------------
// C. Fast capture
// ---------------------------------------------------------------------------

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun EventCaptureScreen(repo: LeadRepository, id: String, courses: List<LookupItem>, onOpenLead: (String) -> Unit, onBack: () -> Unit) {
    val bangla = LocalConfiguration.current.locales[0].language == "bn"
    val context = LocalContext.current
    val store = remember { EventStore.get(context) }
    val box by store.box.collectAsState()
    val waiting = box.waiting.filter { it.eventId == id }
    var savedHere by remember { mutableStateOf<String?>(null) }
    var showWaiting by remember { mutableStateOf(false) }
    var e by remember { mutableStateOf<EventDetail?>(null) }
    var phone by remember { mutableStateOf("") }
    var name by remember { mutableStateOf("") }
    var course by remember { mutableStateOf<String?>(null) }
    var keepCourse by remember { mutableStateOf(true) }
    var area by remember { mutableStateOf("") }
    var education by remember { mutableStateOf<String?>(null) }
    var guardian by remember { mutableStateOf("") }
    var note by remember { mutableStateOf("") }
    var rating by remember { mutableStateOf<String?>(null) }
    var hint by remember { mutableStateOf<PhoneHint?>(null) }
    var saved by remember { mutableStateOf<CaptureResult?>(null) }
    var recent by remember { mutableStateOf<CaptureResult?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var count by remember { mutableIntStateOf(0) }
    val chosenCourses = remember { mutableStateListOf<LookupItem>() }
    val scope = rememberCoroutineScope()
    val c = At.colors
    BackHandler(onBack = onBack)
    LaunchedEffect(id, count) {
        fun show(d: EventDetail, from: List<LookupItem>) {
            e = d
            if (chosenCourses.isEmpty()) {
                chosenCourses.addAll(eventCourses(d, from))
                if (chosenCourses.size == 1) course = chosenCourses[0].id
            }
        }
        val kept = store.event(id)
        // the phone's copy first, so the form opens at once
        if (e == null) kept?.let { show(it.event, it.courses) }
        repo.event(id).onSuccess { d ->
            show(d, courses)
            keepEvent(store, d, courses)
        }.onFailure { if (it is UserFacingException || kept == null) error = it.message }
    }
    // while leads wait on the phone, try to send them every half minute (a background job does it too)
    LaunchedEffect(waiting.isEmpty()) {
        if (waiting.isEmpty()) return@LaunchedEffect
        while (store.box.value.waiting.any { it.eventId == id }) {
            delay(30_000)
            store.send(repo, store.owner?.userId)
        }
        count++
    }
    val valid = WhatsAppLink.digits(phone)?.let { d -> d.length == 13 && d.startsWith("8801") } == true
    LaunchedEffect(phone, valid) {
        hint = null
        if (valid) {
            delay(300)
            // no internet: the server is asked when the lead is sent
            repo.eventPhoneHint(phone).onSuccess { hint = it }
        }
    }
    LaunchedEffect(saved) {
        if (saved != null) {
            delay(5000)
            saved = null
        }
    }
    LaunchedEffect(savedHere) {
        if (savedHere != null) {
            delay(5000)
            savedHere = null
        }
    }
    fun clear() {
        phone = ""
        name = ""
        if (!keepCourse) course = null
        area = ""
        education = null
        guardian = ""
        note = ""
        rating = null
        hint = null
    }
    fun save(again: Boolean, call: Boolean) {
        busy = true
        error = null
        val body = buildJsonObject {
            put("phone", phone)
            put("name", name)
            course?.let { put("course_id", it) }
            put("area", area)
            education?.let { put("education", it) }
            put("guardian_phone", guardian)
            put("note", note)
            rating?.let { put("rating", it) }
            put("again", again)
        }
        val number = phone
        val clientId = EventStore.newId()
        val event = e
        val before = EventOffline.recent(waiting, id, phone, Instant.now())
        if (before != null && !again) {
            recent = CaptureResult(recent = RecentCapture())
            busy = false
            return
        }
        fun keepHere() {
            runCatching { store.add(checkNotNull(event), body, clientId) }.onSuccess {
                savedHere = name.ifBlank { phone }
                clear()
                if (call) dial(context, number)
            }.onFailure { error = it.message }
        }
        scope.launch {
            // leads are already waiting: there was no internet a moment ago, so do not make the visitor wait
            if (waiting.any { it.error == null } && event != null) {
                keepHere()
                busy = false
                return@launch
            }
            val answer = withTimeoutOrNull(SEND_WAIT_MS) {
                repo.eventCapture(id, JsonObject(body + ("client_id" to JsonPrimitive(clientId))))
            }
            if (event != null && (answer == null || answer.exceptionOrNull()?.let { it !is UserFacingException } == true)) {
                keepHere()
                busy = false
                return@launch
            }
            (answer ?: Result.failure(IllegalStateException(context.getString(S.string.boot_error_default)))).onSuccess { r ->
                if (!r.ok && r.recent != null) {
                    recent = r
                } else {
                    saved = r
                    clear()
                    count++
                    if (call) dial(context, number)
                }
            }.onFailure { error = it.message }
            busy = false
        }
    }
    val f = e?.captureFields.orEmpty()
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(
            e?.name ?: stringResource(S.string.ev_title),
            onBack = onBack,
            subtitle = e?.let {
                stringResource(S.string.ev_live_counter_x, it.captured + waiting.size, it.mine + waiting.size)
            }
        )
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            if (waiting.isNotEmpty()) {
                Banner(
                    stringResource(S.string.ev_off_waiting_x, waiting.size),
                    c.warn,
                    icon = AtIcons.Info,
                    onAction = { showWaiting = true },
                    action = stringResource(S.string.ev_off_see)
                )
            }
            savedHere?.let { Banner(stringResource(S.string.ev_off_saved_x, it), c.ok, icon = AtIcons.Check) }
            saved?.let { s ->
                Banner(
                    stringResource(if (s.isNew) S.string.ev_saved_x else S.string.ev_noted_x, s.name.orEmpty()),
                    c.ok,
                    icon = AtIcons.Check
                )
            }
            OutlinedTextField(
                phone,
                { phone = it.take(16) },
                Modifier.fillMaxWidth(),
                label = { Text(stringResource(S.string.ev_f_phone) + " *") },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone)
            )
            hint?.takeIf { it.known }?.let { h ->
                Banner(
                    if (h.visible) {
                        stringResource(S.string.ev_hint_x, h.name.orEmpty(), listOfNotNull(h.stage, h.with).joinToString(" · "))
                    } else {
                        stringResource(S.string.ev_hint_other)
                    },
                    c.warn,
                    icon = AtIcons.TriangleAlert,
                    onAction = if (h.visible && h.id != null) ({ onOpenLead(h.id!!) }) else null,
                    action = if (h.visible) stringResource(S.string.ev_open_lead) else null
                )
            }
            OutlinedTextField(name, {
                name = it.take(120)
            }, Modifier.fillMaxWidth(), label = { Text(stringResource(S.string.ev_f_person)) }, singleLine = true)
            if ("course" in f && chosenCourses.isNotEmpty()) {
                CapText(stringResource(S.string.ev_fl_course))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    chosenCourses.forEach { co ->
                        FilterChip(selected = course == co.id, onClick = {
                            course = if (course ==
                                co.id
                            ) {
                                null
                            } else {
                                co.id
                            }
                        }, label = { Text(courseLabel(co, bangla)) })
                    }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(S.string.ev_keep_course), Modifier.weight(1f), style = At.type.bodySmall, color = c.textMuted)
                    Switch(checked = keepCourse, onCheckedChange = { keepCourse = it })
                }
            }
            if ("education" in f) {
                CapText(stringResource(S.string.ev_fl_education))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf("SSC", "HSC", "Honours / Degree", "Masters", "Other").forEach { x ->
                        FilterChip(selected = education == x, onClick = {
                            education = if (education ==
                                x
                            ) {
                                null
                            } else {
                                x
                            }
                        }, label = { Text(x) })
                    }
                }
            }
            if ("area" in f) {
                OutlinedTextField(area, {
                    area = it.take(120)
                }, Modifier.fillMaxWidth(), label = { Text(stringResource(S.string.ev_fl_area)) }, singleLine = true)
            }
            if ("guardian_phone" in f) {
                OutlinedTextField(
                    guardian,
                    { guardian = it.take(16) },
                    Modifier.fillMaxWidth(),
                    label = { Text(stringResource(S.string.ev_fl_guardian)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone)
                )
            }
            if ("rating" in f) {
                CapText(stringResource(S.string.ev_fl_rating))
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf("hot" to S.string.ev_hot, "warm" to S.string.ev_warm, "cold" to S.string.ev_cold).forEach { (k, l) ->
                        FilterChip(selected = rating == k, onClick = {
                            rating = if (rating ==
                                k
                            ) {
                                null
                            } else {
                                k
                            }
                        }, label = { Text(stringResource(l)) })
                    }
                }
            }
            if ("note" in f) {
                OutlinedTextField(note, {
                    note = it.take(500)
                }, Modifier.fillMaxWidth(), label = { Text(stringResource(S.string.ev_fl_note)) })
            }
        }
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Button(onClick = { save(false, false) }, enabled = valid && !busy, modifier = Modifier.fillMaxWidth()) {
                Text(stringResource(S.string.ev_save_next))
            }
            OutlinedButton(onClick = { save(false, true) }, enabled = valid && !busy, modifier = Modifier.fillMaxWidth()) {
                Text(stringResource(S.string.ev_save_call))
            }
        }
    }
    if (showWaiting) {
        AtSheet(stringResource(S.string.ev_off_title), onDismiss = { showWaiting = false }) {
            WaitingCaptures(
                waiting,
                onSend = { scope.launch { store.send(repo, store.owner?.userId) } },
                onDelete = { store.remove(it) }
            )
        }
    }
    recent?.let { r ->
        AlertDialog(
            onDismissRequest = { recent = null },
            text = { Text(r.recent?.by?.let { stringResource(S.string.ev_recent_x, it) } ?: stringResource(S.string.ev_off_recent)) },
            confirmButton = {
                TextButton(onClick = {
                    recent = null
                    save(true, false)
                }) { Text(stringResource(S.string.ev_save_again)) }
            },
            dismissButton = { TextButton(onClick = { recent = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
}
