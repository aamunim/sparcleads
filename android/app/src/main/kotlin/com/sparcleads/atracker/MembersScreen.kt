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
import com.sparcleads.atracker.core.model.MemberRow
import com.sparcleads.atracker.core.model.Members
import com.sparcleads.atracker.core.model.PendingInvite
import com.sparcleads.atracker.core.model.RoleChoice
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
    canSeeTraining: Boolean = false
) {
    val scope = rememberCoroutineScope()
    var data by remember { mutableStateOf<Members?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var inviting by remember { mutableStateOf(false) }
    var created by remember { mutableStateOf<CreatedInvite?>(null) }
    var editing by remember { mutableStateOf<MemberRow?>(null) }
    var inviteRole by remember { mutableStateOf<PendingInvite?>(null) }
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
    editing?.let { m ->
        var practice by remember(m.userId) { mutableStateOf<Map<String, String>?>(null) }
        LaunchedEffect(m.userId) { if (canSeeTraining) repo.practiceProgressOf(m.userId).onSuccess { practice = it } }
        MemberDialog(m, data?.roles.orEmpty(), practice, onSave = { role, active ->
            scope.launch {
                repo.updateMember(m.userId, role.takeIf { it != m.roleKey }, active.takeIf { it != (m.status == "active") })
                    .onSuccess {
                        editing = null
                        error = null
                        reload()
                    }
                    .onFailure { e -> error = e.message }
            }
        }, onDismiss = { editing = null })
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
                                            { scope.launch { repo.revokeInvite(inv.id).onSuccess { reload() } } },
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
                                    avatar = { Avatar(name, tone = roleTone(m.roleKey), letters = 2) },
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
    onSave: (String, Boolean) -> Unit,
    onDismiss: () -> Unit
) {
    var role by remember { mutableStateOf(m.roleKey) }
    var active by remember { mutableStateOf(m.status == "active") }
    AtSheet(
        title = m.name ?: m.email ?: "—",
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(onClick = { onSave(role, active) }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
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
        practice?.let { done -> PracticeProgress(done) }
    }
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
