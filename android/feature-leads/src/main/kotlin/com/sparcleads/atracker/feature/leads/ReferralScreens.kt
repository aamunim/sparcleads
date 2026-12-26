package com.sparcleads.atracker.feature.leads

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.HandoverPerson
import com.sparcleads.atracker.core.model.InboxRow
import com.sparcleads.atracker.core.model.LookupItem
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.ReferralInbox
import com.sparcleads.atracker.core.model.ReferrerList
import com.sparcleads.atracker.core.model.ReferrerPage
import com.sparcleads.atracker.core.model.ReferrerRow
import com.sparcleads.atracker.core.model.RewardItem
import com.sparcleads.atracker.core.model.latinDigits
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtFab
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSearchField
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.NavRow
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.core.ui.StatTile
import com.sparcleads.atracker.core.ui.TextButton
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

internal fun dial(context: android.content.Context, phone: String) {
    runCatching { context.startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:$phone"))) }
}

private fun courseName(c: LookupItem, bangla: Boolean) = if (bangla && !c.nameBn.isNullOrBlank()) c.nameBn!! else c.name

// ---------------------------------------------------------------------------
// The referrer list (§6.2 13.1, reduced)
// ---------------------------------------------------------------------------

@Composable
fun ReferrersScreen(
    repo: LeadRepository,
    lookups: Lookups,
    onOpen: (String) -> Unit,
    onInbox: () -> Unit,
    onTop: () -> Unit,
    onImport: () -> Unit,
    onDuplicates: () -> Unit,
    onBack: () -> Unit
) {
    var q by remember { mutableStateOf("") }
    var chip by remember { mutableStateOf("all") }
    var sort by remember { mutableStateOf("az") }
    var data by remember { mutableStateOf<ReferrerList?>(null) }
    val rows = remember { mutableStateListOf<ReferrerRow>() }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var adding by remember { mutableStateOf(false) }
    var exporting by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val bangla = LocalConfiguration.current.locales[0].language == "bn"
    BackHandler(onBack = onBack)
    LaunchedEffect(q, chip, sort, reload) {
        delay(if (q.isBlank()) 0 else 350)
        repo.referrers(q, chip, sort, 0).onSuccess {
            data = it
            rows.clear()
            rows.addAll(it.rows)
            error = null
        }.onFailure { error = it.message }
    }
    val c = At.colors
    Box(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        Column(Modifier.fillMaxSize()) {
            AtTopBar(stringResource(S.string.ref_title), onBack = onBack, count = data?.total?.toString()) {
                IconAction(AtIcons.Star, stringResource(S.string.ref_top_title), onClick = onTop)
                if (rows.isNotEmpty()) IconAction(AtIcons.Download, stringResource(S.string.rpx_title), onClick = { exporting = true })
            }
            Column(
                Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 96.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
                AtSearchField(q, { q = it }, stringResource(S.string.ref_search))
                data?.let { d ->
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        StatTile(d.referredMonth.toString(), stringResource(S.string.ref_tile_referred), Modifier.weight(1f))
                        StatTile(d.admittedMonth.toString(), stringResource(S.string.ref_tile_admitted), Modifier.weight(1f))
                        d.rewardsDue?.let { StatTile(taka(it.toDouble()), stringResource(S.string.ref_tile_due), Modifier.weight(1f)) }
                    }
                    AtCard(Modifier.fillMaxWidth()) {
                        NavRow(
                            stringResource(S.string.ref_inbox_title),
                            subtitle = stringResource(S.string.ref_inbox_sub),
                            badge = d.inboxNew.takeIf { it > 0 }?.toString(),
                            icon = AtIcons.Inbox,
                            tone = c.info,
                            onClick = onInbox
                        )
                        if (d.canManage) {
                            NavRow(stringResource(S.string.ref_import_title), icon = AtIcons.Upload, tone = c.teal, onClick = onImport)
                            NavRow(stringResource(S.string.ref_dup_title), icon = AtIcons.GitMerge, tone = c.warn, onClick = onDuplicates)
                        }
                    }
                }
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf(
                        "all" to S.string.ref_chip_all,
                        "referred" to S.string.ref_chip_referred,
                        "no_course" to S.string.ref_chip_no_course
                    )
                        .forEach { (k, l) -> FilterChip(selected = chip == k, onClick = { chip = k }, label = { Text(stringResource(l)) }) }
                }
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf(
                        "az" to S.string.ref_sort_az,
                        "referrals" to S.string.ref_sort_referrals,
                        "admitted" to S.string.ref_sort_admitted,
                        "latest" to S.string.ref_sort_latest,
                        "newest" to S.string.ref_sort_newest
                    ).forEach { (k, l) -> FilterChip(selected = sort == k, onClick = { sort = k }, label = { Text(stringResource(l)) }) }
                }
                val d = data
                if (d == null && error == null) {
                    Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                } else if (rows.isEmpty()) {
                    EmptyState(
                        stringResource(if (q.isBlank() && chip == "all") S.string.ref_empty else S.string.ref_none_match),
                        body = if (q.isBlank() && chip == "all") stringResource(S.string.ref_empty_body) else null,
                        icon = AtIcons.Users
                    )
                }
                rows.forEach { r ->
                    AtCard(Modifier.fillMaxWidth(), onClick = { onOpen(r.id) }) {
                        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(r.name, style = At.type.name, color = c.text, modifier = Modifier.weight(1f))
                                r.phone?.let { p ->
                                    IconAction(AtIcons.Phone, stringResource(S.string.ref_call), onClick = { dial(context, p) })
                                }
                                (r.whatsapp ?: r.phone)?.let { p ->
                                    IconAction(AtIcons.MessageCircle, "WhatsApp", onClick = { openLeadWhatsApp(context, p, null, null) })
                                }
                            }
                            Text(
                                listOfNotNull(
                                    r.phone ?: stringResource(S.string.ref_no_number),
                                    (if (bangla && !r.courseBn.isNullOrBlank()) r.courseBn else r.course),
                                    r.passingYear?.let { stringResource(S.string.ref_passed_x, it.toString()) }
                                ).joinToString(" · "),
                                style = At.type.bodySmall,
                                color = c.textMuted
                            )
                            FlowRowPills(r)
                        }
                    }
                }
                if (d?.more == true) {
                    OutlinedButton(onClick = {
                        scope.launch {
                            repo.referrers(q, chip, sort, rows.size).onSuccess {
                                rows.addAll(it.rows)
                                data = it.copy(rows = rows.toList())
                            }.onFailure { error = it.message }
                        }
                    }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.ref_more)) }
                }
            }
        }
        if (data?.canManage == true) {
            AtFab(
                onClick = { adding = true },
                contentDescription = stringResource(S.string.ref_add),
                text = stringResource(S.string.ref_add),
                modifier = Modifier.align(Alignment.BottomEnd).padding(16.dp)
            )
        }
    }
    if (adding) {
        ReferrerEditDialog(null, lookups, onDismiss = { adding = false }) { body, done ->
            scope.launch {
                repo.referrerSave(null, body).onSuccess {
                    adding = false
                    reload++
                    onOpen(it)
                }.onFailure { done(it.message) }
            }
        }
    }
    if (exporting) {
        val title = stringResource(S.string.ref_title)
        val header = listOf(
            stringResource(S.string.ref_f_name),
            stringResource(S.string.ref_f_phone),
            stringResource(S.string.ref_f_course),
            stringResource(S.string.ref_f_year),
            stringResource(S.string.ref_n_referrals),
            stringResource(S.string.ref_n_leads),
            stringResource(S.string.ref_n_admitted)
        )
        ExportDialog(onDismiss = { exporting = false }) { fmt ->
            exporting = false
            val table = ReportTable(
                title,
                "",
                header,
                rows.map { listOf(it.name, it.phone, it.course, it.passingYear, it.referrals, it.leads, it.admitted) }
            )
            scope.launch { ReportExport.share(context, table, "referrers", fmt) }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun FlowRowPills(r: ReferrerRow) {
    val c = At.colors
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        if (!r.hasCourse) Pill(stringResource(S.string.ref_no_course), c.danger)
        if (r.referrals > 0) Pill(stringResource(S.string.ref_n_referred_x, r.referrals), c.info)
        if (r.leads > 0) Pill(stringResource(S.string.ref_n_leads_x, r.leads), c.teal)
        if (r.admitted > 0) Pill(stringResource(S.string.ref_n_admitted_x, r.admitted), c.ok)
        if (r.new > 0) Pill(stringResource(S.string.ref_n_new_x, r.new), c.warn)
    }
}

// ---------------------------------------------------------------------------
// Add / edit (§6.2 13.5, reduced)
// ---------------------------------------------------------------------------

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun ReferrerEditDialog(
    initial: ReferrerPage?,
    lookups: Lookups,
    onDismiss: () -> Unit,
    onSave: (JsonObject, (String?) -> Unit) -> Unit
) {
    val bangla = LocalConfiguration.current.locales[0].language == "bn"
    var name by remember { mutableStateOf(initial?.name ?: "") }
    var phone by remember { mutableStateOf(initial?.phone ?: "") }
    var wa by remember { mutableStateOf(initial?.whatsapp ?: "") }
    var email by remember { mutableStateOf(initial?.email ?: "") }
    var course by remember { mutableStateOf(initial?.courseId) }
    var old by remember { mutableStateOf(initial?.courseNameOld ?: "") }
    var session by remember { mutableStateOf(initial?.session ?: "") }
    var year by remember { mutableStateOf(initial?.passingYear?.toString() ?: "") }
    var roll by remember { mutableStateOf(initial?.studentRef ?: "") }
    var notes by remember { mutableStateOf(initial?.notes ?: "") }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    val c = At.colors
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(if (initial == null) S.string.ref_add else S.string.ref_edit)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
                OutlinedTextField(name, { name = it }, label = { Text(stringResource(S.string.ref_f_name) + " *") }, singleLine = true)
                OutlinedTextField(
                    phone,
                    { phone = it },
                    label = { Text(stringResource(S.string.ref_f_phone)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone)
                )
                OutlinedTextField(
                    wa,
                    { wa = it },
                    label = { Text(stringResource(S.string.ref_f_wa)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone)
                )
                OutlinedTextField(email, { email = it }, label = { Text(stringResource(S.string.ref_f_email)) }, singleLine = true)
                CapText(stringResource(S.string.ref_f_course) + " *")
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    lookups.courses.filter { it.isActive || it.id == course }.forEach { co ->
                        FilterChip(
                            selected = course == co.id,
                            onClick = { course = if (course == co.id) null else co.id },
                            label = { Text(courseName(co, bangla)) }
                        )
                    }
                }
                if (course == null) {
                    OutlinedTextField(old, { old = it }, label = { Text(stringResource(S.string.ref_f_course_old)) }, singleLine = true)
                }
                OutlinedTextField(session, { session = it }, label = { Text(stringResource(S.string.ref_f_session)) }, singleLine = true)
                OutlinedTextField(
                    year,
                    { year = it.latinDigits().filter { ch -> ch.isDigit() }.take(4) },
                    label = { Text(stringResource(S.string.ref_f_year)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number)
                )
                OutlinedTextField(roll, { roll = it }, label = { Text(stringResource(S.string.ref_f_roll)) }, singleLine = true)
                OutlinedTextField(notes, { notes = it }, label = { Text(stringResource(S.string.ref_f_notes)) })
            }
        },
        confirmButton = {
            TextButton(enabled = !busy, onClick = {
                busy = true
                error = null
                onSave(
                    buildJsonObject {
                        put("name", name.trim())
                        put("phone", phone.trim())
                        put("whatsapp", wa.trim())
                        put("email", email.trim())
                        put("course_id", course)
                        put("course_name_old", if (course == null) old.trim() else "")
                        put("session", session.trim())
                        put("passing_year", year.trim())
                        put("student_ref", roll.trim())
                        put("notes", notes.trim())
                    }
                ) {
                    busy = false
                    error = it
                }
            }) { Text(stringResource(S.string.common_save)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) } }
    )
}

