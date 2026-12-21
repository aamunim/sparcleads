package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.DateRangePicker
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.rememberDateRangePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ActivityFilter
import com.sparcleads.atracker.core.model.DayRange
import com.sparcleads.atracker.core.model.FilterField
import com.sparcleads.atracker.core.model.FilterLists
import com.sparcleads.atracker.core.model.LeadFilters
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.SavedFilter
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.TextButton
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.util.Locale

// The Leads filter sheet (§2.5, D236): the filters of Settings → Lead filters in their order, saved
// filters on top, Clear and Show leads at the bottom. Shown full screen; nothing applies until "Show leads".

private fun ncLabel(v: String) = when (v) {
    "overdue" -> S.string.lfs_nc_overdue
    "today" -> S.string.lfs_nc_today
    "tomorrow" -> S.string.lfs_nc_tomorrow
    "week" -> S.string.lfs_nc_week
    else -> S.string.lfs_nc_not_set
}

private fun ratingLabel(v: String) = when (v) {
    "hot" -> S.string.rating_hot
    "warm" -> S.string.rating_warm
    "cold" -> S.string.rating_cold
    else -> S.string.lfs_rating_none
}

private fun aiLabel(v: String) = when (v) {
    "hot" -> S.string.lfs_ai_hot
    "warm" -> S.string.lfs_ai_warm
    else -> S.string.lfs_ai_cold
}

private fun addedLabel(v: String) = when (v) {
    "today" -> S.string.lfs_d_today
    "7d" -> S.string.lfs_d_7d
    "30d" -> S.string.lfs_d_30d
    else -> S.string.lfs_d_month
}

private fun lastLabel(v: String) = when (v) {
    "never" -> S.string.lfs_lc_never
    "today" -> S.string.lfs_d_today
    "7d" -> S.string.lfs_d_7d
    "no_7d" -> S.string.lfs_lc_no_7d
    else -> S.string.lfs_lc_no_30d
}

private fun contactLabel(v: String) = when (v) {
    "has_phone" -> S.string.lfs_cb_phone
    "wa_only" -> S.string.lfs_cb_wa_only
    "wa_number" -> S.string.lfs_cb_wa_number
    else -> S.string.lfs_cb_wa_username
}

private fun admittedLabel(v: String) = when (v) {
    "this_month" -> S.string.lfs_d_month
    "last_month" -> S.string.lfs_ad_last_month
    "30d" -> S.string.lfs_d_30d
    else -> S.string.lfs_ad_year
}

private fun papersLabel(v: String) = when (v) {
    "all" -> S.string.lfs_p_all
    "missing" -> S.string.lfs_p_missing
    "none" -> S.string.lfs_p_none
    "originals" -> S.string.lfs_p_originals
    else -> S.string.lfs_p_no_place
}

private fun visitLabel(v: String) = when (v) {
    "planned" -> S.string.lfs_v_planned
    "today" -> S.string.lfs_d_today
    "overdue" -> S.string.lfs_v_overdue
    "visited" -> S.string.lfs_v_visited
    "missed" -> S.string.lfs_v_missed
    else -> S.string.lfs_v_never
}

private fun feeLabel(v: String) = when (v) {
    "negotiating" -> S.string.lfs_f_negotiating
    "discount_waiting" -> S.string.lfs_f_discount_waiting
    "discount_given" -> S.string.lfs_f_discount_given
    "final" -> S.string.lfs_f_final
    "none" -> S.string.lfs_f_none
    else -> S.string.lfs_f_paid
}

fun activityKindLabel(v: String) = when (v) {
    "call" -> S.string.lfs_a_k_call
    "note" -> S.string.lfs_a_k_note
    "stage" -> S.string.lfs_a_k_stage
    "visit" -> S.string.lfs_a_k_visit
    "handover" -> S.string.lfs_a_k_handover
    "whatsapp" -> S.string.lfs_a_k_whatsapp
    "wa_open" -> S.string.lfs_a_k_wa_open
    "fee" -> S.string.lfs_a_k_fee
    "payment" -> S.string.lfs_a_k_payment
    else -> S.string.lfs_a_k_papers
}

fun activityOutcomeLabel(v: String) = when (v) {
    "connected" -> S.string.lfs_a_o_connected
    "no_answer" -> S.string.lfs_a_o_no_answer
    "busy" -> S.string.lfs_a_o_busy
    "sent" -> S.string.lfs_a_o_wa_sent
    "unsent" -> S.string.lfs_a_o_wa_unsent
    "replied" -> S.string.lfs_a_o_wa_replied
    else -> S.string.lfs_a_o_missed
}

