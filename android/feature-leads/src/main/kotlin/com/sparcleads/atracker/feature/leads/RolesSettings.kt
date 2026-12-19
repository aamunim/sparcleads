package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.PermissionItem
import com.sparcleads.atracker.core.model.RoleDraft
import com.sparcleads.atracker.core.model.RoleOutcome
import com.sparcleads.atracker.core.model.RoleRow
import com.sparcleads.atracker.core.model.RolesOverview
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
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Segmented
import kotlinx.coroutines.launch

// Settings → Roles (§2.4, D249): the roles list, and the editor for a new, copied or changed role.

private fun bangla() = java.util.Locale.getDefault().language == "bn"

@Composable
private fun actsLabel(acts: String): String = stringResource(
    when (acts) {
        "admin" -> S.string.ro_acts_admin
        "team_lead" -> S.string.ro_acts_team_lead
        else -> S.string.ro_acts_caller
    }
)

@Composable
private fun groupLabel(group: String): String = when (group) {
    "leads" -> stringResource(S.string.ro_g_leads)
    "pipeline" -> stringResource(S.string.ro_g_pipeline)
    "team" -> stringResource(S.string.ro_g_team)
    "people" -> stringResource(S.string.ro_g_people)
    "reports" -> stringResource(S.string.ro_g_reports)
    "messaging" -> stringResource(S.string.ro_g_messaging)
    "forms" -> stringResource(S.string.ro_g_forms)
    "admission" -> stringResource(S.string.ro_g_admission)
    "fees", "money" -> stringResource(S.string.ro_g_money)
    "billing" -> stringResource(S.string.ro_g_billing)
    "structure" -> stringResource(S.string.ro_g_structure)
    "config" -> stringResource(S.string.ro_g_config)
    "security" -> stringResource(S.string.ro_g_security)
    "admin" -> stringResource(S.string.ro_g_admin)
    "help" -> stringResource(S.string.ro_g_help)
    else -> group.uppercase()
}

/** The text of a save or delete problem. */
@Composable
internal fun roleProblem(o: RoleOutcome, perms: List<PermissionItem>): String = when (o.error) {
    "name_taken" -> stringResource(S.string.ro_err_name_taken)
    "name_length" -> stringResource(S.string.ro_err_name)
    "description_long" -> stringResource(S.string.ro_err_desc)
    "admin_owner_only" -> stringResource(S.string.ro_err_admin)
    "above_you" -> stringResource(S.string.ro_err_above)
    "owner_fixed" -> stringResource(S.string.ro_err_owner)
    "system_role" -> stringResource(S.string.ro_err_system)
    "in_use" -> stringResource(S.string.ro_err_in_use, o.people)
    "more_rights" -> stringResource(
        S.string.ro_err_rights,
        o.keys.joinToString(", ") { k -> perms.firstOrNull { it.key == k }?.let { if (bangla()) it.labelBn else it.label } ?: k }
    )
    else -> stringResource(S.string.ro_err_other)
}

/** Settings → Roles. */
@Composable
fun RolesScreen(repo: LeadRepository, onBack: () -> Unit) {
    var data by remember { mutableStateOf<RolesOverview?>(null) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var tries by remember { mutableIntStateOf(0) }
    var draft by remember { mutableStateOf<RoleDraft?>(null) }
    var problem by remember { mutableStateOf<String?>(null) }
    var outcome by remember { mutableStateOf<RoleOutcome?>(null) }
    var busy by remember { mutableStateOf(false) }
    var done by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tries) {
        repo.rolesOverview().onSuccess {
            data = it
            loadError = null
        }.onFailure { loadError = it.message }
    }
    val d = draft
    val ov = data
    val copySuffix = stringResource(S.string.ro_copy_suffix)
    if (d != null && ov != null) {
        BackHandler { draft = null }
        val role = ov.roles.firstOrNull { it.key == d.key }
        RoleEditorBody(
            draft = d,
            role = role,
            overview = ov,
            outcome = outcome,
            problem = problem,
            busy = busy,
            onChange = {
                draft = it
                outcome = null
                problem = null
            },
            onSave = {
                busy = true
                scope.launch {
                    repo.saveRole(d).onSuccess { o ->
                        if (o.error == null) {
                            draft = null
                            done = "saved"
                            tries++
                        } else {
                            outcome = o
                        }
                    }.onFailure { problem = it.message }
                    busy = false
                }
            },
            onCopy = role?.let { r -> { draft = RoleDraft.copyOf(r, copySuffix) } },
            onDelete = {
                busy = true
                scope.launch {
                    repo.deleteRole(d.key ?: return@launch).onSuccess { o ->
                        if (o.error == null) {
                            draft = null
                            done = "deleted"
                            tries++
                        } else {
                            outcome = o
                        }
                    }.onFailure { problem = it.message }
                    busy = false
                }
            },
            onBack = { draft = null }
        )
        return
    }
    BackHandler(onBack = onBack)
    RolesListBody(
        overview = ov,
        loadError = loadError,
        done = done,
        onRetry = { tries++ },
        onOpen = { r ->
            done = null
            outcome = null
            problem = null
            draft = RoleDraft.of(r)
        },
        onNew = {
            done = null
            outcome = null
            problem = null
            draft = RoleDraft()
        },
        onBack = onBack
    )
}

