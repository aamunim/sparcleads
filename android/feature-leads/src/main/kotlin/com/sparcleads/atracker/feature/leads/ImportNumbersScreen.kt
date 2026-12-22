package com.sparcleads.atracker.feature.leads

import android.Manifest
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.data.PhoneBook
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ActivityText
import com.sparcleads.atracker.core.model.FbOption
import com.sparcleads.atracker.core.model.LeadDraft
import com.sparcleads.atracker.core.model.LeadDrafts
import com.sparcleads.atracker.core.model.LeadForm
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.NumberLead
import com.sparcleads.atracker.core.model.PhoneEntry
import com.sparcleads.atracker.core.model.PhoneGroup
import com.sparcleads.atracker.core.model.PhoneNumbers
import com.sparcleads.atracker.core.model.SavedNumbers
import com.sparcleads.atracker.core.model.TagItem
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSearchField
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.SkeletonCard
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** What was picked on Import numbers: one draft per number, with its name and intro. */
typealias PickedNumbers = List<LeadDraft>

/**
 * Import numbers (D224): numbers from the call log (last 30 days) or the phonebook, with the ones
 * already a lead marked. Picked numbers get a name and an intro and become drafts or leads.
 */
@Composable
fun ImportNumbersScreen(
    repo: LeadRepository,
    zone: ZoneId,
    startTab: String,
    onBack: () -> Unit,
    onOpenLead: (String) -> Unit,
    /** "Keep as drafts": the picks are saved as drafts by the caller. */
    onDrafts: (PickedNumbers) -> Unit,
    /** "Make leads": the caller opens the form for the first and keeps the rest as drafts. */
    onMakeLeads: (PickedNumbers) -> Unit
) {
    val context = LocalContext.current
    val book = remember { PhoneBook(context) }
    var tab by rememberSaveable { mutableStateOf(if (startTab == "contacts") "contacts" else "calls") }
    var query by rememberSaveable { mutableStateOf("") }
    var filters by remember { mutableStateOf(setOf(PhoneNumbers.Filter.UNKNOWN)) }
    var granted by remember { mutableIntStateOf(0) }
    val calls = remember { mutableStateOf<List<PhoneEntry>?>(null) }
    val contacts = remember { mutableStateOf<List<PhoneEntry>?>(null) }
    var groups by remember { mutableStateOf<List<PhoneGroup>>(emptyList()) }
    var group by remember { mutableStateOf<PhoneGroup?>(null) }
    var leads by remember { mutableStateOf<Map<String, NumberLead>>(emptyMap()) }
    val scope = rememberCoroutineScope()
    var saving by remember { mutableStateOf(false) }
    var lookups by remember { mutableStateOf<Lookups?>(null) }
    var tagItems by remember { mutableStateOf<List<TagItem>>(emptyList()) }
    var progress by remember { mutableStateOf<Int?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var result by remember { mutableStateOf<SavedNumbers?>(null) }
    // phone -> (name, intro) of each picked number, in the order picked
    val picked = remember { mutableStateMapOf<String, Pair<String, String>>() }
    var order by remember { mutableStateOf(listOf<String>()) }
    BackHandler(onBack = onBack)

    val permission = if (tab == "calls") Manifest.permission.READ_CALL_LOG else Manifest.permission.READ_CONTACTS
    val canRead = (if (tab == "calls") book.canReadCalls() else book.canReadContacts()) || granted < 0
    var denied by remember { mutableStateOf(false) }
    // Settings → Phone contacts access (D264); offline it stays allowed, as the list is read on the phone
    var contactsAllowed by remember { mutableStateOf<Boolean?>(null) }
    LaunchedEffect(Unit) { contactsAllowed = repo.canImportContacts().getOrDefault(true) }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        denied = !ok
        granted++
    }
    LaunchedEffect(tab, granted, contactsAllowed) {
        val state = if (tab == "calls") calls else contacts
        if (tab == "contacts" && contactsAllowed != true) return@LaunchedEffect
        if (state.value == null && (if (tab == "calls") book.canReadCalls() else book.canReadContacts())) {
            val list = if (tab == "calls") book.calls() else book.contacts()
            state.value = list
            // goes on when the other tab is opened meanwhile
            scope.launch {
                if (state === contacts) groups = book.groups(list)
                for (part in list.map { it.phone }.filter { it !in leads }.chunked(1000)) {
                    val found = repo.leadsByNumbers(part).getOrNull() ?: break
                    leads = leads + found.associateBy { it.phone }
                }
            }
        }
    }
    val dayStart = remember(zone) { LocalDate.now(zone).atStartOfDay(zone).toInstant().toEpochMilli() }
    val all = (if (tab == "calls") calls.value else contacts.value)
    val inGroup = all?.let { PhoneNumbers.inGroup(it, group.takeIf { tab == "contacts" }) }
    val shown = inGroup?.let { PhoneNumbers.filter(it, query, filters, leads, dayStart) }

    fun save(options: JsonObject) {
        scope.launch {
            error = null
            progress = 0
            val rows = order.map { phone ->
                val (name, intro) = picked[phone] ?: ("" to "")
                buildJsonObject {
                    put("phone", phone)
                    put("name", name.trim())
                    put("intro", intro.trim())
                }
            }
            // the phonebook has its own access rule (D264), so one number from it makes the whole save a phonebook save
            val fromCalls = calls.value.orEmpty().map { it.phone }.toSet()
            val from = if (order.all { it in fromCalls }) "calls" else "contacts"
            var sum = result
            for (part in rows.chunked(SAVE_PART)) {
                repo.saveNumbers(sum?.batchId, JsonArray(part), JsonObject(options + ("from" to JsonPrimitive(from))))
                    .onSuccess { r -> sum = sum?.plus(r) ?: r }
                    .onFailure { error = it.message }
                if (error != null) break
                progress = (progress ?: 0) + part.size
            }
            val done = sum
            if (done != null) {
                leads = leads + done.saved.associateBy { it.phone }
                done.saved.forEach { picked.remove(it.phone) }
                order = order.filter { it in picked }
            }
            progress = null
            if (error == null) {
                picked.clear()
                order = emptyList()
                saving = false
            }
            // after an error the sheet stays: saving again goes on with the same batch
            result = done
        }
    }

    fun picks(): PickedNumbers = order.mapNotNull { phone ->
        val (name, intro) = picked[phone] ?: return@mapNotNull null
        val e = calls.value?.firstOrNull { it.phone == phone }
        LeadDraft(
            id = UUID.randomUUID().toString(),
            createdAt = 0,
            updatedAt = 0,
            form = LeadForm(name = name.trim(), phone = phone, phoneIntro = intro.trim()),
            origin = if (e != null) LeadDraft.ORIGIN_CALL_LOG else LeadDraft.ORIGIN_CONTACTS,
            callType = e?.lastType,
            callAt = e?.lastAt,
            calls = e?.calls ?: 0
        )
    }

    ImportNumbersBody(
        tab = tab,
        onTab = { tab = it },
        contactsOff = contactsAllowed == false,
        canRead = canRead,
        denied = denied,
        onAllow = { ask.launch(permission) },
        onSettings = {
            context.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null)))
        },
        query = query,
        onQuery = { query = it },
        groups = groups,
        group = group,
        onGroup = { group = it },
        filters = filters,
        onFilter = { f -> filters = if (f in filters) filters - f else filters + f },
        shown = shown,
        leads = leads,
        picked = order.mapNotNull { p -> picked[p]?.let { p to it } }.toMap(),
        zone = zone,
        onToggle = { e ->
            if (e.phone in picked) {
                picked.remove(e.phone)
                order = order - e.phone
            } else {
                picked[e.phone] = e.name to ""
                order = order + e.phone
            }
        },
        onAll = {
            val free = shown.orEmpty().filter { it.phone !in leads }
            if (free.all { it.phone in picked }) {
                free.forEach { picked.remove(it.phone) }
                order = order.filter { it in picked }
            } else {
                val more = free.filter { it.phone !in picked }
                more.forEach { picked[it.phone] = it.name to "" }
                order = order + more.map { it.phone }
            }
        },
        onEdit = { phone, name, intro -> picked[phone] = name to intro },
        onOpenLead = onOpenLead,
        onDrafts = { onDrafts(picks()) },
        onMakeLeads = {
            if (order.size == 1) {
                onMakeLeads(picks())
            } else {
                error = null
                result = null
                saving = true
                scope.launch {
                    if (lookups == null) {
                        tagItems = repo.tags().getOrNull().orEmpty().filter { it.isActive }
                        repo.lookups().onSuccess { lookups = it }.onFailure { error = it.message }
                    }
                }
            }
        },
        onBack = onBack
    )
    if (saving) {
        val choices = lookups?.let { l ->
            SaveChoices(
                courses = l.courses.filter { it.isActive }.map { FbOption(it.id, it.displayName()) },
                sources = l.sources.filter { it.isActive }.map { FbOption(it.id, it.displayName()) },
                tags = tagItems.map { FbOption(it.id, it.name) }
            )
        }
        SaveNumbersSheet(order.size, choices, progress, error, onDismiss = { saving = false }, onSave = ::save)
    } else {
        result?.let { r ->
            SavedNumbersDialog(
                r,
                onUndo = {
                    result = null
                    scope.launch {
                        repo.undoImport(r.batchId)
                            .onSuccess { u ->
                                val back = r.saved.map { it.phone }.toSet()
                                if (u.kept == 0) leads = leads.filterKeys { it !in back }
                                Toast.makeText(context, context.getString(S.string.phn_undone, u.removed), Toast.LENGTH_LONG).show()
                            }
                            .onFailure { Toast.makeText(context, it.message, Toast.LENGTH_LONG).show() }
                    }
                },
                onDismiss = { result = null }
            )
        }
    }
}

