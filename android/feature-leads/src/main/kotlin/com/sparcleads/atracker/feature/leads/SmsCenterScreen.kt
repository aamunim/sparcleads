package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.LeadFilters
import com.sparcleads.atracker.core.model.MessageTemplate
import com.sparcleads.atracker.core.model.SmsBadNumber
import com.sparcleads.atracker.core.model.SmsBalance
import com.sparcleads.atracker.core.model.SmsBatch
import com.sparcleads.atracker.core.model.SmsFields
import com.sparcleads.atracker.core.model.SmsLength
import com.sparcleads.atracker.core.model.SmsPreview
import com.sparcleads.atracker.core.model.SmsSender
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.Segmented
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** Leads handed over from the list's bulk bar (§5.2 8.5): ids, a label and the list's group. */
data class SmsDraft(val ids: List<String>, val label: String, val group: String = "active")

/** The SMS Center (§5.2 8.5): who gets it, the message, the sender and when; then Send. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SmsCenterScreen(
    repo: LeadRepository,
    zone: ZoneId,
    draft: SmsDraft?,
    onHistory: () -> Unit,
    onOpenBatch: (String) -> Unit,
    onOpenLead: (String) -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    val scope = rememberCoroutineScope()
    var allowed by remember { mutableStateOf<Boolean?>(null) }
    var balance by remember { mutableStateOf<SmsBalance?>(null) }
    var senders by remember { mutableStateOf<List<SmsSender>>(emptyList()) }
    var templates by remember { mutableStateOf<List<MessageTemplate>>(emptyList()) }
    var aiCan by remember { mutableStateOf(false) }
    var aiOpen by remember { mutableStateOf(false) }
    var planOpen by remember { mutableStateOf(false) }
    var plan by remember { mutableStateOf(SmsPlan()) }
    LaunchedEffect(Unit) { repo.smsAiCan().onSuccess { aiCan = it } }
    var group by remember { mutableStateOf(draft?.group ?: "active") }
    var ids by remember { mutableStateOf(draft?.ids) }
    var idsLabel by remember { mutableStateOf(draft?.label.orEmpty()) }
    var q by remember { mutableStateOf("") }
    var mine by remember { mutableStateOf(false) }
    var filters by remember { mutableStateOf(LeadFilters()) }
    var filterOpen by remember { mutableStateOf(false) }
    var exclude by remember { mutableStateOf<Set<String>>(emptySet()) }
    var message by remember { mutableStateOf("") }
    var sender by remember { mutableStateOf<String?>(null) }
    var schedule by remember { mutableStateOf<Instant?>(null) }
    var picking by remember { mutableStateOf(false) }
    var name by remember { mutableStateOf("") }
    var preview by remember { mutableStateOf<SmsPreview?>(null) }
    var counting by remember { mutableStateOf(false) }
    var showNames by remember { mutableStateOf(false) }
    var showFields by remember { mutableStateOf(false) }
    var showTemplates by remember { mutableStateOf(false) }
    var bad by remember { mutableStateOf<List<SmsBadNumber>?>(null) }
    var confirm by remember { mutableStateOf(false) }
    var sending by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var balanceTick by remember { mutableIntStateOf(0) }
    BackHandler(onBack = onBack)

    LaunchedEffect(Unit) {
        val ok = repo.smsCanSend().getOrDefault(false)
        allowed = ok
        if (!ok) return@LaunchedEffect
        repo.smsSenders().onSuccess { list ->
            senders = list
            sender =
                (list.firstOrNull { it.isDefault && it.kind == "masking" } ?: list.firstOrNull { it.isDefault } ?: list.firstOrNull())?.id
        }
        repo.templates("sms").onSuccess { t -> templates = t.templates.filter { "sms" in it.channels } }
    }
    LaunchedEffect(allowed, balanceTick) {
        if (allowed != true) return@LaunchedEffect
        repo.smsBalance().onSuccess { balance = it }
        var b = repo.smsBalanceAsk(balanceTick > 0).getOrNull() ?: return@LaunchedEffect
        var tries = 0
        while (b.waiting && tries < 8) {
            delay(if (tries == 0) 700 else 1200)
            b = repo.smsBalance().getOrNull() ?: break
            tries++
        }
        balance = b
    }

    fun request(): JsonObject = buildJsonObject {
        put("group", group)
        ids?.let { put("ids", JsonArray(it.map { id -> JsonPrimitive(id) })) }
        if (ids == null) {
            if (q.isNotBlank()) put("q", q.trim())
            if (mine) put("mine", true)
            if (!filters.isEmpty) put("filter", filters.toJson())
        }
        if (exclude.isNotEmpty()) put("exclude", JsonArray(exclude.map { JsonPrimitive(it) }))
        if (message.isNotBlank()) put("message", message)
    }
    LaunchedEffect(allowed, group, ids, q, mine, filters, exclude, message) {
        if (allowed != true) return@LaunchedEffect
        counting = true
        delay(450)
        repo.smsPreview(request()).onSuccess {
            preview = it
            error = null
        }.onFailure { error = it.message }
        counting = false
    }

    val groupLabel = groupName(group)
    val filterText = filters.active().map { stringResource(filterLabel(it)) }.joinToString(", ")
    if (aiOpen) {
        SmsAiSheet(
            repo,
            about = buildJsonObject {
                put("group", group)
                preview?.willGet?.let { put("audience", "$it") }
                put("filter_label", filterText)
            },
            current = message,
            onUse = {
                message = it.take(1000)
                aiOpen = false
            },
            onDismiss = { aiOpen = false }
        )
    }
    if (planOpen) {
        SmsPlanSheet(
            repo,
            plan,
            onChange = { plan = it },
            onUse = { g, label, leads ->
                group = g.group
                ids = leads
                idsLabel = label
                q = ""
                filters = LeadFilters()
                exclude = emptySet()
                showNames = false
                message = g.message.take(1000)
                plan = plan.copy(used = g.key)
                planOpen = false
            },
            onDismiss = { planOpen = false }
        )
    }
    if (filterOpen) {
        SmsFilterSheet(
            repo,
            filters,
            countFor = { f ->
                val ask = JsonObject(request() + ("filter" to f.toJson()))
                repo.smsPreview(ask).getOrNull()?.willGet
            },
            onApply = {
                filters = it
                exclude = emptySet()
                filterOpen = false
            },
            onBack = { filterOpen = false }
        )
        return
    }
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.smsc_title), onBack = onBack) {
            balance?.let { b ->
                TextButton(onClick = { balanceTick++ }) {
                    Text(
                        if (b.balance != null) "৳" + Math.round(b.balance!!) else "—",
                        color = if (b.isLow) c.warn.fg else c.textMuted,
                        style = At.type.bodySmall
                    )
                }
            }
            IconButton(onClick = onHistory) { Icon(AtIcons.History, contentDescription = stringResource(S.string.smsc_history)) }
        }
        when (allowed) {
            null -> {
                Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                return@Column
            }
            false -> {
                Banner(stringResource(S.string.smsc_not_allowed), c.warn, Modifier.padding(16.dp), icon = AtIcons.Info)
                return@Column
            }
            else -> {}
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 16.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            if (aiCan) SmsPlanCard(onOpen = { planOpen = true })
            Segmented(
                listOf(
                    "active" to stringResource(S.string.smsc_g_active),
                    "not_now" to stringResource(S.string.smsc_g_not_now),
                    "admitted" to stringResource(S.string.smsc_g_admitted)
                ),
                selected = group,
                onSelect = {
                    if (it != group) {
                        group = it
                        ids = null
                        q = ""
                        filters = LeadFilters()
                        exclude = emptySet()
                        showNames = false
                    }
                }
            )

            CapText(stringResource(S.string.smsc_recipients))
            val chosen = ids
            if (chosen != null) {
                FilterPill(
                    stringResource(S.string.smsc_chosen, idsLabel, chosen.size),
                    selected = true,
                    icon = AtIcons.X,
                    onClick = { ids = null }
                )
            } else {
                OutlinedTextField(
                    q,
                    { q = it.take(60) },
                    Modifier.fillMaxWidth(),
                    placeholder = { Text(stringResource(S.string.smsc_search)) },
                    singleLine = true,
                    leadingIcon = { Icon(AtIcons.Search, null) }
                )
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    FilterPill(stringResource(S.string.smsc_mine), selected = mine, onClick = { mine = !mine })
                    FilterPill(
                        if (filters.isEmpty) {
                            stringResource(S.string.smsc_filters)
                        } else {
                            stringResource(S.string.smsc_filters_n, filters.count)
                        },
                        selected = !filters.isEmpty,
                        icon = AtIcons.SlidersHorizontal,
                        onClick = { filterOpen = true }
                    )
                }
                if (filterText.isNotEmpty()) Text(filterText, style = At.type.bodySmall, color = c.textMuted)
            }
            val p = preview
            if (p != null) {
                Text(
                    stringResource(S.string.smsc_will_get, p.willGet, p.visible),
                    style = At.type.name,
                    color = if (counting) c.textFaint else c.text
                )
                if (p.capped) Text(stringResource(S.string.smsc_capped, p.limit), style = At.type.bodySmall, color = c.warn.fg)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    val noGood = p.noNumber + p.stopped
                    if (noGood > 0) {
                        FilterPill(
                            stringResource(
                                S.string.smsc_no_good,
                                noGood
                            ),
                            selected = false,
                            icon = AtIcons.TriangleAlert,
                            onClick = {
                                scope.launch { repo.smsBadNumbers(request()).onSuccess { bad = it }.onFailure { error = it.message } }
                            }
                        )
                    }
                    if (p.altUsed > 0) Pill(stringResource(S.string.smsc_alt, p.altUsed), c.info, bold = false)
                    if (p.sameNumber > 0) Pill(stringResource(S.string.smsc_same, p.sameNumber), c.neutral, bold = false)
                    if (p.otherGroup > 0) Pill(stringResource(S.string.smsc_other_group, p.otherGroup, groupLabel), c.neutral, bold = false)
                    if (p.selected >
                        p.visible
                    ) {
                        Pill(stringResource(S.string.smsc_not_yours, p.selected - p.visible), c.neutral, bold = false)
                    }
                    if (p.gotBefore > 0) Pill(stringResource(S.string.smsc_before, p.gotBefore), c.neutral, bold = false)
                    if (exclude.isNotEmpty()) Pill(stringResource(S.string.smsc_taken_out, exclude.size), c.neutral, bold = false)
                }
                if (p.names.isNotEmpty()) {
                    TextButton(onClick = { showNames = !showNames }) {
                        Text(stringResource(if (showNames) S.string.smsc_hide_names else S.string.smsc_see_names, p.names.size))
                    }
                }
                if (showNames) {
                    AtCard(Modifier.fillMaxWidth()) {
                        p.names.forEach { n ->
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Checkbox(checked = n.leadId !in exclude, onCheckedChange = { exclude = exclude + n.leadId })
                                Text(
                                    n.name + " · " + n.phone + (if (n.alt) " · Alt" else ""),
                                    style = At.type.body,
                                    modifier = Modifier.weight(1f)
                                )
                            }
                        }
                        if (exclude.isNotEmpty()) {
                            TextButton(onClick = { exclude = emptySet() }) { Text(stringResource(S.string.smsc_put_back)) }
                        }
                    }
                }
            } else if (counting) {
                Text(stringResource(S.string.smsc_counting), style = At.type.body, color = c.textMuted)
            }

            CapText(stringResource(S.string.smsc_message))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                FilterPill(stringResource(S.string.smsc_templates, templates.size), selected = showTemplates, onClick = {
                    showTemplates = !showTemplates
                    showFields = false
                })
                if (aiCan) {
                    FilterPill(stringResource(S.string.smsai_open), selected = false, icon = AtIcons.Sparkles, onClick = { aiOpen = true })
                }
                FilterPill(stringResource(S.string.smsc_fields), selected = showFields, onClick = {
                    showFields = !showFields
                    showTemplates = false
                })
            }
            if (showTemplates) {
                if (templates.isEmpty()) {
                    Text(stringResource(S.string.smsc_no_templates), style = At.type.bodySmall, color = c.textMuted)
                }
                templates.forEach { t ->
                    ListLine(t.name, t.body.take(80), onClick = {
                        message = t.body.take(1000)
                        showTemplates = false
                    })
                }
            }
            if (showFields) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    SmsFields.all.forEach { f -> FilterPill(f, selected = false, onClick = { message = (message + f).take(1000) }) }
                }
            }
            OutlinedTextField(
                message,
                { message = it.take(1000) },
                Modifier.fillMaxWidth(),
                placeholder = { Text("আসসালামু আলাইকুম {first_name}, …") },
                minLines = 4
            )
            Text(
                stringResource(S.string.smsc_counter, message.length, 1000, SmsLength.parts(message + "x".repeat(p?.stopLen ?: 0))) +
                    (if (SmsLength.unicode(message)) " · " + stringResource(S.string.sms_unicode) else "") +
                    (p?.stopLen?.takeIf { it > 0 }?.let { " · " + stringResource(S.string.smsc_stop_note, it) } ?: ""),
                style = At.type.bodySmall,
                color = c.textMuted
            )
            p?.first?.body?.takeIf { message.isNotBlank() }?.let { body ->
                Surface(color = c.info.bg, shape = RoundedCornerShape(14.dp), modifier = Modifier.fillMaxWidth()) {
                    Column(Modifier.padding(12.dp)) {
                        Text(p.first!!.name, style = At.type.bodySmall, color = c.textMuted)
                        Text(body, style = At.type.body, color = c.text)
                    }
                }
            }

            CapText(stringResource(S.string.smsc_from_when))
            if (senders.isEmpty()) {
                Banner(stringResource(S.string.sms_no_sender), c.warn, icon = AtIcons.Info)
            } else {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    senders.forEach { s ->
                        FilterPill(
                            s.senderId + " · " + stringResource(
                                if (s.kind ==
                                    "masking"
                                ) {
                                    S.string.sms_masking
                                } else {
                                    S.string.sms_non_masking
                                }
                            ),
                            selected = sender == s.id,
                            onClick = { sender = s.id }
                        )
                    }
                }
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                FilterPill(stringResource(S.string.smsc_now), selected = schedule == null, onClick = { schedule = null })
                FilterPill(
                    schedule?.let { LeadTime.dayTime(it.toString(), zone) } ?: stringResource(S.string.smsc_schedule),
                    selected = schedule != null,
                    icon = AtIcons.Clock,
                    onClick = { picking = true }
                )
            }
            OutlinedTextField(
                name,
                { name = it.take(80) },
                Modifier.fillMaxWidth(),
                label = { Text(stringResource(S.string.smsc_name)) },
                placeholder = { draft?.label?.let { Text(it) } },
                singleLine = true
            )
        }

        // the fixed bottom bar
        val p = preview
        val tooSoon = schedule?.let { it.isBefore(Instant.now().plusSeconds(60)) } == true
        val ready = p != null && p.willGet > 0 && message.isNotBlank() && sender != null && !counting && !sending && !tooSoon &&
            !p.shortOfCredit
        Surface(color = c.surface, modifier = Modifier.fillMaxWidth()) {
            Row(Modifier.padding(12.dp), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(
                        if (counting ||
                            p == null
                        ) {
                            stringResource(S.string.smsc_counting)
                        } else {
                            stringResource(S.string.smsc_people, p.willGet)
                        },
                        style = At.type.name
                    )
                    Text(
                        when {
                            tooSoon -> stringResource(S.string.smsc_later_time)
                            message.isBlank() -> stringResource(S.string.smsc_write)
                            p?.shortOfCredit == true -> stringResource(S.string.smsc_credit_short, p.parts, p.credit ?: 0)
                            else -> listOfNotNull(
                                stringResource(S.string.smsc_parts, p?.parts ?: 0),
                                p?.credit?.let { stringResource(S.string.smsc_credit_left, it) }
                            ).joinToString(" · ")
                        },
                        style = At.type.bodySmall,
                        color = if (tooSoon || p?.shortOfCredit == true) c.danger.fg else c.textMuted
                    )
                }
                Button(enabled = ready, onClick = { confirm = true }) {
                    Text(stringResource(if (schedule == null) S.string.smsc_send else S.string.smsc_schedule_btn))
                }
            }
        }
    }

    if (picking) {
        DateTimePickerDialog(zone, 10, onPicked = {
            schedule = it
            picking = false
        }, onDismiss = { picking = false })
    }
    bad?.let { list ->
        AlertDialog(
            onDismissRequest = { bad = null },
            title = { Text(stringResource(S.string.smsc_bad_title)) },
            text = {
                Column(Modifier.verticalScroll(rememberScrollState())) {
                    Text(stringResource(S.string.smsc_bad_hint), style = At.type.bodySmall, color = c.textMuted)
                    list.forEach { b ->
                        ListLine(
                            b.name,
                            listOfNotNull(b.phone, b.altPhone?.let { "Alt $it" }, badWhy(b.why)).joinToString(" · "),
                            onClick = {
                                bad = null
                                onOpenLead(b.id)
                            }
                        )
                    }
                }
            },
            confirmButton = { TextButton(onClick = { bad = null }) { Text(stringResource(S.string.common_close)) } }
        )
    }
    if (confirm) {
        val p = preview
        val s = senders.firstOrNull { it.id == sender }
        val whenText = schedule?.let { LeadTime.dayTime(it.toString(), zone) } ?: stringResource(S.string.smsc_soon)
        AlertDialog(
            onDismissRequest = { confirm = false },
            title = { Text(stringResource(S.string.smsc_confirm_q, p?.willGet ?: 0)) },
            text = {
                Text(
                    stringResource(
                        S.string.smsc_confirm_d,
                        groupLabel,
                        s?.senderId ?: "",
                        p?.parts ?: 0,
                        SmsLength.parts(message + "x".repeat(p?.stopLen ?: 0)),
                        whenText
                    )
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    confirm = false
                    sending = true
                    scope.launch {
                        val body = buildJsonObject {
                            request().forEach { (k, v) -> put(k, v) }
                            put("sender", sender)
                            if (name.isNotBlank()) put("name", name.trim()) else draft?.label?.let { put("name", it) }
                            (draft?.label?.takeIf { ids != null } ?: filterText.takeIf { ids == null && it.isNotEmpty() })
                                ?.let { put("filter_label", it.take(200)) }
                            schedule?.let { put("at", it.toString()) }
                        }
                        repo.smsSend(body).onSuccess {
                            message = ""
                            name = ""
                            balanceTick++
                            onOpenBatch(it.batchId)
                        }.onFailure { error = it.message }
                        sending = false
                    }
                }) { Text(stringResource(if (schedule == null) S.string.smsc_send else S.string.smsc_schedule_btn)) }
            },
            dismissButton = { TextButton(onClick = { confirm = false }) { Text(stringResource(S.string.common_close)) } }
        )
    }
}

@Composable
private fun groupName(g: String?) = stringResource(
    when (g) {
        "not_now" -> S.string.smsc_g_not_now
        "admitted" -> S.string.smsc_g_admitted
        else -> S.string.smsc_g_active
    }
)

@Composable
private fun badWhy(why: String) = stringResource(
    when (why) {
        "opted_out" -> S.string.smsc_why_opted_out
        "no_consent" -> S.string.smsc_why_no_consent
        "blocked" -> S.string.smsc_why_blocked
        "freq_cap" -> S.string.smsc_why_freq_cap
        else -> S.string.smsc_why_no_number
    }
)

@Composable
private fun statusLabel(s: String) = stringResource(
    when (s) {
        "sent" -> S.string.smsc_st_sent
        "delivered" -> S.string.smsc_st_delivered
        "undelivered" -> S.string.smsc_st_undelivered
        "failed" -> S.string.smsc_st_failed
        "cancelled" -> S.string.smsc_st_stopped
        "sending" -> S.string.smsc_st_sending
        else -> S.string.smsc_st_waiting
    }
)

/** SMS sent so far (§5.2 8.7): the last 100 sends; reloads every 15 s while some are waiting. */
@Composable
fun SmsHistoryScreen(repo: LeadRepository, zone: ZoneId, onOpen: (String) -> Unit, onBack: () -> Unit) {
    val c = At.colors
    var list by remember { mutableStateOf<List<SmsBatch>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = onBack)
    LaunchedEffect(Unit) {
        while (true) {
            repo.smsBatches().onSuccess { list = it }.onFailure { error = it.message }
            if (list?.any { it.waiting > 0 } != true) break
            delay(15_000)
            repo.smsCheckNow()
        }
    }
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.smsc_history), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            val l = list
            when {
                l == null && error == null -> Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator()
                }
                l.isNullOrEmpty() -> Text(stringResource(S.string.smsc_history_empty), style = At.type.body, color = c.textMuted)
                else -> l.forEach { b -> BatchCard(b, zone, onClick = { onOpen(b.id) }) }
            }
        }
    }
}