@Composable
fun RolesListBody(
    overview: RolesOverview?,
    loadError: String?,
    done: String?,
    onRetry: () -> Unit,
    onOpen: (RoleRow) -> Unit,
    onNew: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    val bn = bangla()
    AtScreen(
        stringResource(S.string.ro_title),
        onBack = onBack,
        subtitle = stringResource(S.string.ro_sub),
        count = overview?.roles?.size?.toString(),
        bottomBar = if (overview?.canEdit == true) {
            { BottomActionBar { AtButton(stringResource(S.string.ro_new), onNew, Modifier.fillMaxWidth(), icon = AtIcons.Plus) } }
        } else {
            null
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) LoadFailed(loadError, onRetry)
            if (overview == null && loadError == null) Loading()
            if (overview != null) {
                if (done != null) {
                    Banner(
                        stringResource(if (done == "deleted") S.string.ro_deleted else S.string.ro_saved),
                        c.ok,
                        icon = AtIcons.Check
                    )
                }
                if (!overview.canEdit) Banner(stringResource(S.string.ro_read_only), c.info, icon = AtIcons.Info)
                Text(stringResource(S.string.ro_intro), style = At.type.bodySmall, color = c.textMuted)
                RowGroup(
                    rows = overview.roles.map<RoleRow, @Composable () -> Unit> { r ->
                        {
                            val name = if (bn) r.nameBn else r.name
                            val rights = when {
                                r.everything -> stringResource(S.string.ro_everything)
                                r.permissions.isEmpty() -> stringResource(S.string.ro_nothing)
                                else -> stringResource(S.string.ro_rights_n, r.permissions.size)
                            }
                            ListLine(
                                title = if (r.isSystem) stringResource(S.string.ro_builtin_name, name) else name,
                                sub = listOfNotNull(
                                    stringResource(S.string.ro_people_n, r.people) + " · " + actsLabel(r.actsAs) + " · " + rights,
                                    r.description?.takeIf { it.isNotBlank() },
                                    if (r.invites > 0) stringResource(S.string.ro_invites_n, r.invites) else null
                                ).joinToString("\n"),
                                onClick = { onOpen(r) }
                            ) {
                                Icon(if (r.canEdit) AtIcons.ChevronRight else AtIcons.Lock, null, tint = c.textMuted)
                            }
                        }
                    }
                )
            }
        }
    }
}