/** Numbers saved in one call; the server takes 200. */
private const val SAVE_PART = 100

/** The Import numbers screen without its state, for the app and for screenshot tests. */
@Composable
internal fun ImportNumbersBody(
    tab: String,
    onTab: (String) -> Unit,
    contactsOff: Boolean = false,
    canRead: Boolean,
    denied: Boolean,
    onAllow: () -> Unit,
    onSettings: () -> Unit,
    query: String,
    onQuery: (String) -> Unit,
    groups: List<PhoneGroup> = emptyList(),
    group: PhoneGroup? = null,
    onGroup: (PhoneGroup?) -> Unit = {},
    onAll: () -> Unit = {},
    filters: Set<PhoneNumbers.Filter>,
    onFilter: (PhoneNumbers.Filter) -> Unit,
    shown: List<PhoneEntry>?,
    leads: Map<String, NumberLead>,
    picked: Map<String, Pair<String, String>>,
    zone: ZoneId,
    onToggle: (PhoneEntry) -> Unit,
    onEdit: (String, String, String) -> Unit,
    onOpenLead: (String) -> Unit,
    onDrafts: () -> Unit,
    onMakeLeads: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding().imePadding()) {
        AtTopBar(stringResource(S.string.phn_title), onBack = onBack, divider = false)
        // the two tabs
        Row(Modifier.fillMaxWidth().background(c.surface).padding(horizontal = 12.dp)) {
            listOf("calls" to S.string.phn_call_log, "contacts" to S.string.phn_contacts).forEach { (key, label) ->
                val on = tab == key
                Column(
                    Modifier.weight(1f).clickable(role = Role.Tab) { onTab(key) },
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    Text(
                        stringResource(label),
                        Modifier.padding(vertical = 12.dp),
                        style = At.type.label.copy(fontSize = 15.sp, fontWeight = if (on) FontWeight.Bold else FontWeight.Medium),
                        color = if (on) c.primary else c.textMuted
                    )
                    Box(Modifier.fillMaxWidth().height(3.dp).background(if (on) c.primary else c.surface))
                }
            }
        }
        Box(Modifier.fillMaxWidth().height(1.dp).background(c.outline))

        if (tab == "contacts" && contactsOff) {
            Column(Modifier.weight(1f).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                EmptyState(stringResource(S.string.phn_contacts_off), icon = AtIcons.Contact)
                Text(stringResource(S.string.phn_contacts_off_note), style = At.type.bodySmall, color = c.textMuted)
            }
        } else if (!canRead) {
            Column(Modifier.weight(1f).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                EmptyState(
                    stringResource(if (tab == "calls") S.string.phn_need_calls else S.string.phn_need_contacts),
                    icon = if (tab == "calls") AtIcons.PhoneIncoming else AtIcons.Contact
                )
                Text(stringResource(S.string.phn_privacy), style = At.type.bodySmall, color = c.textMuted)
                AtButton(stringResource(S.string.phn_allow), onAllow, Modifier.fillMaxWidth())
                if (denied) {
                    AtButton(
                        stringResource(S.string.phn_open_settings),
                        onSettings,
                        Modifier.fillMaxWidth(),
                        kind = ButtonKind.Outline
                    )
                }
            }
        } else {
            LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        AtSearchField(query, onQuery, stringResource(S.string.phn_search))
                        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            val options = buildList {
                                add(PhoneNumbers.Filter.UNKNOWN to if (tab == "calls") S.string.phn_f_unknown else S.string.phn_f_new)
                                if (tab == "calls") {
                                    add(PhoneNumbers.Filter.TODAY to S.string.phn_f_today)
                                    add(PhoneNumbers.Filter.WEEK to S.string.phn_f_week)
                                    add(PhoneNumbers.Filter.MISSED to S.string.phn_f_missed)
                                }
                            }
                            options.forEach { (f, label) ->
                                FilterPill(stringResource(label), f in filters, { onFilter(f) })
                            }
                        }
                        if (tab == "contacts" && groups.isNotEmpty()) {
                            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                FilterPill(stringResource(S.string.phn_all_contacts), group == null, { onGroup(null) })
                                groups.forEach { g ->
                                    FilterPill("${g.name} · ${g.contactIds.size}", group == g, { onGroup(if (group == g) null else g) })
                                }
                            }
                        }
                        val free = shown.orEmpty().count { it.phone !in leads }
                        if (free > 1) {
                            val all = shown.orEmpty().all { it.phone in leads || it.phone in picked }
                            AtButton(
                                stringResource(if (all) S.string.phn_unmark_all else S.string.phn_mark_all, free),
                                onAll,
                                kind = ButtonKind.Tonal,
                                compact = true
                            )
                        }
                    }
                }
                when {
                    shown == null -> items(4) { SkeletonCard(lines = 1) }
                    shown.isEmpty() -> item { EmptyState(stringResource(S.string.phn_none), icon = AtIcons.Inbox) }
                    else -> items(shown, key = { it.phone }) { e ->
                        NumberRow(
                            e = e,
                            zone = zone,
                            lead = leads[e.phone],
                            pick = picked[e.phone],
                            onToggle = { onToggle(e) },
                            onEdit = { name, intro -> onEdit(e.phone, name, intro) },
                            onOpenLead = onOpenLead
                        )
                    }
                }
            }
        }
        if (picked.isNotEmpty()) {
            Column(Modifier.background(c.surface).padding(top = 10.dp)) {
                Text(
                    stringResource(S.string.phn_picked, picked.size),
                    Modifier.padding(horizontal = 16.dp),
                    style = At.type.bodySmall,
                    color = c.textMuted
                )
                BottomActionBar {
                    AtButton(
                        stringResource(S.string.phn_to_drafts),
                        onDrafts,
                        Modifier.weight(1f),
                        kind = ButtonKind.Outline,
                        // the phone keeps this many drafts; more would push the old ones out
                        enabled = picked.size <= LeadDrafts.MAX
                    )
                    AtButton(stringResource(S.string.phn_make_leads, picked.size), onMakeLeads, Modifier.weight(1.3f))
                }
            }
        }
    }
}