@Composable
private fun BatchCard(b: SmsBatch, zone: ZoneId, onClick: (() -> Unit)?) {
    val c = At.colors
    AtCard(Modifier.fillMaxWidth(), onClick = onClick) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            val who = when (b.audience) {
                "test" -> "🧪 " + stringResource(S.string.sms_test)
                "staff" -> "🧑‍💼 " + stringResource(S.string.smsc_staff)
                else -> "👥 " + groupName(b.group)
            }
            Text(b.name ?: b.message.take(40), style = At.type.name, color = c.text, maxLines = 1)
            Text(
                who + (b.scheduledAt?.takeIf { b.waiting > 0 }?.let { " · ⏰ " + (LeadTime.dayTime(it, zone) ?: "") } ?: ""),
                style = At.type.bodySmall,
                color = c.textMuted
            )
            Text(b.message, style = At.type.body, color = c.textBody, maxLines = 3)
            Text(
                buildString {
                    append("✅ ${b.sent}")
                    if (b.delivered > 0) append("  📬 ${b.delivered}")
                    if (b.undelivered > 0) append("  📭 ${b.undelivered}")
                    if (b.failed > 0) append("  ❌ ${b.failed}")
                    if (b.cancelled > 0) append("  ⏹ ${b.cancelled}")
                    if (b.waiting > 0) append("  ⏳ ${b.waiting}")
                },
                style = At.type.body
            )
            Text(
                stringResource(S.string.smsc_from_by, b.sender, b.by ?: "", b.partsSent, LeadTime.dayTime(b.createdAt, zone) ?: ""),
                style = At.type.bodySmall,
                color = c.textMuted
            )
        }
    }
}