@Composable
fun RoleEditorBody(
    draft: RoleDraft,
    role: RoleRow?,
    overview: RolesOverview,
    outcome: RoleOutcome?,
    problem: String?,
    busy: Boolean,
    onChange: (RoleDraft) -> Unit,
    onSave: () -> Unit,
    onCopy: (() -> Unit)?,
    onDelete: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    val bn = bangla()
    val editable = (draft.key == null && overview.canEdit) || role?.canEdit == true
    var confirmDelete by remember { mutableStateOf(false) }
    AtScreen(
        stringResource(
            when {
                draft.key == null -> S.string.ro_new_title
                editable -> S.string.ro_edit_title
                else -> S.string.ro_view_title
            }
        ),
        onBack = onBack,
        subtitle = stringResource(S.string.ro_sub),
        bottomBar = if (editable) {
            {
                BottomActionBar {
                    Text(
                        stringResource(if (draft.nameOk) S.string.ro_save_hint else S.string.ro_err_name),
                        style = At.type.bodySmall,
                        color = if (draft.nameOk) c.textMuted else c.danger.fg,
                        modifier = Modifier.weight(1f)
                    )
                    AtButton(stringResource(S.string.common_save), onSave, enabled = !busy && draft.nameOk && draft.descriptionOk)
                }
            }
        } else {
            null
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (outcome?.error != null) Banner(roleProblem(outcome, overview.permissions), c.danger, icon = AtIcons.TriangleAlert)
            if (problem != null) Banner(problem, c.danger, icon = AtIcons.TriangleAlert)
            if (!editable) Banner(stringResource(S.string.ro_cant_edit), c.info, icon = AtIcons.Lock)
            CapText(stringResource(S.string.ro_name_cap))
            OutlinedTextField(
                draft.nameEn,
                { onChange(draft.copy(nameEn = it.take(40))) },
                Modifier.fillMaxWidth(),
                enabled = editable,
                label = { Text(stringResource(S.string.ro_name_en)) },
                singleLine = true
            )
            OutlinedTextField(
                draft.nameBn,
                { onChange(draft.copy(nameBn = it.take(40))) },
                Modifier.fillMaxWidth(),
                enabled = editable,
                label = { Text(stringResource(S.string.ro_name_bn)) },
                supportingText = { Text(stringResource(S.string.ro_name_bn_hint)) },
                singleLine = true
            )
            OutlinedTextField(
                draft.description,
                { onChange(draft.copy(description = it.take(200))) },
                Modifier.fillMaxWidth(),
                enabled = editable,
                label = { Text(stringResource(S.string.ro_desc)) },
                minLines = 2
            )
            CapText(stringResource(S.string.ro_acts_cap))
            if (draft.isSystem || !editable) {
                Text(
                    actsLabel(draft.actsAs) + " · " + stringResource(S.string.ro_acts_fixed),
                    style = At.type.body,
                    color = c.textBody
                )
            } else {
                val acts = if (overview.isOwner) RoleDraft.ACTS else RoleDraft.ACTS - "admin"
                Segmented(acts.map { it to actsLabel(it) }, draft.actsAs, { onChange(draft.copy(actsAs = it)) })
                Text(
                    stringResource(
                        when (draft.actsAs) {
                            "admin" -> S.string.ro_acts_admin_d
                            "team_lead" -> S.string.ro_acts_team_lead_d
                            else -> S.string.ro_acts_caller_d
                        }
                    ),
                    style = At.type.bodySmall,
                    color = c.textMuted
                )
            }
            if (role?.everything == true) {
                Banner(stringResource(S.string.ro_owner_all), c.info, icon = AtIcons.ShieldCheck)
            } else {
                Text(stringResource(S.string.ro_rights_note), style = At.type.bodySmall, color = c.textMuted)
                overview.groups().forEach { (group, items) ->
                    CapText(groupLabel(group))
                    RowGroup(
                        rows = items.map<PermissionItem, @Composable () -> Unit> { p ->
                            {
                                ListLine(title = if (bn) p.labelBn else p.label, sub = null) {
                                    Checkbox(
                                        checked = p.key in draft.permissions,
                                        onCheckedChange = { on -> onChange(draft.toggle(p.key, on)) },
                                        enabled = editable
                                    )
                                }
                            }
                        }
                    )
                }
            }
            if (draft.key != null && overview.canEdit && role != null && !role.everything && onCopy != null) {
                AtButton(stringResource(S.string.ro_copy), onCopy, Modifier.fillMaxWidth(), kind = ButtonKind.Outline, icon = AtIcons.Copy)
            }
            if (draft.key != null && editable && !draft.isSystem) {
                AtButton(
                    stringResource(S.string.ro_delete),
                    { confirmDelete = true },
                    Modifier.fillMaxWidth(),
                    kind = ButtonKind.DangerOutline,
                    enabled = !busy
                )
            } else if (draft.key != null && draft.isSystem) {
                Text(stringResource(S.string.ro_err_system), style = At.type.bodySmall, color = c.textMuted)
            }
        }
    }
    if (confirmDelete) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            shape = AtShape.dialog,
            containerColor = c.surface,
            title = { Text(stringResource(S.string.ro_delete_t), style = At.type.heading) },
            text = {
                Text(
                    if ((role?.invites ?: 0) > 0) {
                        stringResource(S.string.ro_delete_invites, role?.invites ?: 0)
                    } else {
                        stringResource(S.string.ro_delete_b)
                    },
                    style = At.type.body,
                    color = c.textBody
                )
            },
            confirmButton = {
                AtButton(stringResource(S.string.ro_delete), {
                    confirmDelete = false
                    onDelete()
                }, kind = ButtonKind.Danger)
            },
            dismissButton = { AtButton(stringResource(S.string.common_cancel), { confirmDelete = false }, kind = ButtonKind.Ghost) }
        )
    }
}