fun activityWhenLabel(v: String) = when (v) {
    "today" -> S.string.lfs_d_today
    "yesterday" -> S.string.lfs_a_w_yesterday
    "7d" -> S.string.lfs_a_w_7d
    else -> S.string.lfs_a_w_30d
}

private val rangeDay = DateTimeFormatter.ofPattern("d MMM", Locale.ENGLISH)

/** "📅 1 Dec – 10 Dec" for a range, "📅 1 Dec" for one day, or null when [v] is not a range. */
fun rangeText(v: String?): String? = DayRange.parse(v)?.let { (a, b) ->
    "📅 " + if (a == b) a.format(rangeDay) else "${a.format(rangeDay)} – ${b.format(rangeDay)}"
}

/** The leads_list filters this sheet can show for [order], in order. */

/** How many choices are picked in one section of the filter sheet (D278). */
internal fun picks(key: String, f: LeadFilters): Int = when (key) {
    "next_call" -> if (f.nextCall != null) 1 else 0
    "rating" -> f.ratings.size
    "ai_chance" -> f.aiLevels.size
    "stage" -> f.stageIds.size
    "tags" -> f.tagIds.size
    "assigned_to" -> f.assignedTo.size
    "source" -> f.sourceIds.size
    "branch" -> f.branchIds.size
    "department" -> f.departmentIds.size
    "course" -> f.courseIds.size
    "campaign" -> f.campaignIds.size
    "lead_type" -> f.leadTypeIds.size
    "added" -> if (f.added != null) 1 else 0
    "last_contacted" -> if (f.lastContacted != null) 1 else 0
    "admitted" -> if (f.admitted != null) 1 else 0
    "not_now_reason" -> f.lostReasonIds.size
    "papers" -> if (f.papers != null) 1 else 0
    "visit" -> if (f.visit != null) 1 else 0
    "batch" -> f.batchIds.size
    "activity" -> if (f.activity != null) 1 else 0
    "fee" -> if (f.fee != null) 1 else 0
    "contact_by" -> if (f.contactBy != null) 1 else 0
    else -> 0
}