/** One send (§5.2 8.7 detail): counts, Stop the rest, Send again, and every message. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SmsBatchScreen(repo: LeadRepository, zone: ZoneId, id: String, onOpenLead: (String) -> Unit, onBack: () -> Unit) {
    val c = At.colors
    val scope = rememberCoroutineScope()
    var b by remember { mutableStateOf<SmsBatch?>(null) }
    var filter by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var note by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    val stoppedText = stringResource(S.string.smsc_stopped_n)
    val againText = stringResource(S.string.smsc_again_n)
    BackHandler(onBack = onBack)
    LaunchedEffect(id, filter, reload) {
        while (true) {
            repo.smsBatch(id, filter).onSuccess { b = it }.onFailure { error = it.message }
            if ((b?.waiting ?: 0) == 0) break
            delay(10_000)
            repo.smsCheckNow()
        }
    }
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.smsc_detail), onBack = onBack)
        val x = b
        if (x == null) {
            error?.let { Banner(it, c.danger, Modifier.padding(16.dp), icon = AtIcons.TriangleAlert) }
                ?: Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Column
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            note?.let { Banner(it, c.ok, icon = AtIcons.Check) }
            BatchCard(x, zone, onClick = null)
            x.filterLabel?.let { Text(it, style = At.type.bodySmall, color = c.textMuted) }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                if (x.waiting > 0) {
                    FilterPill(stringResource(S.string.smsc_stop_rest), selected = false, icon = AtIcons.X, onClick = {
                        scope.launch {
                            repo.smsBatchCancel(id).onSuccess {
                                note = stoppedText.format(it)
                                reload++
                            }.onFailure { error = it.message }
                        }
                    })
                }
                if (x.failed + x.cancelled > 0) {
                    FilterPill(
                        stringResource(
                            S.string.smsc_send_again,
                            x.failed + x.cancelled
                        ),
                        selected = false,
                        icon = AtIcons.RotateCcw,
                        onClick = {
                            scope.launch {
                                repo.smsBatchRetry(id).onSuccess {
                                    note = againText.format(it)
                                    reload++
                                }.onFailure { error = it.message }
                            }
                        }
                    )
                }
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                listOfNotNull(
                    null to stringResource(S.string.smsc_all),
                    "sent" to statusLabel("sent") + " ${x.sent}",
                    ("delivered" to statusLabel("delivered") + " ${x.delivered}").takeIf { x.delivered > 0 },
                    ("undelivered" to statusLabel("undelivered") + " ${x.undelivered}").takeIf { x.undelivered > 0 },
                    "failed" to statusLabel("failed") + " ${x.failed}",
                    "waiting" to statusLabel("queued") + " ${x.waiting}",
                    "cancelled" to statusLabel("cancelled") + " ${x.cancelled}"
                ).forEach { (k, label) -> FilterPill(label, selected = filter == k, onClick = { filter = k }) }
            }
            x.rows.forEach { r ->
                val icon = when (r.delivery ?: r.status) {
                    "delivered" -> "📬"
                    "undelivered" -> "📭"
                    "sent" -> "✅"
                    "failed" -> "❌"
                    "cancelled" -> "⏹"
                    else -> "⏳"
                }
                val leadId = r.leadId
                ListLine(
                    "$icon " + (r.name ?: r.phone),
                    listOfNotNull(
                        r.phone,
                        statusLabel(r.delivery ?: r.status),
                        "${r.parts} SMS",
                        LeadTime.dayTime(r.notBefore ?: r.at, zone)
                    ).joinToString(" · ") +
                        ((r.error ?: r.deliveryNote?.takeIf { r.delivery == "undelivered" })?.let { "\n$it" } ?: ""),
                    onClick = leadId?.let { { onOpenLead(it) } }
                )
            }
        }
    }
}