// ---------------------------------------------------------------------------
// Add a referral (§6.2 13.8 AddReferralSheet)
// ---------------------------------------------------------------------------

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun AddReferralDialog(repo: LeadRepository, referrerId: String, lookups: Lookups, onDismiss: (added: Boolean) -> Unit) {
    val bangla = LocalConfiguration.current.locales[0].language == "bn"
    var name by remember { mutableStateOf("") }
    var phone by remember { mutableStateOf("") }
    var course by remember { mutableStateOf<String?>(null) }
    var area by remember { mutableStateOf("") }
    var note by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    var info by remember { mutableStateOf<String?>(null) }
    var added by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val c = At.colors
    val leadMsg = stringResource(S.string.ref_already_lead_x)
    val leadHidden = stringResource(S.string.ref_already_lead_hidden)
    val addedMsg = stringResource(S.string.ref_added_inbox)
    fun send(another: Boolean) {
        busy = true
        error = null
        scope.launch {
            repo.referralAdd(
                referrerId,
                buildJsonObject {
                    put("name", name.trim())
                    put("phone", phone.trim())
                    put("course_id", course)
                    put("area", area.trim())
                    put("note", note.trim())
                }
            ).onSuccess { r ->
                added = true
                val hint = r.lead
                info = when {
                    hint == null -> addedMsg
                    hint.name != null -> leadMsg.format(hint.name, hint.assignee ?: "—")
                    else -> leadHidden
                }
                if (another) {
                    name = ""
                    phone = ""
                    note = ""
                } else if (hint == null) {
                    onDismiss(true)
                }
            }.onFailure { error = it.message }
            busy = false
        }
    }
    AlertDialog(
        onDismissRequest = { onDismiss(added) },
        title = { Text(stringResource(S.string.ref_add_referral)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
                info?.let { Banner(it, c.info, icon = AtIcons.Info) }
                OutlinedTextField(name, { name = it }, label = { Text(stringResource(S.string.ref_f_name) + " *") }, singleLine = true)
                OutlinedTextField(
                    phone,
                    { phone = it },
                    label = { Text(stringResource(S.string.ref_f_phone) + " *") },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone)
                )
                CapText(stringResource(S.string.ref_f_interested))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    lookups.courses.filter { it.isActive }.forEach { co ->
                        FilterChip(
                            selected = course == co.id,
                            onClick = { course = if (course == co.id) null else co.id },
                            label = { Text(courseName(co, bangla)) }
                        )
                    }
                }
                OutlinedTextField(area, { area = it }, label = { Text(stringResource(S.string.ref_f_area)) }, singleLine = true)
                OutlinedTextField(note, { note = it }, label = { Text(stringResource(S.string.ref_f_note)) })
                TextButton(enabled = !busy, onClick = { send(true) }) { Text(stringResource(S.string.ref_add_another)) }
            }
        },
        confirmButton = { TextButton(enabled = !busy, onClick = { send(false) }) { Text(stringResource(S.string.ref_add_to_inbox)) } },
        dismissButton = { TextButton(onClick = { onDismiss(added) }) { Text(stringResource(S.string.common_close)) } }
    )
}

