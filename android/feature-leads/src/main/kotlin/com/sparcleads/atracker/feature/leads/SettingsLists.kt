package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.AdmissionPaper
import com.sparcleads.atracker.core.model.CampaignStat
import com.sparcleads.atracker.core.model.DayRange
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.model.ListItem
import com.sparcleads.atracker.core.model.PipelinePlan
import com.sparcleads.atracker.core.model.SettingsList
import com.sparcleads.atracker.core.model.StageColors
import com.sparcleads.atracker.core.model.StageLeads
import com.sparcleads.atracker.core.model.StageRequirement
import com.sparcleads.atracker.core.model.latinDigits
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.NavRow
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.TextButton
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** Settings → Lists (§2.12): the lists an admin keeps for leads. */
@Composable
fun SettingsListsScreen(repo: LeadRepository, onBack: () -> Unit, start: SettingsList? = null) {
    var open by remember { mutableStateOf(start) }
    BackHandler { if (open != null && start == null) open = null else onBack() }
    open?.let {
        ListEditor(repo, it, onBack = { if (start != null) onBack() else open = null })
        return
    }
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            AtTopBar(stringResource(S.string.settings_lists_title), onBack = onBack)
            RowGroup(
                Modifier.padding(horizontal = AtSpace.screen),
                rows = SettingsList.entries.map<SettingsList, @Composable () -> Unit> { list ->
                    { NavRow(stringResource(listTitle(list)), subtitle = stringResource(listHint(list)), onClick = { open = list }) }
                }
            )
        }
    }
}

