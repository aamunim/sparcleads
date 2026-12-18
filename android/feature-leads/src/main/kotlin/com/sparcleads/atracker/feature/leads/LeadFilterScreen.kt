package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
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
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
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
import com.sparcleads.atracker.core.ui.RowGroup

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

/** The leads_list filters this sheet can show for [order], in order. */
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
    onApply: (LeadFilters) -> Unit,
    onSave: (name: String, shared: Boolean, LeadFilters) -> Unit,
    onDeleteSaved: (SavedFilter) -> Unit,
    onBack: () -> Unit
) {
    BackHandler(onBack = onBack)
    val c = At.colors
    var f by remember { mutableStateOf(start) }
    var naming by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf<SavedFilter?>(null) }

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
                AtButton(stringResource(S.string.lfs_show), { onApply(f) }, Modifier.weight(1f))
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
            fun section(key: String, chips: List<Triple<String, Boolean, () -> Unit>>) {
                if (chips.isEmpty()) return
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    CapText(stringResource(filterLabel(key)))
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        chips.forEach { (text, on, click) -> FilterPill(text, on, click) }
                    }
                }
            }

            fun multi(values: List<Pair<String, String>>, picked: List<String>, set: (List<String>) -> Unit) =
                values.map { (v, label) -> Triple(label, v in picked, { set(LeadFilters.toggle(picked, v)) }) }

            fun single(values: List<Pair<String, String>>, picked: String?, set: (String?) -> Unit) =
                values.map { (v, label) -> Triple(label, v == picked, { set(if (v == picked) null else v) }) }

            sheetKeys(order, aiChance).forEach { key ->
                when (key) {
                    "next_call" -> section(
                        key,
                        single(LeadFilters.NEXT_CALL.map { it to stringResource(ncLabel(it)) }, f.nextCall) {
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
                        single(LeadFilters.ADDED.map { it to stringResource(addedLabel(it)) }, f.added) {
                            f =
                                f.copy(added = it)
                        }
                    )
                    "last_contacted" -> section(
                        key,
                        single(LeadFilters.LAST_CONTACTED.map { it to stringResource(lastLabel(it)) }, f.lastContacted) {
                            f =
                                f.copy(lastContacted = it)
                        }
                    )
                    "admitted" -> section(
                        key,
                        single(LeadFilters.ADMITTED.map { it to stringResource(admittedLabel(it)) }, f.admitted) {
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
                        single(LeadFilters.VISIT.map { it to stringResource(visitLabel(it)) }, f.visit) {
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