@Composable
private fun NumberRow(
    e: PhoneEntry,
    zone: ZoneId,
    lead: NumberLead?,
    pick: Pair<String, String>?,
    onToggle: () -> Unit,
    onEdit: (String, String) -> Unit,
    onOpenLead: (String) -> Unit
) {
    val c = At.colors
    val on = pick != null
    val shape = RoundedCornerShape(14.dp)
    Column(
        Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(c.surface)
            .border(if (on) 1.5.dp else 1.dp, if (on) c.primary else c.outline, shape)
            .alpha(if (lead != null) 0.75f else 1f)
    ) {
        Row(
            Modifier
                .fillMaxWidth()
                .clickable(role = Role.Checkbox) { if (lead != null) onOpenLead(lead.leadId) else onToggle() }
                .padding(12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Box(
                Modifier
                    .size(24.dp)
                    .clip(RoundedCornerShape(7.dp))
                    .background(
                        if (on) {
                            c.primary
                        } else if (lead != null) {
                            c.surfaceMuted
                        } else {
                            c.surface
                        }
                    )
                    .let { if (on || lead != null) it else it.border(2.dp, c.outline, RoundedCornerShape(7.dp)) },
                contentAlignment = Alignment.Center
            ) {
                if (on) Icon(AtIcons.Check, null, Modifier.size(14.dp), tint = c.onPrimary)
            }
            Column(Modifier.weight(1f)) {
                Text(
                    e.name.ifBlank { e.phone },
                    style = At.type.name.copy(fontSize = 16.sp),
                    color = if (lead != null) c.textMuted else c.text
                )
                val sub = callLine(e, zone)
                if (e.name.isNotBlank() || sub != null) {
                    Text(
                        listOfNotNull(e.phone.takeIf { e.name.isNotBlank() }, sub).joinToString(" · "),
                        style = At.type.bodySmall.copy(fontSize = 12.5.sp),
                        color = when {
                            PhoneNumbers.isMissed(e.lastType) -> c.danger.fg
                            e.lastType == PhoneNumbers.INCOMING -> c.ok.fg
                            else -> c.textMuted
                        }
                    )
                }
            }
            if (lead != null) Pill(stringResource(S.string.phn_already_lead, lead.name), c.ok, bold = true)
        }
        if (pick != null) {
            if (e.name.isBlank() || pick.first != e.name) {
                PickField(stringResource(S.string.lead_name), pick.first, stringResource(S.string.lead_name_hint)) {
                    onEdit(it.take(120), pick.second)
                }
            }
            PickField(stringResource(S.string.lead_intro), pick.second, stringResource(S.string.lead_intro_hint)) {
                onEdit(pick.first, it.take(LeadForm.INTRO_MAX))
            }
        }
    }
}

@Composable
private fun PickField(label: String, value: String, hint: String, onChange: (String) -> Unit) {
    val c = At.colors
    Row(
        Modifier.fillMaxWidth().background(c.surfaceMuted.copy(alpha = 0.55f)).padding(horizontal = 12.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Text(label, style = At.type.label.copy(fontSize = 12.5.sp), color = c.ai.fg)
        BareInput(value, onChange, hint, Modifier.weight(1f))
    }
}

/** "Missed call · 2 times · Today 9:15" for a call-log number; null for the phonebook. */
@Composable
private fun callLine(e: PhoneEntry, zone: ZoneId): String? {
    val at = e.lastAt ?: return null
    val kind = stringResource(
        when {
            PhoneNumbers.isMissed(e.lastType) -> S.string.phn_missed
            e.lastType == PhoneNumbers.OUTGOING -> S.string.phn_outgoing
            else -> S.string.phn_incoming
        }
    )
    return listOfNotNull(
        kind,
        ActivityText.duration(e.lastSeconds.toInt()).takeIf { e.lastSeconds >= 60 },
        stringResource(S.string.phn_times, e.calls).takeIf { e.calls > 1 },
        LeadTime.dayTime(Instant.ofEpochMilli(at).toString(), zone)
    ).joinToString(" · ")
}