@Composable
private fun ListEditor(repo: LeadRepository, list: SettingsList, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var items by remember { mutableStateOf<List<ListItem>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var editing by remember { mutableStateOf<ListItem?>(null) }
    var adding by remember { mutableStateOf(false) }
    var saving by remember { mutableStateOf(false) }
    // campaigns (D240): the sources to pick from and each campaign's leads
    var sources by remember { mutableStateOf<List<ListItem>>(emptyList()) }
    var stats by remember { mutableStateOf<Map<String, CampaignStat>>(emptyMap()) }
    // stages (D303): what a stage can ask for
    var papers by remember { mutableStateOf<List<AdmissionPaper>>(emptyList()) }
    var fields by remember { mutableStateOf<List<FieldDef>>(emptyList()) }

    // stages (D305): which courses use each, its leads, and where they go when it is switched off
    var courses by remember { mutableStateOf<List<ListItem>>(emptyList()) }
    var counts by remember { mutableStateOf<List<StageLeads>>(emptyList()) }
    var course by remember { mutableStateOf<String?>(null) }
    var moving by remember { mutableStateOf<StageMove?>(null) }

    fun reload() {
        scope.launch { repo.listItems(list).onSuccess { items = it }.onFailure { e -> error = e.message } }
        if (list == SettingsList.STAGES) {
            scope.launch { repo.listItems(SettingsList.COURSES).onSuccess { r -> courses = r.filter { it.isActive } } }
            scope.launch { repo.pipelineCounts().onSuccess { counts = it } }
        }
        if (list == SettingsList.CAMPAIGNS) {
            scope.launch { repo.listItems(SettingsList.SOURCES).onSuccess { sources = it } }
            scope.launch { repo.campaignStats().onSuccess { r -> stats = r.associateBy { it.campaignId } } }
        }
    }
    LaunchedEffect(list) {
        reload()
        if (list == SettingsList.STAGES) {
            repo.admissionPapers().onSuccess { r -> papers = r.filter { it.isActive } }
            repo.fieldsList("lead").onSuccess { r -> fields = r.filterNot { it.archived } }
        }
    }

    fun save(id: String?, row: kotlinx.serialization.json.JsonObject, done: () -> Unit) {
        if (saving) return
        saving = true
        scope.launch {
            repo.saveItem(list, id, row)
                .onSuccess {
                    error = null
                    done()
                    reload()
                }
                .onFailure { e -> error = e.message }
            saving = false
        }
    }

    fun finish(result: Result<Unit>) {
        result.onSuccess { error = null }.onFailure { e -> error = e.message }
        reload()
    }

    /** On: the course goes through this stage. Off with leads in it: ask where they go first. */
    fun useForCourse(item: ListItem, courseId: String, on: Boolean) {
        val n = PipelinePlan.leadsIn(counts, item.id, courseId)
        if (!on && n > 0) {
            moving = StageMove(item, n, courseId)
            return
        }
        scope.launch { finish(if (on) repo.useStage(item.id, courseId) else repo.retireStage(item.id, null, courseId)) }
    }

    /** Stages move by swapping sort_order with the neighbour (§2.12.2 ↑/↓). */
    fun move(item: ListItem, up: Boolean) {
        val open = items.orEmpty().filter { it.kind == "open" }.sortedBy { it.sortOrder }
        val i = open.indexOfFirst { it.id == item.id }
        val j = if (up) i - 1 else i + 1
        if (i < 0 || j !in open.indices) return
        val other = open[j]
        scope.launch {
            val a = if (item.sortOrder == other.sortOrder) other.sortOrder + (if (up) -1 else 1) else other.sortOrder
            repo.saveItem(list, item.id, buildJsonObject { put("sort_order", a) })
                .mapCatching { repo.saveItem(list, other.id, buildJsonObject { put("sort_order", item.sortOrder) }).getOrThrow() }
                .onSuccess { error = null }
                .onFailure { e -> error = e.message }
            reload()
        }
    }

    if (adding || editing != null) {
        ItemDialog(
            list = list,
            item = editing,
            sources = sources,
            papers = papers,
            fields = fields,
            onSave = { row ->
                val old = editing
                val off = row["is_active"]?.toString() == "false"
                val n = old?.let { PipelinePlan.leadsIn(counts, it.id) } ?: 0
                if (list == SettingsList.STAGES && old != null && old.kind == "open" && off && n > 0) {
                    // the leads move first; the other changes of the sheet are saved after
                    moving = StageMove(old, n, courseId = null, save = row)
                    editing = null
                } else {
                    save(old?.id, row) {
                        adding = false
                        editing = null
                    }
                }
            },
            onDelete = editing?.takeIf { !it.isSystem }?.let { e ->
                {
                    scope.launch {
                        repo.deleteItem(list, e.id).onSuccess {
                            editing = null
                            reload()
                        }.onFailure { x -> error = x.message }
                    }
                }
            },
            nextSort = (items.orEmpty().filter { list != SettingsList.STAGES || it.kind == "open" }.maxOfOrNull { it.sortOrder } ?: 0) + 10,
            onDismiss = {
                adding = false
                editing = null
            }
        )
    }

    moving?.let { m ->
        StageMoveSheet(
            move = m,
            targets = PipelinePlan.targets(items.orEmpty(), m.stage, m.courseId, counts),
            onMove = { to ->
                moving = null
                scope.launch {
                    repo.retireStage(m.stage.id, to, m.courseId)
                        .onSuccess {
                            finish(m.save?.let { row -> repo.saveItem(list, m.stage.id, row).map { } } ?: Result.success(Unit))
                        }
                        .onFailure { e -> finish(Result.failure(e)) }
                }
            },
            onDismiss = { moving = null }
        )
    }

    Surface(Modifier.fillMaxSize()) {
        Box(Modifier.safeDrawingPadding().fillMaxSize()) {
            Column(Modifier.fillMaxSize()) {
                AtTopBar(stringResource(listTitle(list)), onBack = onBack) {
                    AtButton(stringResource(S.string.settings_add_short), { adding = true }, icon = AtIcons.Plus, compact = true)
                }
                error?.let { Banner(it, At.colors.danger, Modifier.padding(horizontal = AtSpace.screen), icon = AtIcons.TriangleAlert) }
                when (val list2 = items) {
                    null -> CircularProgressIndicator(Modifier.padding(24.dp))
                    else -> LazyColumn(
                        Modifier.fillMaxSize(),
                        contentPadding = PaddingValues(start = AtSpace.screen, end = AtSpace.screen, bottom = 24.dp),
                        verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
                    ) {
                        val (openRows, closedRows) = if (list == SettingsList.STAGES) {
                            list2.partition { it.kind == "open" }
                        } else {
                            list2 to emptyList()
                        }
                        val picked = course?.takeIf { id -> courses.any { it.id == id } }
                        if (list == SettingsList.STAGES && courses.isNotEmpty()) {
                            item { CourseChips(courses, picked, onPick = { course = it }) }
                        }
                        if (picked != null) {
                            item { CourseStages(openRows.filter { it.isActive }, picked, counts, ::useForCourse) }
                            return@LazyColumn
                        }
                        item {
                            RowGroup(
                                rows = openRows.map<ListItem, @Composable () -> Unit> { item ->
                                    {
                                        ItemRow(
                                            item,
                                            list,
                                            sources = sources,
                                            stat = stats[item.id],
                                            leads = PipelinePlan.leadsIn(counts, item.id),
                                            onClick = { editing = item },
                                            onUp = if (list == SettingsList.STAGES) ({ move(item, true) }) else null,
                                            onDown = if (list == SettingsList.STAGES) ({ move(item, false) }) else null
                                        )
                                    }
                                }
                            )
                        }
                        if (closedRows.isNotEmpty()) {
                            item { CapText(stringResource(S.string.settings_final_stages), Modifier.padding(start = 4.dp, top = 4.dp)) }
                            item {
                                RowGroup(
                                    rows = closedRows.map<ListItem, @Composable () -> Unit> { item ->
                                        { ItemRow(item, list, onClick = { editing = item }) }
                                    }
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
internal fun ItemRow(
    item: ListItem,
    list: SettingsList,
    onClick: () -> Unit,
    sources: List<ListItem> = emptyList(),
    stat: CampaignStat? = null,
    onUp: (() -> Unit)? = null,
    onDown: (() -> Unit)? = null,
    leads: Int = 0
) {
    val c = At.colors
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick).padding(start = 14.dp, end = 6.dp, top = 10.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        if (list == SettingsList.STAGES) {
            Box(Modifier.size(12.dp).clip(CircleShape).background(stageColor(item.color) ?: c.textFaint))
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(localName(item.name, item.nameBn), style = At.type.name, color = if (item.isActive) c.text else c.textMuted)
            val marks = listOfNotNull(
                leads.takeIf { it > 0 }?.let { stringResource(S.string.stage_leads_count, it) },
                item.requirements.size.takeIf { it > 0 }?.let { stringResource(S.string.stage_needs_count, it) },
                item.staleDays?.let { stringResource(S.string.stage_stale_mark, it) },
                if (item.askDate) stringResource(S.string.settings_asks_date, item.dateLabel ?: "") else null,
                if (item.noteRequired) stringResource(S.string.settings_needs_note) else null,
                item.followUpDays?.let { stringResource(S.string.settings_next_call_days, it) }
            )
            if (marks.isNotEmpty()) Text(marks.joinToString(" · "), style = At.type.bodySmall, color = c.textMuted)
            if (list == SettingsList.CAMPAIGNS) {
                val about = listOfNotNull(
                    item.sourceId?.let { id -> sources.firstOrNull { it.id == id }?.let { localName(it.name, it.nameBn) } },
                    item.cost?.takeIf { it > 0 }?.let { taka(it) },
                    campaignDays(item)
                )
                if (about.isNotEmpty()) Text(about.joinToString(" · "), style = At.type.bodySmall, color = c.textMuted)
                val s = stat ?: CampaignStat(item.id)
                val numbers = listOfNotNull(
                    stringResource(S.string.camp_leads, s.leads),
                    stringResource(S.string.camp_admitted, s.admitted),
                    s.perAdmission(item.cost)?.let { stringResource(S.string.camp_per_admission, taka(kotlin.math.round(it))) }
                        ?: s.perLead(item.cost)?.let { stringResource(S.string.camp_per_lead, taka(kotlin.math.round(it))) }
                )
                Text(numbers.joinToString(" · "), style = At.type.bodySmall, color = if (s.admitted > 0) c.ok.fg else c.textMuted)
            }
        }
        if (!item.isActive) Pill(stringResource(S.string.settings_off), c.neutral)
        if (onUp != null) IconAction(AtIcons.ChevronUp, stringResource(S.string.ho_move_up), onUp)
        if (onDown != null) IconAction(AtIcons.ChevronDown, stringResource(S.string.ho_move_down), onDown)
        if (onUp == null) Icon(AtIcons.ChevronRight, null, Modifier.padding(end = 8.dp).size(18.dp), tint = c.textFaint)
    }
}

/** Add / edit one row. Stages also get colour, ask-for-date, note-required and next-call days. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ItemDialog(
    list: SettingsList,
    item: ListItem?,
    sources: List<ListItem>,
    onSave: (kotlinx.serialization.json.JsonObject) -> Unit,
    onDelete: (() -> Unit)?,
    papers: List<AdmissionPaper>,
    fields: List<FieldDef>,
    nextSort: Int,
    onDismiss: () -> Unit
) {
    var name by remember { mutableStateOf(item?.name.orEmpty()) }
    var nameBn by remember { mutableStateOf(item?.nameBn.orEmpty()) }
    var active by remember { mutableStateOf(item?.isActive ?: true) }
    var color by remember { mutableStateOf(item?.color ?: StageColors.palette.first()) }
    var askDate by remember { mutableStateOf(item?.askDate ?: false) }
    var dateLabel by remember { mutableStateOf(item?.dateLabel.orEmpty()) }
    var noteRequired by remember { mutableStateOf(item?.noteRequired ?: false) }
    var followUp by remember { mutableStateOf(item?.followUpDays) }
    var needs by remember { mutableStateOf(item?.requirements.orEmpty()) }
    var staleDays by remember { mutableStateOf(item?.staleDays) }
    var confirmDelete by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf(false) }
    val campaign = list == SettingsList.CAMPAIGNS
    var sourceId by remember { mutableStateOf(item?.sourceId) }
    var cost by remember {
        mutableStateOf(item?.cost?.takeIf { it > 0 }?.let { String.format(java.util.Locale.ENGLISH, "%.0f", it) }.orEmpty())
    }
    var days by remember {
        mutableStateOf(
            DayRange.day(item?.startDate ?: item?.endDate)?.let { DayRange.of(it, DayRange.day(item?.endDate ?: item?.startDate)) }
        )
    }
    var pickDays by remember { mutableStateOf(false) }
    if (pickDays) {
        DayRangeDialog(days, onDismiss = { pickDays = false }) {
            pickDays = false
            days = it
        }
    }
    val stage = list == SettingsList.STAGES
    val system = item?.isSystem == true

    if (confirmDelete && onDelete != null) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            text = { Text(stringResource(S.string.settings_delete_confirm, item?.name.orEmpty())) },
            confirmButton = {
                TextButton(onClick = {
                    confirmDelete = false
                    onDelete()
                }) { Text(stringResource(S.string.lead_delete)) }
            },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }

    AtSheet(
        title = stringResource(if (item == null) S.string.settings_add else S.string.settings_edit),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(onClick = {
                if (name.isBlank()) {
                    problem = true
                    return@Button
                }
                onSave(
                    buildJsonObject {
                        put("name", name.trim())
                        if (list.hasBangla) {
                            if (nameBn.isBlank()) put("name_bn", JsonNull) else put("name_bn", nameBn.trim())
                        }
                        if (!system) put("is_active", active)
                        if (item == null) put("sort_order", nextSort)
                        if (campaign) {
                            if (sourceId == null) put("source_id", JsonNull) else put("source_id", sourceId)
                            val amount = cost.toDoubleOrNull()?.takeIf { it > 0 }
                            if (amount == null) put("cost", JsonNull) else put("cost", amount)
                            val r = DayRange.parse(days)
                            if (r == null) put("start_date", JsonNull) else put("start_date", r.first.toString())
                            if (r == null) put("end_date", JsonNull) else put("end_date", r.second.toString())
                        }
                        if (stage) {
                            put("color", color)
                            if (item == null) put("kind", "open")
                            if (item?.kind == null || item.kind == "open") {
                                put("ask_date", askDate)
                                if (askDate && dateLabel.isNotBlank()) put("date_label", dateLabel.trim()) else put("date_label", JsonNull)
                                if (askDate || followUp == null) put("follow_up_days", JsonNull) else put("follow_up_days", followUp)
                                put("note_required", noteRequired)
                                put("requirements", JsonArray(needs.map { it.toJson() }))
                                if (staleDays == null) put("stale_days", JsonNull) else put("stale_days", staleDays)
                            }
                        }
                    }
                )
            }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        OutlinedTextField(
            value = name,
            onValueChange = { name = it.take(if (stage) 40 else 80) },
            label = { Text(stringResource(S.string.settings_name)) },
            isError = problem,
            supportingText = if (problem) {
                { Text(stringResource(S.string.settings_name_needed)) }
            } else {
                null
            },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        if (list.hasBangla) {
            OutlinedTextField(
                value = nameBn,
                onValueChange = { nameBn = it.take(if (stage) 40 else 80) },
                label = { Text(stringResource(S.string.settings_name_bn)) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
        }
        if (campaign) {
            CapText(stringResource(S.string.camp_source))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                FilterChip(sourceId == null, onClick = { sourceId = null }, label = { Text(stringResource(S.string.camp_no_source)) })
                sources.filter { it.isActive || it.id == sourceId }.forEach { src ->
                    FilterChip(sourceId == src.id, onClick = { sourceId = src.id }, label = { Text(localName(src.name, src.nameBn)) })
                }
            }
            OutlinedTextField(
                value = cost,
                onValueChange = { v -> cost = v.latinDigits().filter { it.isDigit() }.take(9) },
                label = { Text(stringResource(S.string.camp_cost)) },
                singleLine = true,
                keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(
                    keyboardType = androidx.compose.ui.text.input.KeyboardType.Number
                ),
                modifier = Modifier.fillMaxWidth()
            )
            CapText(stringResource(S.string.camp_days))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                FilterChip(days != null, onClick = { pickDays = true }, label = {
                    Text(rangeText(days) ?: stringResource(S.string.lfs_range_pick))
                })
            }
        }
        if (stage) {
            CapText(stringResource(S.string.settings_colour))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                StageColors.palette.forEach { c ->
                    Box(
                        Modifier.size(if (c == color) 32.dp else 26.dp).clip(CircleShape)
                            .background(stageColor(c) ?: At.colors.textMuted).clickable { color = c }
                    )
                }
            }
            if (item?.kind == null || item.kind == "open") {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(S.string.settings_ask_date), modifier = Modifier.weight(1f))
                    Switch(askDate, onCheckedChange = { askDate = it })
                }
                if (askDate) {
                    OutlinedTextField(
                        value = dateLabel,
                        onValueChange = { dateLabel = it.take(40) },
                        label = { Text(stringResource(S.string.settings_date_label)) },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                } else {
                    CapText("⏰ " + stringResource(S.string.settings_next_call))
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        listOf<Int?>(null, 0, 1, 2, 3, 7, 14).forEach { d ->
                            FilterChip(followUp == d, onClick = { followUp = d }, label = {
                                Text(
                                    when (d) {
                                        null -> stringResource(S.string.settings_none)
                                        0 -> stringResource(S.string.settings_same_day)
                                        else -> stringResource(S.string.settings_next_call_days, d)
                                    }
                                )
                            })
                        }
                    }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("✎ " + stringResource(S.string.settings_note_required), modifier = Modifier.weight(1f))
                    Switch(noteRequired, onCheckedChange = { noteRequired = it })
                }
                StageNeeds(needs, papers, fields, onChange = { needs = it })
                CapText(stringResource(S.string.stage_stale))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    (listOf<Int?>(null, 3, 7, 14, 30) + listOfNotNull(item?.staleDays)).distinct().forEach { d ->
                        FilterChip(staleDays == d, onClick = { staleDays = d }, label = {
                            Text(
                                if (d == null) {
                                    stringResource(S.string.stage_stale_default)
                                } else {
                                    stringResource(S.string.settings_next_call_days, d)
                                }
                            )
                        })
                    }
                }
            }
        }
        if (!system) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(S.string.settings_active), modifier = Modifier.weight(1f))
                Switch(active, onCheckedChange = { active = it })
            }
        }
        if (onDelete != null) {
            TextButton(onClick = { confirmDelete = true }) {
                Text(stringResource(S.string.lead_delete), color = At.colors.danger.fg)
            }
        }
    }
}

/** "Before a lead enters": chips for a visit, filled fields and papers (§2.30). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun StageNeeds(
    needs: List<StageRequirement>,
    papers: List<AdmissionPaper>,
    fields: List<FieldDef>,
    onChange: (List<StageRequirement>) -> Unit
) {
    val builtIn = mapOf(
        "phone" to S.string.stage_need_phone,
        "email" to S.string.stage_need_email,
        "area" to S.string.stage_need_area,
        "course" to S.string.stage_need_course
    )
    val choices = listOf(StageRequirement("visit") to stringResource(S.string.stage_need_visit)) +
        StageRequirement.FIELDS.map { StageRequirement("field", field = it) to stringResource(builtIn.getValue(it)) } +
        fields.map { StageRequirement("field", field = "custom:${it.key}") to localName(it.labelEn, it.labelBn) } +
        papers.map { StageRequirement("paper", paperId = it.id) to "📄 " + localName(it.name, it.nameBn) }
    CapText(stringResource(S.string.stage_needs))
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        choices.forEach { (need, label) ->
            val on = need in needs
            FilterChip(on, onClick = {
                // a paper or field that is gone is dropped here, or the server would refuse the save
                val kept = needs.filter { n -> choices.any { it.first == n } }
                onChange(if (on) kept - need else (kept + need).take(StageRequirement.MAX))
            }, label = { Text(label) })
        }
    }
}

private fun listTitle(list: SettingsList) = when (list) {
    SettingsList.COURSES -> S.string.settings_courses
    SettingsList.SOURCES -> S.string.settings_sources
    SettingsList.CAMPAIGNS -> S.string.settings_campaigns
    SettingsList.LOST_REASONS -> S.string.settings_lost_reasons
    SettingsList.TAGS -> S.string.settings_tags
    SettingsList.LEAD_TYPES -> S.string.settings_lead_types
    SettingsList.STAGES -> S.string.settings_stages
}

private fun listHint(list: SettingsList) = when (list) {
    SettingsList.COURSES -> S.string.settings_courses_hint
    SettingsList.SOURCES -> S.string.settings_sources_hint
    SettingsList.CAMPAIGNS -> S.string.settings_campaigns_hint
    SettingsList.LOST_REASONS -> S.string.settings_lost_reasons_hint
    SettingsList.TAGS -> S.string.settings_tags_hint
    SettingsList.LEAD_TYPES -> S.string.settings_lead_types_hint
    SettingsList.STAGES -> S.string.settings_stages_hint
}

/** "1 Dec – 31 Dec" when a campaign has days. */
private fun campaignDays(item: ListItem): String? {
    val a = DayRange.day(item.startDate ?: item.endDate) ?: return null
    return rangeText(DayRange.of(a, DayRange.day(item.endDate ?: item.startDate)))?.removePrefix("📅 ")
}