// ---------------------------------------------------------------------------
// The referrer page (§6.2 13.3, reduced)
// ---------------------------------------------------------------------------

@Composable
fun ReferrerScreen(
    repo: LeadRepository,
    id: String,
    thankLead: String?,
    lookups: Lookups,
    zone: ZoneId,
    onOpenLead: (String) -> Unit,
    referBase: String? = null,
    onBack: () -> Unit
) {
    var data by remember { mutableStateOf<ReferrerPage?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var editing by remember { mutableStateOf(false) }
    var addingReferral by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf(false) }
    var paying by remember { mutableStateOf<RewardItem?>(null) }
    var sharing by remember { mutableStateOf(false) }
    var note by remember { mutableStateOf("") }
    var thanked by remember { mutableStateOf(thankLead == null) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val bangla = LocalConfiguration.current.locales[0].language == "bn"
    BackHandler(onBack = onBack)
    LaunchedEffect(reload) { repo.referrer(id).onSuccess { data = it }.onFailure { error = it.message } }
    fun act(block: suspend () -> Result<*>) {
        error = null
        scope.launch { block().onSuccess { reload++ }.onFailure { error = it.message } }
    }
    fun thank(leadId: String) {
        scope.launch {
            repo.referrerThanks(id, leadId, false).onSuccess { t ->
                val opened = openLeadWhatsApp(context, t.phone, null, t.message)
                if (opened.opened) act { repo.referrerThanks(id, leadId, true) } else error = opened.message
            }.onFailure { error = it.message }
        }
    }
    // opened from the "Admitted by referral" notice: go straight to thanks
    LaunchedEffect(data, thankLead) {
        val d = data
        if (!thanked && d != null && thankLead != null && d.toThank.any { it.id == thankLead }) {
            thanked = true
            thank(thankLead)
        }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        val d = data
        AtTopBar(d?.name ?: stringResource(S.string.ref_title), onBack = onBack) {
            if (d?.canManage == true &&
                !d.deleted
            ) {
                IconAction(AtIcons.Pencil, stringResource(S.string.ref_edit), onClick = { editing = true })
            }
        }
        if (d == null) {
            error?.let { Banner(it, c.danger, Modifier.padding(16.dp), icon = AtIcons.TriangleAlert) }
                ?: Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Column
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            if (d.deleted) Banner(stringResource(S.string.ref_deleted), c.warn, icon = AtIcons.Trash2)
            AtCard(Modifier.fillMaxWidth()) {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(
                        listOfNotNull(d.phone ?: stringResource(S.string.ref_no_number), d.whatsapp?.let { "WA $it" }).joinToString(" · "),
                        style = At.type.body,
                        color = c.text
                    )
                    Text(
                        listOfNotNull(
                            d.courseLabel(bangla) ?: stringResource(S.string.ref_no_course),
                            d.session,
                            d.passingYear?.let { stringResource(S.string.ref_passed_x, it.toString()) }
                        ).joinToString(" · "),
                        style = At.type.bodySmall,
                        color = c.textMuted
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        d.phone?.let { p ->
                            OutlinedButton(onClick = {
                                dial(context, p)
                            }, modifier = Modifier.weight(1f)) { Text(stringResource(S.string.ref_call)) }
                        }
                        (d.whatsapp ?: d.phone)?.let { p ->
                            OutlinedButton(onClick = {
                                openLeadWhatsApp(context, p, null, null).message?.let { error = it }
                            }, modifier = Modifier.weight(1f)) { Text("WhatsApp") }
                        }
                    }
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                StatTile(d.counts.referrals.toString(), stringResource(S.string.ref_n_referrals), Modifier.weight(1f))
                StatTile(d.counts.leads.toString(), stringResource(S.string.ref_n_leads), Modifier.weight(1f))
                StatTile(d.counts.admitted.toString(), stringResource(S.string.ref_n_admitted), Modifier.weight(1f))
                d.counts.rewardDue?.let { StatTile(taka(it.toDouble()), stringResource(S.string.ref_tile_due), Modifier.weight(1f)) }
            }
            if (!d.deleted) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Button(onClick = {
                        addingReferral = true
                    }, modifier = Modifier.weight(1f)) { Text(stringResource(S.string.ref_add_referral)) }
                    OutlinedButton(onClick = {
                        sharing = true
                    }, modifier = Modifier.weight(1f)) { Text(stringResource(S.string.ref_share_link)) }
                }
            }
            if (d.toThank.isNotEmpty()) {
                CapText(stringResource(S.string.ref_say_thanks))
                d.toThank.forEach { l ->
                    ListLine(l.name, (if (bangla && !l.courseBn.isNullOrBlank()) l.courseBn else l.course), trailing = {
                        TextButton(onClick = { thank(l.id) }) { Text(stringResource(S.string.ref_thank)) }
                    })
                }
            }
            CapText(stringResource(S.string.ref_add_note))
            OutlinedTextField(note, {
                note = it
            }, modifier = Modifier.fillMaxWidth(), placeholder = { Text(stringResource(S.string.ref_note_hint)) })
            if (note.isNotBlank()) {
                Button(onClick = {
                    val body = note
                    note = ""
                    act { repo.referrerNote(id, body) }
                }) { Text(stringResource(S.string.common_save)) }
            }
            CapText(stringResource(S.string.ref_details))
            AtCard(Modifier.fillMaxWidth()) {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    d.email?.let { DetailLine(stringResource(S.string.ref_f_email), it) }
                    d.studentRef?.let { DetailLine(stringResource(S.string.ref_f_roll), it) }
                    DetailLine(stringResource(S.string.ref_code), d.refCode)
                    d.notes?.let { DetailLine(stringResource(S.string.ref_f_notes), it) }
                    d.lead?.let { l ->
                        ListLine(stringResource(S.string.ref_open_student), l.name, onClick = { onOpenLead(l.id) })
                    }
                }
            }
            if (d.leads.isNotEmpty()) {
                CapText(stringResource(S.string.ref_their_leads))
                d.leads.forEach { l ->
                    ListLine(
                        l.name,
                        listOfNotNull(
                            if (bangla && !l.courseBn.isNullOrBlank()) l.courseBn else l.course,
                            l.admittedAt?.let { stringResource(S.string.ref_admitted_on_x, LeadTime.day(it, zone) ?: "") }
                        ).joinToString(" · "),
                        onClick = if (l.visible) ({ onOpenLead(l.id) }) else null
                    )
                }
            }
            if (d.referrals.isNotEmpty()) {
                CapText(stringResource(S.string.ref_referrals))
                d.referrals.forEach { x ->
                    ListLine(
                        x.name,
                        listOfNotNull(x.phone, if (bangla && !x.courseBn.isNullOrBlank()) x.courseBn else x.course).joinToString(" · ")
                    ) { StatusPill(x.status, x.rejectReason) }
                }
            }
            d.rewards?.takeIf { it.isNotEmpty() }?.let { rewards ->
                CapText(stringResource(S.string.ref_rewards))
                rewards.forEach { w ->
                    RewardLine(w, zone, bangla, onPay = { paying = w }, onUndo = { act { repo.rewardSet(w.id, "due") } })
                }
            }
            if (d.history.isNotEmpty()) {
                CapText(stringResource(S.string.ref_history))
                d.history.forEach { e ->
                    ListLine(
                        eventLabel(e.kind) + (e.body?.let { " · $it" } ?: ""),
                        listOfNotNull(e.by, LeadTime.dayTime(e.at, zone)).joinToString(" · ")
                    )
                }
            }
            if (d.canManage) {
                if (d.deleted) {
                    OutlinedButton(onClick = {
                        act { repo.referrerDelete(listOf(id), restore = true) }
                    }, modifier = Modifier.fillMaxWidth()) {
                        Text(stringResource(S.string.ref_restore))
                    }
                } else {
                    TextButton(onClick = { deleting = true }) { Text(stringResource(S.string.ref_delete), color = c.danger.fg) }
                }
            }
        }
    }
    val d = data ?: return
    if (editing) {
        ReferrerEditDialog(d, lookups, onDismiss = { editing = false }) { body, done ->
            scope.launch {
                repo.referrerSave(id, body).onSuccess {
                    editing = false
                    reload++
                }.onFailure { done(it.message) }
            }
        }
    }
    if (sharing) {
        ShareReferLinkDialog(repo, d, lookups, referBase, onDismiss = { sharing = false })
    }
    if (addingReferral) {
        AddReferralDialog(repo, id, lookups) { added ->
            addingReferral = false
            if (added) reload++
        }
    }
    if (deleting) {
        AlertDialog(
            onDismissRequest = { deleting = false },
            title = { Text(stringResource(S.string.ref_delete_q, d.name)) },
            text = { Text(stringResource(S.string.ref_delete_body)) },
            confirmButton = {
                TextButton(onClick = {
                    deleting = false
                    act { repo.referrerDelete(listOf(id)) }
                }) { Text(stringResource(S.string.ref_delete), color = At.colors.danger.fg) }
            },
            dismissButton = { TextButton(onClick = { deleting = false }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
    paying?.let { w ->
        PayRewardDialog(w, onDismiss = { paying = null }) { method, payNote ->
            paying = null
            act { repo.rewardSet(w.id, "paid", method, payNote) }
        }
    }
}

@Composable
private fun DetailLine(label: String, value: String) {
    Row {
        Text(label, style = At.type.bodySmall, color = At.colors.textMuted, modifier = Modifier.weight(0.4f))
        Text(value, style = At.type.body, color = At.colors.text, modifier = Modifier.weight(0.6f))
    }
}

@Composable
private fun StatusPill(status: String, reason: String?) {
    val c = At.colors
    when (status) {
        "imported" -> Pill(stringResource(S.string.ref_st_imported), c.ok)
        "credited" -> Pill(stringResource(S.string.ref_st_credited), c.teal)
        "rejected" -> Pill(stringResource(S.string.ref_st_rejected) + (reason?.let { " ($it)" } ?: ""), c.danger)
        else -> Pill(stringResource(S.string.ref_st_new), c.info)
    }
}

@Composable
private fun eventLabel(kind: String): String = stringResource(
    when (kind) {
        "note" -> S.string.ref_ev_note
        "created" -> S.string.ref_ev_created
        "edited" -> S.string.ref_ev_edited
        "referral" -> S.string.ref_ev_referral
        "referral_imported" -> S.string.ref_ev_imported
        "referral_credited" -> S.string.ref_ev_credited
        "referral_rejected" -> S.string.ref_ev_rejected
        "admitted" -> S.string.ref_ev_admitted
        "reward" -> S.string.ref_ev_reward
        "thanked" -> S.string.ref_ev_thanked
        "deleted" -> S.string.ref_ev_deleted
        "restored" -> S.string.ref_ev_restored
        else -> S.string.ref_ev_merged
    }
)

@Composable
private fun RewardLine(w: RewardItem, zone: ZoneId, bangla: Boolean, onPay: () -> Unit, onUndo: () -> Unit) {
    val c = At.colors
    val what = if (w.kind == "bonus") {
        stringResource(S.string.ref_bonus_x, w.tierAt ?: 0)
    } else {
        listOfNotNull(w.lead, if (bangla && !w.courseBn.isNullOrBlank()) w.courseBn else w.course).joinToString(" · ")
    }
    val status = when (w.status) {
        "paid" -> stringResource(S.string.ref_paid_x, LeadTime.day(w.paidAt, zone) ?: "", rewardMethod(w.method))
        "cancelled" -> stringResource(S.string.ref_cancelled) + (w.note?.let { " · $it" } ?: "")
        else -> stringResource(S.string.ref_due_since_x, LeadTime.day(w.createdAt, zone) ?: "")
    }
    ListLine(taka(w.amount.toDouble()) + " · " + what, status, subColor = if (w.flagged != null) c.danger.fg else c.textMuted) {
        when (w.status) {
            "due" -> TextButton(onClick = onPay) { Text(stringResource(S.string.ref_mark_paid)) }
            "paid" -> TextButton(onClick = onUndo) { Text(stringResource(S.string.ref_back_due)) }
            else -> {}
        }
    }
    if (w.flagged != null) Text(stringResource(S.string.ref_paid_cancelled), style = At.type.bodySmall, color = c.danger.fg)
}

@Composable
private fun rewardMethod(m: String?): String = stringResource(
    when (m) {
        "cash" -> S.string.ref_m_cash
        "bkash" -> S.string.ref_m_bkash
        "nagad" -> S.string.ref_m_nagad
        "bank" -> S.string.ref_m_bank
        "fee_credit" -> S.string.ref_m_fee_credit
        else -> S.string.ref_m_other
    }
)

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun PayRewardDialog(w: RewardItem, onDismiss: () -> Unit, onPay: (String, String) -> Unit) {
    var method by remember { mutableStateOf("cash") }
    var note by remember { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(S.string.ref_mark_paid) + " · " + taka(w.amount.toDouble())) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf("cash", "bkash", "nagad", "bank", "fee_credit", "other").forEach { m ->
                        FilterChip(selected = method == m, onClick = { method = m }, label = { Text(rewardMethod(m)) })
                    }
                }
                OutlinedTextField(note, { note = it }, label = { Text(stringResource(S.string.ref_pay_ref)) }, singleLine = true)
            }
        },
        confirmButton = { TextButton(onClick = { onPay(method, note.trim()) }) { Text(stringResource(S.string.ref_mark_paid)) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) } }
    )
}

