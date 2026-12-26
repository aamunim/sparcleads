package com.sparcleads.atracker

import android.content.Intent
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.TenantRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.CreatedInvite
import com.sparcleads.atracker.core.model.MemberArea
import com.sparcleads.atracker.core.model.MemberRow
import com.sparcleads.atracker.core.model.Members
import com.sparcleads.atracker.core.model.PendingInvite
import com.sparcleads.atracker.core.model.RoleChoice
import com.sparcleads.atracker.core.model.Structure
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Avatar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.StaffAvatar
import com.sparcleads.atracker.core.ui.TextButton
import kotlinx.coroutines.launch

/**
 * Members (§1.29.3, §1.7): who is in the institution, pending invitations, and inviting someone
 * by a code / link (phone invites wait for the SMS provider, D21). Role changes and switching off
 * follow the server's membership rules.
 */
@Composable
fun MembersScreen(
    repo: TenantRepository,
    canInvite: Boolean,
    onBack: () -> Unit,
    canSeeSecurity: Boolean = false,
    canSignOut: Boolean = false,
    canReset: Boolean = false,
    canSeeTraining: Boolean = false,
    /** May limit members to branches and departments (users.manage, D289). */
    canScope: Boolean = false
) {
    val scope = rememberCoroutineScope()
    var data by remember { mutableStateOf<Members?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var inviting by remember { mutableStateOf(false) }
    var created by remember { mutableStateOf<CreatedInvite?>(null) }
    var editing by remember { mutableStateOf<MemberRow?>(null) }
    var inviteRole by remember { mutableStateOf<PendingInvite?>(null) }
    var emailOf by remember { mutableStateOf<MemberRow?>(null) }
    var security by remember { mutableStateOf(false) }
    if (security) {
        StaffSecurityScreen(repo, canSignOut, canReset, onBack = { security = false })
        return
    }
    BackHandler(onBack = onBack)

    fun reload() {
        scope.launch { repo.members().onSuccess { data = it }.onFailure { e -> error = e.message } }
    }
    LaunchedEffect(Unit) { reload() }
    var structure by remember { mutableStateOf<Structure?>(null) }
    LaunchedEffect(canScope) { if (canScope) repo.structure().onSuccess { structure = it } }

    if (inviting) {
        InviteDialog(data?.roles.orEmpty().filter { it.canOffer }, onCreate = { role, email, name, days ->
            scope.launch {
                repo.createInvite(role, if (email.isNullOrBlank()) "link" else "email", email?.trim()?.ifBlank { null }, name, days)
                    .onSuccess {
                        inviting = false
                        created = it
                        reload()
                    }
                    .onFailure { e -> error = e.message }
            }
        }, onDismiss = { inviting = false })
    }
    created?.let { CreatedDialog(it, onDismiss = { created = null }) }
    inviteRole?.let { inv ->
        InviteRoleDialog(inv, data?.roles.orEmpty(), onSave = { role ->
            scope.launch {
                repo.changeInviteRole(inv.id, role)
                    .onSuccess {
                        inviteRole = null
                        error = null
                        reload()
                    }
                    .onFailure { e ->
                        inviteRole = null
                        error = e.message
                    }
            }
        }, onDismiss = { inviteRole = null })
    }
    emailOf?.let { m ->
        MemberEmailDialog(m, onSave = { email ->
            repo.setMemberEmail(m.userId, email).onSuccess {
                emailOf = null
                editing = null
                error = null
                reload()
            }.exceptionOrNull()?.message
        }, onDismiss = { emailOf = null })
    }
    editing?.let { m ->
        var practice by remember(m.userId) { mutableStateOf<Map<String, String>?>(null) }
        LaunchedEffect(m.userId) { if (canSeeTraining) repo.practiceProgressOf(m.userId).onSuccess { practice = it } }
        MemberDialog(m, data?.roles.orEmpty(), practice, structure?.takeIf { canScope && it.hasPlaces }, onSave = { role, active, area ->
            scope.launch {
                repo.updateMember(m.userId, role.takeIf { it != m.roleKey }, active.takeIf { it != (m.status == "active") })
                    .mapCatching { if (area != null) repo.memberScopeSave(m.userId, area.branchIds, area.departmentIds).getOrThrow() }
                    .onSuccess {
                        editing = null
                        error = null
                        reload()
                    }
                    .onFailure { e -> error = e.message }
            }
        }, onEmail = if (canScope) ({ emailOf = m }) else null, onDismiss = { editing = null })
    }

    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.members_title), onBack = onBack) {
            if (canSeeSecurity) {
                androidx.compose.material3.IconButton(onClick = { security = true }) {
                    androidx.compose.material3.Icon(AtIcons.ShieldCheck, stringResource(S.string.stsec_title))
                }
            }
            if (canInvite) {
                AtButton(stringResource(S.string.members_invite_short), { inviting = true }, icon = AtIcons.Plus, compact = true)
            }
        }
        val d = data
        LazyColumn(
            Modifier.fillMaxSize(),
            contentPadding = PaddingValues(start = AtSpace.screen, end = AtSpace.screen, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            error?.let { e -> item { Banner(e, c.danger, icon = AtIcons.TriangleAlert) } }
            if (d == null) {
                item { Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() } }
            } else {
                if (d.invites.isNotEmpty()) {
                    item { CapText(stringResource(S.string.members_waiting, d.invites.size), Modifier.padding(start = 4.dp, top = 4.dp)) }
                    item {
                        RowGroup(
                            rows = d.invites.map<PendingInvite, @Composable () -> Unit> { inv ->
                                {
                                    MemberLine(
                                        name = inv.nameHint ?: inv.target ?: stringResource(S.string.members_code_invite),
                                        sub = (d.roles.firstOrNull { it.key == inv.roleKey }?.name ?: inv.roleKey) + " · " +
                                            stringResource(S.string.members_expires, inv.expiresAt.take(10)),
                                        avatar = { Avatar("?", tone = c.neutral) },
                                        onClick = if (canInvite) ({ inviteRole = inv }) else null
                                    ) {
                                        AtButton(
                                            stringResource(S.string.members_revoke),
                                            {
                                                scope.launch {
                                                    repo.revokeInvite(inv.id).onSuccess { reload() }.onFailure { error = it.message }
                                                }
                                            },
                                            kind = ButtonKind.Outline,
                                            compact = true
                                        )
                                    }
                                }
                            }
                        )
                    }
                }
                item {
                    CapText(
                        stringResource(S.string.members_active_n, d.members.count { it.status == "active" }),
                        Modifier.padding(start = 4.dp, top = 4.dp)
                    )
                }
                item {
                    RowGroup(
                        rows = d.members.map<MemberRow, @Composable () -> Unit> { m ->
                            {
                                val name = m.name ?: m.email ?: "—"
                                MemberLine(
                                    name = name + if (m.me) " " + stringResource(S.string.members_you) else "",
                                    sub = listOfNotNull(m.email, if (m.status != "active") stringResource(S.string.members_off) else null)
                                        .joinToString(" · "),
                                    subColor = if (m.status != "active") c.danger.fg else c.textMuted,
                                    avatar = { StaffAvatar(m.userId, name, tone = roleTone(m.roleKey)) },
                                    onClick = if (m.me) null else ({ editing = m })
                                ) { roleName(m)?.let { Pill(it, roleTone(m.roleKey)) } }
                            }
                        }
                    )
                }
            }
        }
    }
}

