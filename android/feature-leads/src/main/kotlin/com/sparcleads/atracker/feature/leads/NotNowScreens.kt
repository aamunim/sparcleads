package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.Competitor
import com.sparcleads.atracker.core.model.LookupItem
import com.sparcleads.atracker.core.model.NotNowBy
import com.sparcleads.atracker.core.model.NotNowCount
import com.sparcleads.atracker.core.model.NotNowLead
import com.sparcleads.atracker.core.model.NotNowReport
import com.sparcleads.atracker.core.model.SettingsList
import com.sparcleads.atracker.core.model.notNowTree
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Avatar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BarRow
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.LinkText
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.SectionCard
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.core.ui.TextButton
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

private val GROUPS = listOf("fee", "distance", "course", "competitor", "timing", "contact", "not_interested", "other")

private fun groupLabel(key: String?): Int = when (key) {
    "fee" -> S.string.nn_g_fee
    "distance" -> S.string.nn_g_distance
    "course" -> S.string.nn_g_course
    "competitor" -> S.string.nn_g_competitor
    "timing" -> S.string.nn_g_timing
    "contact" -> S.string.nn_g_contact
    "not_interested" -> S.string.nn_g_not_interested
    else -> S.string.nn_g_other
}

/** The periods of the report, as (from, to) in the institution's zone. */
internal fun notNowPeriod(key: String, today: LocalDate): Pair<LocalDate, LocalDate> = when (key) {
    "last_month" -> today.withDayOfMonth(1).minusMonths(1).let { it to it.plusMonths(1).minusDays(1) }
    "90_days" -> today.minusDays(89) to today
    "this_year" -> today.withDayOfYear(1) to today
    else -> today.withDayOfMonth(1) to today
}

@Composable
private fun countName(c: NotNowCount) = localName(c.name, c.nameBn)