fun sheetKeys(order: List<FilterField>, aiChance: Boolean): List<String> =
    order.filter { it.enabled && it.key in LeadFilters.SUPPORTED && (aiChance || it.key != "ai_chance") }.map { it.key }

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun LeadFilterBody(
    start: LeadFilters,
    order: List<FilterField>,
    lookups: Lookups,
    lists: FilterLists,
    aiChance: Boolean,
    saved: List<SavedFilter>,
    me: String?,
    canShare: Boolean,
    error: String?,
    nextCallCounts: com.sparcleads.atracker.core.model.NextCallCounts? = null,
    /** How many leads the picks would show, for the Show button (D278); null when unknown. */
    countFor: (suspend (LeadFilters) -> Int?)? = null,
    onApply: (LeadFilters) -> Unit,
    onSave: (name: String, shared: Boolean, LeadFilters) -> Unit,
    onDeleteSaved: (SavedFilter) -> Unit,
    onBack: () -> Unit
) {
    BackHandler(onBack = onBack)
    val c = At.colors
    var f by remember { mutableStateOf(start) }
    // the Show button says how many leads the picks find, a moment after the last change
    var found by remember { mutableStateOf<Int?>(null) }
    LaunchedEffect(f) {
        if (countFor != null) {
            found = null
            kotlinx.coroutines.delay(350)
            found = countFor(f)
        }
    }
    // sections fold (D278): open are the first two and any with picks
    val keys = sheetKeys(order, aiChance)
    var opened by rememberSaveable { mutableStateOf(keys.take(2).toSet() + keys.filter { picks(it, start) > 0 }) }
    var naming by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf<SavedFilter?>(null) }
    // 📅 custom days (§2.5): the range being picked and where it goes
    var picking by remember { mutableStateOf<Pair<String?, (String?) -> Unit>?>(null) }
    val pickLabel = stringResource(S.string.lfs_range_pick)
    picking?.let { (v, set) ->
        DayRangeDialog(v, onDismiss = { picking = null }) {
            picking = null
            set(it)
        }
    }

    if (naming) {
        SaveFilterDialog(canShare, onDismiss = { naming = false }) { name, shared ->
            naming = false
            onSave(name, shared, f)
        }
    }
    deleting?.let { d ->
        AlertDialog(
            onDismissRequest = { deleting = null },
            shape = AtShape.dialog,
            containerColor = c.surface,
            title = { Text(stringResource(S.string.lfs_delete_t), style = At.type.heading) },
            text = {
                Text(
                    stringResource(if (d.isShared) S.string.lf_shared_delete_b else S.string.lfs_delete_b, d.name),
                    style = At.type.body,
                    color = c.textBody
                )
            },
            confirmButton = {
                AtButton(stringResource(S.string.lf_delete), {
                    deleting = null
                    onDeleteSaved(d)
                }, kind = ButtonKind.Danger, compact = true)
            },
            dismissButton = {
                AtButton(stringResource(S.string.common_cancel), { deleting = null }, kind = ButtonKind.Ghost, compact = true)
            }
        )
    }

    AtScreen(
        stringResource(S.string.lfs_title),
        onBack = onBack,
        subtitle = if (f.isEmpty) stringResource(S.string.lfs_sub_none) else stringResource(S.string.lfs_sub_n, f.count),
        bottomBar = {
            BottomActionBar {
                AtButton(stringResource(S.string.lfs_clear), { f = LeadFilters() }, kind = ButtonKind.Outline, enabled = !f.isEmpty)
                AtButton(
                    found?.let { stringResource(S.string.lfs_show_n, it) } ?: stringResource(S.string.lfs_show),
                    { onApply(f) },
                    Modifier.weight(1f)
                )
            }
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
            if (saved.isNotEmpty()) {
                CapText(stringResource(S.string.lfs_saved_cap))
                RowGroup(
                    rows = saved.map<SavedFilter, @Composable () -> Unit> { s ->
                        {
                            ListLine(
                                title = s.name,
                                sub = stringResource(if (s.isShared) S.string.lfs_saved_shared else S.string.lfs_saved_mine),
                                leading = { Icon(AtIcons.Bookmark, null, tint = if (s.isShared) c.primary else c.textMuted) },
                                onClick = { onApply(LeadFilters.from(s.filters)) }
                            ) {
                                if (s.ownerId == me || (s.isShared && canShare)) {
                                    IconButton(onClick = { deleting = s }) {
                                        Icon(AtIcons.Trash2, stringResource(S.string.lf_shared_delete_a11y, s.name), tint = c.danger.fg)
                                    }
                                }
                            }
                        }
                    }
                )
            }

            @Composable
            fun fold(key: String, body: @Composable () -> Unit) {
                val isOpen = key in opened
                Column(
                    Modifier.fillMaxWidth().clip(AtShape.card).background(c.surface).border(1.dp, c.outline, AtShape.card),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .clickable(onClickLabel = stringResource(if (isOpen) S.string.lfs_fold_close else S.string.lfs_fold_open)) {
                                opened = if (isOpen) opened - key else opened + key
                            }
                            .padding(horizontal = 14.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Text(stringResource(filterLabel(key)), style = At.type.name, color = c.text, modifier = Modifier.weight(1f))
                        val n = picks(key, f)
                        if (n > 0) Pill(stringResource(S.string.lfs_fold_picked, n), c.info)
                        Icon(if (isOpen) AtIcons.ChevronUp else AtIcons.ChevronDown, null, Modifier.size(20.dp), tint = c.textMuted)
                    }
                    if (isOpen) Box(Modifier.padding(start = 14.dp, end = 14.dp, bottom = 14.dp)) { body() }
                }
            }

            @Composable
            fun section(key: String, chips: List<Triple<String, Boolean, () -> Unit>>) {
                if (chips.isEmpty()) return
                fold(key) {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        chips.forEach { (text, on, click) -> FilterPill(text, on, click) }
                    }
                }
            }

            fun multi(values: List<Pair<String, String>>, picked: List<String>, set: (List<String>) -> Unit) =
                values.map { (v, label) -> Triple(label, v in picked, { set(LeadFilters.toggle(picked, v)) }) }

            fun single(values: List<Pair<String, String>>, picked: String?, set: (String?) -> Unit) =
                values.map { (v, label) -> Triple(label, v == picked, { set(if (v == picked) null else v) }) }

            // the plain choices, then 📅 for a range of days
            fun withRange(values: List<Pair<String, String>>, picked: String?, set: (String?) -> Unit) =
                single(values, picked, set) + Triple(rangeText(picked) ?: pickLabel, DayRange.parse(picked) != null, {
                    picking = picked to set
                })

            keys.forEach { key ->
                when (key) {
                    "next_call" -> section(
                        key,
                        withRange(
                            LeadFilters.NEXT_CALL.map { k ->
                                val n = nextCallCounts?.forChip(k)
                                k to
                                    if (n ==
                                        null
                                    ) {
                                        stringResource(ncLabel(k))
                                    } else {
                                        stringResource(S.string.lfs_nc_count, stringResource(ncLabel(k)), n)
                                    }
                            },
                            f.nextCall
                        ) {
                            f =
                                f.copy(nextCall = it)
                        }
                    )
                    "rating" -> section(
                        key,
                        multi(LeadFilters.RATINGS.map { it to stringResource(ratingLabel(it)) }, f.ratings) {
                            f =
                                f.copy(ratings = it)
                        }
                    )
                    "ai_chance" -> section(
                        key,
                        multi(LeadFilters.AI_LEVELS.map { it to stringResource(aiLabel(it)) }, f.aiLevels) {
                            f =
                                f.copy(aiLevels = it)
                        }
                    )
                    "stage" -> section(
                        key,
                        multi(
                            lookups.stages.filter { it.isActive }.sortedBy { it.sortOrder }.map { it.id to it.displayName() },
                            f.stageIds
                        ) { f = f.copy(stageIds = it) }
                    )
                    "tags" -> section(key, multi(lists.tags.map { it.id to it.name }, f.tagIds) { f = f.copy(tagIds = it) })
                    "assigned_to" -> section(
                        key,
                        multi(
                            listOf("none" to stringResource(S.string.lfs_nobody)) +
                                lists.people.map { it.userId to if (it.isMe) stringResource(S.string.lfs_me, it.name) else it.name },
                            f.assignedTo
                        ) { f = f.copy(assignedTo = it) }
                    )
                    "source" -> section(
                        key,
                        multi(lookups.sources.filter { it.isActive }.map { it.id to it.displayName() }, f.sourceIds) {
                            f =
                                f.copy(sourceIds = it)
                        }
                    )
                    "branch" -> section(key, multi(lists.branches.map { it.id to it.name }, f.branchIds) { f = f.copy(branchIds = it) })
                    "department" -> {
                        val shown = lists.departments.filter { f.branchIds.isEmpty() || it.branchId == null || it.branchId in f.branchIds }
                        section(
                            key,
                            multi(
                                shown.map { d ->
                                    d.id to
                                        listOfNotNull(d.name, lists.branches.firstOrNull { it.id == d.branchId }?.name).joinToString(" · ")
                                },
                                f.departmentIds
                            ) { f = f.copy(departmentIds = it) }
                        )
                    }
                    "course" -> section(
                        key,
                        multi(lookups.courses.filter { it.isActive }.map { it.id to it.displayName() }, f.courseIds) {
                            f =
                                f.copy(courseIds = it)
                        }
                    )
                    "campaign" -> section(
                        key,
                        multi(
                            lists.campaigns.map {
                                it.id to it.name
                            },
                            f.campaignIds
                        ) { f = f.copy(campaignIds = it) }
                    )
                    "lead_type" -> section(
                        key,
                        multi(lists.leadTypes.map { it.id to it.name }, f.leadTypeIds) {
                            f =
                                f.copy(leadTypeIds = it)
                        }
                    )
                    "added" -> section(
                        key,
                        withRange(LeadFilters.ADDED.map { it to stringResource(addedLabel(it)) }, f.added) {
                            f =
                                f.copy(added = it)
                        }
                    )
                    "last_contacted" -> section(
                        key,
                        withRange(LeadFilters.LAST_CONTACTED.map { it to stringResource(lastLabel(it)) }, f.lastContacted) {
                            f =
                                f.copy(lastContacted = it)
                        }
                    )
                    "admitted" -> section(
                        key,
                        withRange(LeadFilters.ADMITTED.map { it to stringResource(admittedLabel(it)) }, f.admitted) {
                            f =
                                f.copy(admitted = it)
                        }
                    )
                    "not_now_reason" -> section(
                        key,
                        multi(lookups.lostReasons.map { it.id to it.displayName() }, f.lostReasonIds) {
                            f =
                                f.copy(lostReasonIds = it)
                        }
                    )
                    "papers" -> section(
                        key,
                        single(LeadFilters.PAPERS.map { it to stringResource(papersLabel(it)) }, f.papers) {
                            f =
                                f.copy(papers = it)
                        }
                    )
                    "visit" -> section(
                        key,
                        withRange(LeadFilters.VISIT.map { it to stringResource(visitLabel(it)) }, f.visit) {
                            f =
                                f.copy(visit = it)
                        }
                    )
                    "batch" -> section(
                        key,
                        multi(
                            lists.batches.map { b ->
                                b.id to
                                    listOfNotNull(
                                        lookups.courses.firstOrNull {
                                            it.id == b.courseId
                                        }?.displayName(),
                                        b.name
                                    ).joinToString(" · ")
                            },
                            f.batchIds
                        ) { f = f.copy(batchIds = it) }
                    )
                    "activity" -> fold(key) {
                        ActivitySection(f.activity, lookups, lists, pickLabel, { v, set -> picking = v to set }) {
                            f = f.copy(activity = it)
                        }
                    }
                    "fee" -> section(
                        key,
                        single(LeadFilters.FEE.map { it to stringResource(feeLabel(it)) }, f.fee) { f = f.copy(fee = it) }
                    )
                    "contact_by" -> section(
                        key,
                        single(LeadFilters.CONTACT_BY.map { it to stringResource(contactLabel(it)) }, f.contactBy) {
                            f =
                                f.copy(contactBy = it)
                        }
                    )
                }
            }

            AtButton(
                stringResource(S.string.lfs_save),
                { naming = true },
                kind = ButtonKind.Outline,
                icon = AtIcons.Bookmark,
                enabled = !f.isEmpty
            )
        }
    }
}