/** The colour of a role's pill and avatar (mockup #88). */
@Composable
private fun roleTone(key: String) = when (key) {
    "owner" -> At.colors.teal
    "admin" -> At.colors.ai
    "manager", "team_leader" -> At.colors.warn
    "counsellor" -> At.colors.info
    "accounts" -> At.colors.sky
    else -> At.colors.neutral
}

@Composable
private fun MemberLine(
    name: String,
    sub: String,
    avatar: @Composable () -> Unit,
    subColor: androidx.compose.ui.graphics.Color = At.colors.textMuted,
    onClick: (() -> Unit)? = null,
    trailing: @Composable () -> Unit
) {
    Row(
        Modifier
            .fillMaxWidth()
            .let { if (onClick != null) it.clickable(onClick = onClick) else it }
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        avatar()
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(name, style = At.type.name, color = At.colors.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (sub.isNotBlank()) Text(sub, style = At.type.bodySmall, color = subColor, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
        trailing()
    }
}

@Composable
private fun roleName(m: MemberRow): String? =
    if (LocalConfiguration.current.locales[0].language == "bn" && !m.roleNameBn.isNullOrBlank()) m.roleNameBn else m.roleName ?: m.roleKey

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun InviteDialog(roles: List<RoleChoice>, onCreate: (String, String?, String?, Int) -> Unit, onDismiss: () -> Unit) {
    var role by remember { mutableStateOf(roles.firstOrNull { it.key == "counsellor" }?.key ?: roles.lastOrNull()?.key) }
    var email by remember { mutableStateOf("") }
    var name by remember { mutableStateOf("") }
    var days by remember { mutableStateOf(7) }
    AtSheet(
        title = stringResource(S.string.members_invite),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = role != null, onClick = { role?.let { onCreate(it, email, name.ifBlank { null }, days) } }) {
                Text(stringResource(S.string.members_create))
            }
        }
    ) {
        OutlinedTextField(
            value = name,
            onValueChange = {
                name = it.take(120)
            },
            label = { Text(stringResource(S.string.members_name_hint)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        OutlinedTextField(
            value = email,
            onValueChange = {
                email = it.take(254)
            },
            label = { Text(stringResource(S.string.members_email_optional)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        CapText(stringResource(S.string.members_role))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            roles.forEach { r -> FilterChip(role == r.key, onClick = { role = r.key }, label = { Text(r.name) }) }
        }
        CapText(stringResource(S.string.members_valid_for))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf(1, 3, 7, 30).forEach { d ->
                FilterChip(days == d, onClick = { days = d }, label = { Text(stringResource(S.string.members_days, d)) })
            }
        }
        Text(stringResource(S.string.members_invite_hint), style = MaterialTheme.typography.bodySmall)
    }
}

/** The code is shown once; share it by any app (§1.29.2). */
@Composable
private fun CreatedDialog(inv: CreatedInvite, onDismiss: () -> Unit) {
    val context = LocalContext.current
    val text = stringResource(S.string.members_share_text, inv.institutionName.orEmpty(), inv.code)
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(S.string.members_created)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(inv.code, style = MaterialTheme.typography.headlineMedium)
                Text(stringResource(S.string.members_code_once), style = MaterialTheme.typography.bodySmall)
            }
        },
        confirmButton = {
            TextButton(onClick = {
                context.startActivity(
                    Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), null)
                )
            }) { Text(stringResource(S.string.members_share)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_ok)) } }
    )
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun MemberDialog(
    m: MemberRow,
    roles: List<RoleChoice>,
    practice: Map<String, String>?,
    structure: Structure?,
    onSave: (String, Boolean, MemberArea?) -> Unit,
    onEmail: (() -> Unit)?,
    onDismiss: () -> Unit
) {
    var role by remember { mutableStateOf(m.roleKey) }
    var active by remember { mutableStateOf(m.status == "active") }
    val start = MemberArea(m.branchIds.orEmpty(), m.departmentIds.orEmpty())
    var area by remember { mutableStateOf(start) }
    var specific by remember { mutableStateOf(!start.whole) }
    val picked = if (specific) area else MemberArea()
    AtSheet(
        title = m.name ?: m.email ?: "—",
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(
                onClick = { onSave(role, active, picked.takeIf { it != start }) },
                enabled = structure == null || picked.ok(structure)
            ) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        if (onEmail != null) {
            CapText(stringResource(S.string.mem_email))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(m.email ?: "—", modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                AtButton(stringResource(S.string.mem_email_change), onEmail, kind = ButtonKind.Tonal, compact = true)
            }
        }
        CapText(stringResource(S.string.members_role))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            roles.filter { it.canOffer || it.key == m.roleKey }.forEach { r ->
                FilterChip(role == r.key, onClick = { role = r.key }, label = { Text(r.name) })
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(stringResource(S.string.members_active), modifier = Modifier.weight(1f))
            androidx.compose.material3.Switch(active, onCheckedChange = { active = it })
        }
        if (structure != null) {
            MemberAreaPicks(structure, specific, area, onSpecific = { specific = it }, onArea = { area = it })
        }
        practice?.let { done -> PracticeProgress(done) }
    }
}