/** Reports → Not Now reasons (§2.59.4 1): reasons and sub-reasons, one breakdown, competitors, drill-down. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun NotNowReportScreen(
    repo: LeadRepository,
    zone: ZoneId,
    canConfigure: Boolean,
    onOpen: (String) -> Unit,
    onSettings: () -> Unit,
    onBack: () -> Unit
) {
    var period by rememberSaveable { mutableStateOf("this_month") }
    var by by rememberSaveable { mutableStateOf("source") }
    var report by remember { mutableStateOf<NotNowReport?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var drill by remember { mutableStateOf<Pair<String, suspend () -> Result<List<NotNowLead>>>?>(null) }
    BackHandler(onBack = onBack)
    val (from, to) = notNowPeriod(period, LocalDate.now(zone))
    LaunchedEffect(period, by) {
        report = null
        error = null
        repo.notNowReport(from.toString(), to.toString(), by).onSuccess { report = it }.onFailure { error = it.message }
    }
    drill?.let { (title, load) ->
        DrillDialog(title, load, onOpen = {
            drill = null
            onOpen(it)
        }, onDismiss = { drill = null })
    }

    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.nn_report_title), onBack = onBack) {
            if (canConfigure) IconAction(AtIcons.Settings, stringResource(S.string.nn_settings), onSettings)
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                listOf(
                    "this_month" to S.string.nn_this_month,
                    "last_month" to S.string.nn_last_month,
                    "90_days" to S.string.nn_90_days,
                    "this_year" to S.string.nn_this_year
                ).forEach { (k, label) -> FilterPill(stringResource(label), selected = period == k, onClick = { period = k }) }
            }
            error?.let {
                Banner(stringResource(S.string.nn_error), c.danger, icon = AtIcons.TriangleAlert)
                return@Column
            }
            val r = report
            if (r == null) {
                Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                return@Column
            }
            if (r.total == 0) {
                EmptyState(stringResource(S.string.nn_empty), icon = AtIcons.ListFilter)
                return@Column
            }
            Text(stringResource(S.string.nn_total, r.total, r.avgDays ?: 0), style = At.type.name, color = c.text)
            SectionCard(stringResource(S.string.nn_report_title)) {
                r.reasons.forEach { rc ->
                    val label = countName(rc)
                    Bar(label, rc.count, r.total, c.warn.strong, onClick = {
                        drill = label to { repo.notNowLeads(from.toString(), to.toString(), reasonId = rc.id) }
                    })
                    rc.subs.forEach { sub ->
                        val subLabel = countName(sub)
                        Bar("› $subLabel", sub.count, r.total, c.warn.strong.copy(alpha = 0.55f), indent = true, onClick = {
                            drill = subLabel to { repo.notNowLeads(from.toString(), to.toString(), reasonId = sub.id) }
                        })
                    }
                }
            }
            if (r.competitors.isNotEmpty()) {
                SectionCard(stringResource(S.string.nn_competitors)) {
                    r.competitors.forEach { comp ->
                        Bar(comp.name + if (comp.typed) " ✎" else "", comp.count, r.total, c.danger.strong, onClick = {
                            comp.id?.let { id ->
                                drill =
                                    comp.name to { repo.notNowLeads(from.toString(), to.toString(), competitorId = id) }
                            }
                        })
                    }
                }
            }
            CapText(stringResource(S.string.nn_by))
            Segmented(
                listOf(
                    "source" to stringResource(S.string.nn_by_source),
                    "counsellor" to stringResource(S.string.nn_by_counsellor),
                    "course" to stringResource(S.string.nn_by_course),
                    "month" to stringResource(S.string.nn_by_month)
                ),
                selected = by,
                onSelect = { by = it }
            )
            if (r.by.isNotEmpty()) {
                RowGroup(
                    rows = r.by.map<NotNowBy, @Composable () -> Unit> { b ->
                        {
                            ListLine(
                                title = b.label,
                                sub = b.topReason?.let { stringResource(S.string.nn_top_reason, it) },
                                onClick = { drill = b.label to { repo.notNowLeads(from.toString(), to.toString(), by = by, key = b.key) } }
                            ) {
                                Text("${b.count}", style = At.type.name, color = c.text)
                                Icon(AtIcons.ChevronRight, contentDescription = null, tint = c.textFaint, modifier = Modifier.size(18.dp))
                            }
                        }
                    }
                )
            }
        }
    }
}

@Composable
private fun Bar(label: String, count: Int, total: Int, color: Color, indent: Boolean = false, onClick: () -> Unit) {
    val share = if (total == 0) 0f else count.toFloat() / total
    BarRow(
        label,
        "$count · ${(share * 100).toInt()}%",
        share.coerceIn(0.01f, 1f),
        color,
        Modifier.clickable(onClick = onClick).padding(start = if (indent) 14.dp else 0.dp, top = 4.dp, bottom = 4.dp)
    )
}

@Composable
private fun DrillDialog(title: String, load: suspend () -> Result<List<NotNowLead>>, onOpen: (String) -> Unit, onDismiss: () -> Unit) {
    var rows by remember { mutableStateOf<List<NotNowLead>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(title) { load().onSuccess { rows = it }.onFailure { error = it.message } }
    AtSheet(
        title = title,
        onDismiss = onDismiss,
        buttons = { Button(onClick = onDismiss) { Text(stringResource(S.string.common_ok)) } }
    ) {
        error?.let { Banner(it, At.colors.danger, icon = AtIcons.TriangleAlert) }
        val list = rows
        if (list == null && error == null) {
            Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
        }
        if (!list.isNullOrEmpty()) {
            RowGroup(
                rows = list.map<NotNowLead, @Composable () -> Unit> { l ->
                    {
                        ListLine(
                            title = l.name,
                            sub = listOfNotNull(localName(l.reason, l.reasonBn), l.subReason, l.competitor, l.assigned).joinToString(" · "),
                            leading = { Avatar(l.name, size = 36.dp, letters = 2) },
                            onClick = { onOpen(l.id) }
                        )
                    }
                }
            )
        }
        if (list != null && list.size >= 100) {
            Text(stringResource(S.string.nn_first_100), style = At.type.bodySmall, color = At.colors.textMuted)
        }
    }
}

/** Settings → Not Now reasons and Competitors (§2.59 A, B). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun NotNowSettingsScreen(repo: LeadRepository, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var reasons by remember { mutableStateOf<List<LookupItem>?>(null) }
    var competitors by remember { mutableStateOf<List<Competitor>>(emptyList()) }
    var cfg by remember { mutableStateOf<JsonObject?>(null) }
    var cfgVersion by remember { mutableIntStateOf(0) }
    var editing by remember { mutableStateOf<Pair<LookupItem?, String?>?>(null) } // (reason, parent id)
    var editingCompetitor by remember { mutableStateOf<Competitor?>(null) }
    var addingCompetitor by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    BackHandler(onBack = onBack)
    LaunchedEffect(reload) {
        repo.lookups().onSuccess { reasons = it.lostReasons }.onFailure { error = it.message }
        repo.competitors().onSuccess { competitors = it }
        repo.settings().onSuccess { all ->
            all["not_now"]?.let { (v, ver) ->
                cfg = v
                cfgVersion = ver
            }
        }
    }
    fun flag(key: String, default: Boolean) = (cfg?.get(key) as? JsonPrimitive)?.booleanOrNull ?: default
    fun setFlag(key: String, value: Boolean) {
        val next = JsonObject((cfg ?: JsonObject(emptyMap())) + (key to JsonPrimitive(value)))
        scope.launch {
            repo.setSetting("not_now", next, cfgVersion).onSuccess { reload++ }.onFailure { error = it.message }
        }
    }

    editing?.let { (item, parent) ->
        ReasonEditor(
            item,
            parent,
            onDismiss = { editing = null },
            onSave = { row ->
                repo.saveItem(SettingsList.LOST_REASONS, item?.id, row).map { }.also { r ->
                    r.onSuccess {
                        editing = null
                        reload++
                    }
                }
            },
            onDelete = item?.let { i ->
                {
                    repo.deleteItem(SettingsList.LOST_REASONS, i.id).also { r ->
                        r.onSuccess {
                            editing = null
                            reload++
                        }
                    }
                }
            }
        )
    }
    if (addingCompetitor || editingCompetitor != null) {
        CompetitorEditor(editingCompetitor, competitors, onDismiss = {
            addingCompetitor = false
            editingCompetitor = null
        }, onSave = { row ->
            repo.competitorSave(editingCompetitor?.id, row).map { }.also { r ->
                r.onSuccess {
                    addingCompetitor = false
                    editingCompetitor = null
                    reload++
                }
            }
        }, onMerge = { into ->
            val from = editingCompetitor?.id
            if (from == null) {
                Result.success(Unit)
            } else {
                repo.competitorMerge(from, into).map { }.also { r ->
                    r.onSuccess {
                        editingCompetitor = null
                        reload++
                    }
                }
            }
        })
    }

    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.nn_settings), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            RowGroup(
                rows = listOf<@Composable () -> Unit>(
                    {
                        ListLine(stringResource(S.string.nn_sub_required), null) {
                            Switch(checked = flag("sub_reason_required", false), onCheckedChange = { setFlag("sub_reason_required", it) })
                        }
                    },
                    {
                        ListLine(stringResource(S.string.nn_competitor_required), null) {
                            Switch(checked = flag("competitor_required", true), onCheckedChange = { setFlag("competitor_required", it) })
                        }
                    }
                )
            )
            Row(verticalAlignment = Alignment.CenterVertically) {
                CapText(stringResource(S.string.nn_reasons), Modifier.weight(1f))
                LinkText(stringResource(S.string.nn_add_reason), onClick = { editing = null to null }, underline = false)
            }
            val all = reasons
            if (all == null) {
                Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            } else {
                // inactive rows too, dimmed
                val mains = all.filter { it.parentId == null }.sortedBy { it.sortOrder }
                if (notNowTree(
                        all
                    ).isEmpty()
                ) {
                    Text(stringResource(S.string.lost_no_reasons), style = At.type.bodySmall, color = c.textMuted)
                }
                mains.forEach { r ->
                    RowGroup(
                        rows = buildList<@Composable () -> Unit> {
                            add { ReasonRow(r, sub = false, onClick = { editing = r to null }) }
                            all.filter { it.parentId == r.id }.sortedBy { it.sortOrder }.forEach { s ->
                                add { ReasonRow(s, sub = true, onClick = { editing = s to r.id }) }
                            }
                            add {
                                LinkText(
                                    stringResource(S.string.nn_add_sub),
                                    onClick = { editing = null to r.id },
                                    modifier = Modifier.padding(start = 38.dp, top = 10.dp, bottom = 10.dp),
                                    underline = false
                                )
                            }
                        }
                    )
                }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                CapText(stringResource(S.string.nn_competitors), Modifier.weight(1f))
                LinkText(stringResource(S.string.nn_add_competitor), onClick = { addingCompetitor = true }, underline = false)
            }
            if (competitors.isEmpty()) {
                Text(stringResource(S.string.nn_no_competitors), style = At.type.bodySmall, color = c.textMuted)
            } else {
                RowGroup(
                    rows = competitors.map<Competitor, @Composable () -> Unit> { comp ->
                        {
                            ListLine(
                                title = comp.name,
                                sub = listOfNotNull(stringResource(kindLabel(comp.kind)), comp.area).joinToString(" · "),
                                onClick = { editingCompetitor = comp }
                            ) {
                                if (!comp.isActive) Pill(stringResource(S.string.cal_off), c.neutral)
                                Icon(AtIcons.ChevronRight, contentDescription = null, tint = c.textFaint, modifier = Modifier.size(18.dp))
                            }
                        }
                    }
                )
            }
            Text(stringResource(S.string.nn_typed_hint), style = At.type.bodySmall, color = c.textMuted)
        }
    }
}

private fun kindLabel(kind: String): Int = when (kind) {
    "school" -> S.string.nn_k_school
    "college" -> S.string.nn_k_college
    "coaching" -> S.string.nn_k_coaching
    "university" -> S.string.nn_k_university
    else -> S.string.nn_k_other
}

@Composable
private fun ReasonRow(r: LookupItem, sub: Boolean, onClick: () -> Unit) {
    val c = At.colors
    val bits = buildList {
        if (!sub) add(stringResource(groupLabel(r.groupKey)))
        if (r.asksCompetitor) add(stringResource(S.string.nn_asks_competitor))
        if (r.noteRequired) add(stringResource(S.string.nn_note_required))
    }
    ListLine(
        title = r.displayName(),
        sub = bits.joinToString(" · ").ifEmpty { null },
        modifier = Modifier.padding(start = if (sub) 24.dp else 0.dp),
        onClick = onClick
    ) {
        if (!r.isActive) Pill(stringResource(S.string.cal_off), c.neutral)
        Icon(AtIcons.ChevronRight, contentDescription = null, tint = c.textFaint, modifier = Modifier.size(18.dp))
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ReasonEditor(
    item: LookupItem?,
    parentId: String?,
    onDismiss: () -> Unit,
    onSave: suspend (JsonObject) -> Result<Unit>,
    onDelete: (suspend () -> Result<Unit>)?
) {
    val scope = rememberCoroutineScope()
    val sub = parentId != null
    var name by remember { mutableStateOf(item?.name.orEmpty()) }
    var nameBn by remember { mutableStateOf(item?.nameBn.orEmpty()) }
    var group by remember { mutableStateOf(item?.groupKey ?: "other") }
    var asks by remember { mutableStateOf(item?.asksCompetitor ?: false) }
    var note by remember { mutableStateOf(item?.noteRequired ?: false) }
    var revive by remember { mutableStateOf(item?.suggestReviveMonths) }
    var active by remember { mutableStateOf(item?.isActive ?: true) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    fun go(call: suspend () -> Result<Unit>) {
        busy = true
        error = null
        scope.launch {
            call().onFailure { error = it.message }
            busy = false
        }
    }
    AtSheet(
        title = stringResource(if (sub) S.string.nn_sub_title else S.string.nn_reason_title),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy && (name.isNotBlank() || nameBn.isNotBlank()), onClick = {
                val row = buildJsonObject {
                    put("name", name.trim().ifEmpty { nameBn.trim() })
                    put("name_bn", nameBn.trim().ifEmpty { null })
                    put("note_required", note)
                    put("is_active", active)
                    if (sub) {
                        if (item == null) put("parent_id", parentId)
                    } else {
                        put("group_key", group)
                        put("asks_competitor", asks)
                        put("suggest_revive_months", revive?.let { JsonPrimitive(it) } ?: JsonNull)
                    }
                }
                go { onSave(row) }
            }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        OutlinedTextField(name, {
            name = it.take(60)
        }, label = { Text(stringResource(S.string.nn_name_en)) }, singleLine = true, modifier = Modifier.fillMaxWidth())
        OutlinedTextField(
            nameBn,
            {
                nameBn = it.take(60)
            },
            label = { Text(stringResource(S.string.nn_name_bn)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        if (!sub) {
            CapText(stringResource(S.string.nn_group))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                GROUPS.forEach { g ->
                    FilterChip(selected = group == g, onClick = { group = g }, label = { Text(stringResource(groupLabel(g))) })
                }
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(S.string.nn_asks_competitor), modifier = Modifier.weight(1f))
                Switch(checked = asks, onCheckedChange = { asks = it })
            }
            CapText(stringResource(S.string.nn_suggest))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                FilterChip(selected = revive == null, onClick = {
                    revive = null
                }, label = { Text(stringResource(S.string.lost_no)) })
                listOf(1 to S.string.lost_1m, 3 to S.string.lost_3m, 6 to S.string.lost_6m).forEach { (m, label) ->
                    FilterChip(selected = revive == m, onClick = { revive = m }, label = { Text(stringResource(label)) })
                }
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(stringResource(S.string.nn_note_required), modifier = Modifier.weight(1f))
            Switch(checked = note, onCheckedChange = { note = it })
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(stringResource(S.string.cal_active), modifier = Modifier.weight(1f))
            Switch(checked = active, onCheckedChange = { active = it })
        }
        if (onDelete != null) {
            TextButton(enabled = !busy, onClick = { go(onDelete) }) { Text(stringResource(S.string.cal_delete)) }
        }
        error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun CompetitorEditor(
    item: Competitor?,
    all: List<Competitor>,
    onDismiss: () -> Unit,
    onSave: suspend (JsonObject) -> Result<Unit>,
    onMerge: suspend (String) -> Result<Unit>
) {
    val scope = rememberCoroutineScope()
    var name by remember { mutableStateOf(item?.name.orEmpty()) }
    var kind by remember { mutableStateOf(item?.kind ?: "other") }
    var area by remember { mutableStateOf(item?.area.orEmpty()) }
    var active by remember { mutableStateOf(item?.isActive ?: true) }
    var mergeInto by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    fun go(call: suspend () -> Result<Unit>) {
        busy = true
        error = null
        scope.launch {
            call().onFailure { error = it.message }
            busy = false
        }
    }
    AtSheet(
        title = stringResource(if (item == null) S.string.nn_add_competitor else S.string.nn_competitor_title),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy && name.isNotBlank(), onClick = {
                val row = buildJsonObject {
                    put("name", name.trim())
                    put("kind", kind)
                    put("area", area.trim())
                    put("is_active", active)
                }
                go { onSave(row) }
            }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        OutlinedTextField(name, {
            name = it.take(80)
        }, label = { Text(stringResource(S.string.cal_name)) }, singleLine = true, modifier = Modifier.fillMaxWidth())
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf("school", "college", "coaching", "university", "other").forEach { k ->
                FilterChip(selected = kind == k, onClick = { kind = k }, label = { Text(stringResource(kindLabel(k))) })
            }
        }
        OutlinedTextField(area, {
            area = it.take(80)
        }, label = { Text(stringResource(S.string.nn_area)) }, singleLine = true, modifier = Modifier.fillMaxWidth())
        if (item != null) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(S.string.cal_active), modifier = Modifier.weight(1f))
                Switch(checked = active, onCheckedChange = { active = it })
            }
            val others = all.filter { it.id != item.id }
            if (others.isNotEmpty()) {
                CapText(stringResource(S.string.nn_merge_into))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    others.forEach { o ->
                        FilterChip(selected = mergeInto == o.id, onClick = {
                            mergeInto = if (mergeInto == o.id) null else o.id
                        }, label = { Text(o.name) })
                    }
                }
                mergeInto?.let { target ->
                    TextButton(enabled = !busy, onClick = { go { onMerge(target) } }) { Text(stringResource(S.string.nn_merge)) }
                }
            }
        }
        error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
    }
}