/** ⚡ Activity (§6.4): pick what happened; the rest shows once a kind is picked. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ActivitySection(
    a: ActivityFilter?,
    lookups: Lookups,
    lists: FilterLists,
    pickLabel: String,
    onPick: (String?, (String?) -> Unit) -> Unit,
    onChange: (ActivityFilter?) -> Unit
) {
    val c = At.colors

    @Composable
    fun row(label: String?, chips: List<Triple<String, Boolean, () -> Unit>>) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            if (label != null) Text(label, style = At.type.bodySmall, color = c.textMuted)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                chips.forEach { (text, on, click) -> FilterPill(text, on, click) }
            }
        }
    }
    // its heading is the fold around it (D278)
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        row(
            null,
            ActivityFilter.KINDS.map { k ->
                Triple(stringResource(activityKindLabel(k)), a?.kind == k, {
                    onChange(if (a?.kind == k) null else (a?.copy(kind = k, outcome = null) ?: ActivityFilter(k)))
                })
            }
        )
        if (a == null) return@Column
        val stages = lookups.stages.filter { it.isActive }.sortedBy { it.sortOrder }
        when (a.kind) {
            "call", "wa_open" -> row(
                stringResource(S.string.lfs_a_result),
                listOf(Triple(stringResource(S.string.lfs_a_any), a.outcome == null, { onChange(a.copy(outcome = null)) })) +
                    ActivityFilter.outcomesFor(a.kind).map { o ->
                        Triple(stringResource(activityOutcomeLabel(o)), a.outcome == o, {
                            onChange(a.copy(outcome = if (a.outcome == o) null else o))
                        })
                    }
            )
            "stage" -> {
                row(
                    stringResource(S.string.lfs_a_from),
                    stages.map { st ->
                        Triple(st.displayName(), a.from == st.id, { onChange(a.copy(from = if (a.from == st.id) null else st.id)) })
                    }
                )
                row(
                    stringResource(S.string.lfs_a_to),
                    stages.map { st ->
                        Triple(st.displayName(), a.to == st.id, { onChange(a.copy(to = if (a.to == st.id) null else st.id)) })
                    }
                )
            }
            "note" -> OutlinedTextField(
                value = a.words.orEmpty(),
                onValueChange = { onChange(a.copy(words = it.take(60))) },
                placeholder = { Text(stringResource(S.string.lfs_a_words)) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
        }
        row(
            stringResource(S.string.lfs_a_when),
            ActivityFilter.WHEN.map { w ->
                Triple(stringResource(activityWhenLabel(w)), a.whenSel == w, {
                    onChange(a.copy(whenSel = w, fromDay = null, toDay = null))
                })
            } + run {
                val cur = if (a.whenSel == ActivityFilter.CUSTOM) "${a.fromDay}..${a.toDay}" else null
                Triple(rangeText(cur) ?: pickLabel, a.whenSel == ActivityFilter.CUSTOM, {
                    onPick(cur) { v ->
                        val r = DayRange.parse(v)
                        onChange(
                            if (r == null) {
                                a.copy(whenSel = "30d", fromDay = null, toDay = null)
                            } else {
                                a.copy(whenSel = ActivityFilter.CUSTOM, fromDay = r.first.toString(), toDay = r.second.toString())
                            }
                        )
                    }
                })
            }
        )
        if (lists.people.isNotEmpty()) {
            row(
                stringResource(S.string.lfs_a_by),
                listOf(Triple(stringResource(S.string.lfs_a_anyone), a.by == null, { onChange(a.copy(by = null)) })) +
                    lists.people.map { p ->
                        Triple(if (p.isMe) stringResource(S.string.lfs_me, p.name) else p.name, a.by == p.userId, {
                            onChange(a.copy(by = if (a.by == p.userId) null else p.userId))
                        })
                    }
            )
        }
        row(
            stringResource(S.string.lfs_a_min),
            ActivityFilter.MINS.map { m ->
                Triple(
                    if (m == 1) stringResource(S.string.lfs_a_any) else stringResource(S.string.lfs_a_times, m),
                    a.min == m,
                    { onChange(a.copy(min = m)) }
                )
            }
        )
        row(
            stringResource(S.string.lfs_a_match),
            listOf(
                Triple(stringResource(S.string.lfs_a_happened), !a.not, { onChange(a.copy(not = false)) }),
                Triple(stringResource(S.string.lfs_a_not_happened), a.not, { onChange(a.copy(not = true)) })
            )
        )
    }
}

/** Picks one day or a range of days; "Clear" removes the range. Days are local dates (picker millis are UTC). */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun DayRangeDialog(value: String?, onDismiss: () -> Unit, onPick: (String?) -> Unit) {
    val now = DayRange.parse(value)
    fun millis(d: LocalDate) = d.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli()
    fun day(m: Long) = Instant.ofEpochMilli(m).atZone(ZoneOffset.UTC).toLocalDate()
    val state = rememberDateRangePickerState(
        initialSelectedStartDateMillis = now?.first?.let(::millis),
        initialSelectedEndDateMillis = now?.second?.let(::millis)
    )
    DatePickerDialog(
        onDismissRequest = onDismiss,
        confirmButton = {
            TextButton(onClick = {
                val a = state.selectedStartDateMillis?.let(::day)
                onPick(a?.let { DayRange.of(it, state.selectedEndDateMillis?.let(::day)) })
            }, enabled = state.selectedStartDateMillis != null) { Text(stringResource(S.string.lfs_range_use)) }
        },
        dismissButton = {
            TextButton(onClick = { onPick(null) }) { Text(stringResource(S.string.lfs_range_clear)) }
        }
    ) {
        DateRangePicker(state = state, modifier = Modifier.height(520.dp), title = {
            Text(stringResource(S.string.lfs_range_title), Modifier.padding(start = 24.dp, top = 16.dp))
        })
    }
}

@Composable
private fun SaveFilterDialog(canShare: Boolean, onDismiss: () -> Unit, onSave: (String, Boolean) -> Unit) {
    val c = At.colors
    var name by remember { mutableStateOf("") }
    var shared by remember { mutableStateOf(false) }
    AlertDialog(
        onDismissRequest = onDismiss,
        shape = AtShape.dialog,
        containerColor = c.surface,
        title = { Text(stringResource(S.string.lfs_save), style = At.type.heading) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it.take(40) },
                    label = { Text(stringResource(S.string.lfs_name)) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                if (canShare) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(stringResource(S.string.lfs_share), style = At.type.body, color = c.text)
                            Text(stringResource(S.string.lfs_share_sub), style = At.type.bodySmall, color = c.textMuted)
                        }
                        Switch(checked = shared, onCheckedChange = { shared = it })
                    }
                }
            }
        },
        confirmButton = {
            AtButton(stringResource(S.string.common_save), { onSave(name, shared) }, enabled = name.isNotBlank(), compact = true)
        },
        dismissButton = { AtButton(stringResource(S.string.common_cancel), onDismiss, kind = ButtonKind.Ghost, compact = true) }
    )
}