/** Members → a member → Area (D289): the whole institution, or some branches and departments. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun MemberAreaPicks(
    s: Structure,
    specific: Boolean,
    area: MemberArea,
    onSpecific: (Boolean) -> Unit,
    onArea: (MemberArea) -> Unit
) {
    val c = At.colors
    CapText(stringResource(S.string.mem_area))
    com.sparcleads.atracker.core.ui.Segmented(
        listOf("all" to stringResource(S.string.mem_area_all), "some" to stringResource(S.string.mem_area_some)),
        if (specific) "some" else "all",
        { onSpecific(it == "some") }
    )
    if (!specific) {
        Text(stringResource(S.string.mem_area_all_note), style = At.type.bodySmall, color = c.textMuted)
        return
    }
    val branches = s.branches.filter { it.active || it.id in area.branchIds }
    if (branches.isNotEmpty()) {
        Text(
            stringResource(if (s.settings.staffManyBranches) S.string.mem_area_branches else S.string.mem_area_branch_one),
            style = At.type.bodySmall,
            color = c.textMuted
        )
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            branches.forEach { b ->
                com.sparcleads.atracker.core.ui.FilterPill(
                    b.name,
                    b.id in area.branchIds,
                    { onArea(area.toggleBranch(s, b.id, s.settings.staffManyBranches)) }
                )
            }
        }
    }
    val depts = if (s.settings.useDepartments) {
        s.departments.filter { d ->
            (d.active || d.id in area.departmentIds) && (area.branchIds.isEmpty() || d.branchId == null || d.branchId in area.branchIds)
        }
    } else {
        emptyList()
    }
    if (depts.isNotEmpty()) {
        Text(stringResource(S.string.mem_area_depts), style = At.type.bodySmall, color = c.textMuted)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            depts.forEach { d ->
                val label = if (area.branchIds.size == 1) d.name else listOfNotNull(d.name, s.branch(d.branchId)?.name).joinToString(" · ")
                com.sparcleads.atracker.core.ui.FilterPill(label, d.id in area.departmentIds, { onArea(area.toggleDepartment(d.id)) })
            }
        }
    }
    Text(
        stringResource(if (area.whole) S.string.mem_area_none_picked else S.string.mem_area_result),
        style = At.type.bodySmall,
        color = if (area.whole) c.warn.fg else c.textMuted
    )
}

/** A pending invite's role, changed before it is accepted (`change_invitation_role`, D270). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun InviteRoleDialog(inv: PendingInvite, roles: List<RoleChoice>, onSave: (String) -> Unit, onDismiss: () -> Unit) {
    var role by remember { mutableStateOf(inv.roleKey) }
    AtSheet(
        title = stringResource(S.string.members_invite_role),
        subtitle = inv.nameHint ?: inv.target,
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = role != inv.roleKey, onClick = { onSave(role) }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            roles.filter { it.canOffer || it.key == inv.roleKey }.forEach { r ->
                FilterChip(role == r.key, onClick = { role = r.key }, label = { Text(r.name) })
            }
        }
        Text(stringResource(S.string.members_invite_role_hint), style = MaterialTheme.typography.bodySmall)
    }
}
