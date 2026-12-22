package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.horizontalScroll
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
import com.sparcleads.atracker.core.model.LeadFilters
import com.sparcleads.atracker.core.model.LeadSort
import com.sparcleads.atracker.core.model.SavedFilter
import com.sparcleads.atracker.core.model.ViewRole
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedTextField

/** What the save dialog asks the server to keep. */
data class ViewEdit(
    val id: String?,
    val name: String,
    val shared: Boolean,
    val roles: List<String>,
    val sort: String?,
    val filters: LeadFilters
)

/** The views meant for me, above the quick chips of the list (D306). */
@Composable
internal fun ViewChips(views: List<SavedFilter>, current: LeadFilters, sort: String, onPick: (SavedFilter) -> Unit) {
    Row(
        Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = AtSpace.screen),
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        views.forEach { v ->
            FilterPill(v.name, v.matches(current, sort), { onPick(v) }, icon = if (v.isShared) AtIcons.Users else AtIcons.Bookmark)
        }
    }
}

/** One saved view in the filter sheet: who it is for and how it sorts; its owner or a manager edits it. */
@Composable
internal fun ViewLine(view: SavedFilter, roles: List<ViewRole>, onApply: () -> Unit, onEdit: () -> Unit, onDelete: () -> Unit) {
    val c = At.colors
    val names = view.roleKeys?.map { key -> roles.firstOrNull { it.key == key }?.let { localName(it.nameEn, it.nameBn) } ?: key }
    val who = when {
        !view.isShared -> stringResource(S.string.lfs_saved_mine)
        names == null -> stringResource(S.string.lfs_saved_shared)
        else -> names.joinToString(", ")
    }
    val sort = LeadSort.entries.firstOrNull { it.key == view.sort }?.let { stringResource(sortLabel(it)) }
    ListLine(
        title = view.name,
        sub = listOfNotNull(who, sort).joinToString(" · "),
        leading = {
            Icon(if (view.isShared) AtIcons.Users else AtIcons.Bookmark, null, tint = if (view.isShared) c.primary else c.textMuted)
        },
        onClick = onApply
    ) {
        if (view.canEdit) {
            Row {
                IconButton(onClick = onEdit) {
                    Icon(AtIcons.Pencil, stringResource(S.string.view_edit_a11y, view.name), tint = c.textMuted)
                }
                IconButton(onClick = onDelete) {
                    Icon(AtIcons.Trash2, stringResource(S.string.lf_shared_delete_a11y, view.name), tint = c.danger.fg)
                }
            }
        }
    }
}

/** Saves the picks as a view, or changes [editing]'s name, audience, sort and (when asked) filters. */
@Composable
internal fun SaveViewDialog(
    editing: SavedFilter?,
    canShare: Boolean,
    roles: List<ViewRole>,
    sort: LeadSort,
    picks: LeadFilters,
    onDismiss: () -> Unit,
    onSave: (ViewEdit) -> Unit
) {
    val c = At.colors
    var name by remember { mutableStateOf(editing?.name.orEmpty()) }
    var shared by remember { mutableStateOf(editing?.isShared ?: false) }
    var forRoles by remember { mutableStateOf(editing?.roleKeys.orEmpty()) }
    val oldSort = LeadSort.entries.firstOrNull { it.key == editing?.sort }
    var keepSort by remember { mutableStateOf(if (editing == null) sort != LeadSort.NEXT_CALL else oldSort != null) }
    var newPicks by remember { mutableStateOf(false) }
    AlertDialog(
        onDismissRequest = onDismiss,
        shape = AtShape.dialog,
        containerColor = c.surface,
        title = { Text(stringResource(if (editing == null) S.string.lfs_save else S.string.view_edit), style = At.type.heading) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                OutlinedTextField(
                    value = name,
                    onValueChange = { name = it.take(40) },
                    label = { Text(stringResource(S.string.lfs_name)) },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth()
                )
                if (canShare) ViewAudience(shared, forRoles, roles, onShared = { shared = it }, onRoles = { forRoles = it })
                SwitchLine(stringResource(S.string.view_keep_sort, stringResource(sortLabel(oldSort ?: sort))), keepSort) { keepSort = it }
                if (editing != null) SwitchLine(stringResource(S.string.view_new_filters), newPicks) { newPicks = it }
            }
        },
        confirmButton = {
            AtButton(stringResource(S.string.common_save), {
                onSave(
                    ViewEdit(
                        id = editing?.id,
                        name = name,
                        shared = shared,
                        roles = if (shared) forRoles else emptyList(),
                        sort = if (keepSort) (oldSort ?: sort).key else null,
                        filters = if (editing != null && !newPicks) LeadFilters.from(editing.filters) else picks
                    )
                )
            }, enabled = name.isNotBlank(), compact = true)
        },
        dismissButton = { AtButton(stringResource(S.string.common_cancel), onDismiss, kind = ButtonKind.Ghost, compact = true) }
    )
}

/** Just me, everyone, or the chosen roles. No role chosen = everyone. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun ViewAudience(
    shared: Boolean,
    chosen: List<String>,
    roles: List<ViewRole>,
    onShared: (Boolean) -> Unit,
    onRoles: (List<String>) -> Unit
) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        SwitchLine(stringResource(S.string.view_share), shared, onShared)
        if (shared) {
            Text(stringResource(S.string.view_roles_hint), style = At.type.bodySmall, color = At.colors.textMuted)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                FilterChip(chosen.isEmpty(), onClick = { onRoles(emptyList()) }, label = { Text(stringResource(S.string.view_everyone)) })
                roles.forEach { r ->
                    val on = r.key in chosen
                    FilterChip(on, onClick = { onRoles(if (on) chosen - r.key else chosen + r.key) }, label = {
                        Text(localName(r.nameEn, r.nameBn))
                    })
                }
            }
        }
    }
}

@Composable
private fun SwitchLine(label: String, on: Boolean, onChange: (Boolean) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(label, style = At.type.body, color = At.colors.text, modifier = Modifier.weight(1f))
        Switch(checked = on, onCheckedChange = onChange)
    }
}