// ---------------------------------------------------------------------------
// The referral inbox (§6.2 13.8)
// ---------------------------------------------------------------------------

@Composable
fun ReferralInboxScreen(
    repo: LeadRepository,
    lookups: Lookups,
    zone: ZoneId,
    onOpenLead: (String) -> Unit,
    onOpenReferrer: (String) -> Unit,
    onBack: () -> Unit
) {
    var tab by remember { mutableStateOf("new") }
    var data by remember { mutableStateOf<ReferralInbox?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var importing by remember { mutableStateOf<InboxRow?>(null) }
    var rejecting by remember { mutableStateOf<InboxRow?>(null) }
    var replacing by remember { mutableStateOf<Pair<InboxRow, String>?>(null) }
    var undo by remember { mutableStateOf<InboxRow?>(null) }
    var people by remember { mutableStateOf<List<HandoverPerson>>(emptyList()) }
    val scope = rememberCoroutineScope()
    val bangla = LocalConfiguration.current.locales[0].language == "bn"
    BackHandler(onBack = onBack)
    LaunchedEffect(tab, reload) { repo.referralInbox(tab).onSuccess { data = it }.onFailure { error = it.message } }
    LaunchedEffect(Unit) { repo.handoverPeople().onSuccess { people = it } }
    LaunchedEffect(undo) {
        if (undo != null) {
            delay(10_000)
            undo = null
        }
    }
    fun act(block: suspend () -> Result<*>) {
        error = null
        scope.launch { block().onSuccess { reload++ }.onFailure { error = it.message } }
    }
    fun credit(x: InboxRow, replace: Boolean) {
        error = null
        scope.launch {
            repo.referralCredit(x.id, replace).onSuccess { r ->
                if (r.confirm) replacing = x to (r.current ?: "—") else reload++
            }.onFailure { error = it.message }
        }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.ref_inbox_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            val d = data
            Segmented(
                listOf(
                    "new" to stringResource(S.string.ref_tab_new) + (d?.new?.let { " · $it" } ?: ""),
                    "handled" to stringResource(S.string.ref_tab_handled) + (d?.handled?.let { " · $it" } ?: "")
                ),
                tab,
                { tab = it }
            )
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            undo?.let { u ->
                Banner(
                    stringResource(S.string.ref_rejected_x, u.name),
                    c.info,
                    icon = AtIcons.Undo2,
                    action = stringResource(S.string.ref_undo),
                    onAction = {
                        undo = null
                        act { repo.referralReject(u.id, null, undo = true) }
                    }
                )
            }
            if (d == null) {
                Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            } else if (d.rows.isEmpty()) {
                EmptyState(
                    stringResource(
                        if (tab ==
                            "new"
                        ) {
                            S.string.ref_inbox_empty
                        } else {
                            S.string.ref_inbox_empty_handled
                        }
                    ),
                    icon = AtIcons.Inbox
                )
            }
            d?.rows?.forEach { x ->
                AtCard(Modifier.fillMaxWidth()) {
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(x.name + " · " + x.phone, style = At.type.name, color = c.text, modifier = Modifier.weight(1f))
                            StatusPill(x.status, x.rejectReason)
                        }
                        Text(
                            listOfNotNull(
                                if (bangla && !x.courseBn.isNullOrBlank()) x.courseBn else x.course,
                                x.area,
                                LeadTime.dayTime(x.createdAt, zone)
                            ).joinToString(" · "),
                            style = At.type.bodySmall,
                            color = c.textMuted
                        )
                        Text(
                            when (x.channel) {
                                "referrer_link" -> stringResource(S.string.ref_ch_link) +
                                    (if (x.linkCourses.isNotEmpty()) " (" + x.linkCourses.joinToString() + ")" else "")
                                "prospect_link" -> stringResource(S.string.ref_ch_prospect)
                                else -> stringResource(S.string.ref_ch_staff, x.by ?: "—")
                            },
                            style = At.type.bodySmall,
                            color = c.textBody
                        )
                        ListLine(stringResource(S.string.ref_from_x, x.referrer), null, onClick = { onOpenReferrer(x.referrerId) })
                        x.note?.let { Text(it, style = At.type.bodySmall, color = c.textBody) }
                        x.existing?.let { h ->
                            Banner(
                                if (h.name != null) {
                                    stringResource(S.string.ref_already_lead_x, h.name!!, h.assignee ?: "—")
                                } else {
                                    stringResource(S.string.ref_already_lead_hidden)
                                },
                                c.warn,
                                icon = AtIcons.Info,
                                onClick = h.id?.let { lid -> { onOpenLead(lid) } }
                            )
                        }
                        x.handledBy?.let {
                            Text(
                                stringResource(S.string.ref_handled_by_x, it, LeadTime.dayTime(x.handledAt, zone) ?: ""),
                                style = At.type.bodySmall,
                                color = c.textMuted
                            )
                        }
                        x.leadId?.let { lid -> TextButton(onClick = { onOpenLead(lid) }) { Text(stringResource(S.string.ref_open_lead)) } }
                        if (d.canManage && x.status == "new") {
                            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                if (x.existing == null) {
                                    Button(onClick = {
                                        importing = x
                                    }, modifier = Modifier.weight(1f)) { Text(stringResource(S.string.ref_import_lead)) }
                                } else {
                                    Button(onClick = {
                                        credit(x, false)
                                    }, modifier = Modifier.weight(1f)) { Text(stringResource(S.string.ref_give_credit)) }
                                }
                                OutlinedButton(onClick = {
                                    rejecting = x
                                }, modifier = Modifier.weight(1f)) { Text(stringResource(S.string.ref_reject)) }
                            }
                        }
                    }
                }
            }
        }
    }
    importing?.let { x ->
        ImportReferralDialog(x, lookups, people, bangla, onDismiss = { importing = null }) { courses, to ->
            importing = null
            act { repo.referralImport(x.id, courses, to) }
        }
    }
    rejecting?.let { x ->
        AlertDialog(
            onDismissRequest = { rejecting = null },
            title = { Text(stringResource(S.string.ref_reject_q, x.name)) },
            text = {
                Column {
                    listOf(S.string.ref_rj_wrong, S.string.ref_rj_not_interested, S.string.ref_reject).forEach { r ->
                        val label = stringResource(r)
                        ListLine(label, null, onClick = {
                            rejecting = null
                            error = null
                            scope.launch {
                                repo.referralReject(x.id, label).onSuccess {
                                    undo = x
                                    reload++
                                }.onFailure { error = it.message }
                            }
                        })
                    }
                }
            },
            confirmButton = { TextButton(onClick = { rejecting = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
    replacing?.let { (x, current) ->
        AlertDialog(
            onDismissRequest = { replacing = null },
            title = { Text(stringResource(S.string.ref_replace_q)) },
            text = { Text(stringResource(S.string.ref_replace_body, current, x.referrer)) },
            confirmButton = {
                TextButton(onClick = {
                    replacing = null
                    credit(x, true)
                }) { Text(stringResource(S.string.ref_give_credit)) }
            },
            dismissButton = { TextButton(onClick = { replacing = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ImportReferralDialog(
    x: InboxRow,
    lookups: Lookups,
    people: List<HandoverPerson>,
    bangla: Boolean,
    onDismiss: () -> Unit,
    onImport: (List<String>, String?) -> Unit
) {
    val courses = remember { mutableStateListOf<String>().apply { x.courseId?.let { add(it) } } }
    var to by remember { mutableStateOf<String?>(null) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(S.string.ref_import_lead) + " · " + x.name) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                CapText(stringResource(S.string.ref_courses_req))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    lookups.courses.filter { it.isActive }.forEach { co ->
                        FilterChip(
                            selected = co.id in courses,
                            onClick = { if (co.id in courses) courses.remove(co.id) else courses.add(co.id) },
                            label = { Text(courseName(co, bangla)) }
                        )
                    }
                }
                CapText(stringResource(S.string.ref_give_to))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    FilterChip(selected = to == null, onClick = { to = null }, label = { Text(stringResource(S.string.ref_by_rules)) })
                    people.forEach { p ->
                        FilterChip(selected = to == p.userId, onClick = { to = p.userId }, label = { Text(p.name) })
                    }
                }
            }
        },
        confirmButton = {
            TextButton(enabled = courses.isNotEmpty(), onClick = { onImport(courses.toList(), to) }) {
                Text(stringResource(S.string.ref_import_lead))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) } }
    )
}
