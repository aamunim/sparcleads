package com.sparcleads.atracker

import android.content.Intent
import androidx.activity.compose.BackHandler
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExtendedFloatingActionButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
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
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.TenantRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.CreatedInvite
import com.sparcleads.atracker.core.model.MemberRow
import com.sparcleads.atracker.core.model.Members
import com.sparcleads.atracker.core.model.RoleChoice
import com.sparcleads.atracker.core.ui.BackButton
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.TextButton
import kotlinx.coroutines.launch

/**
 * Members (§1.29.3, §1.7): who is in the institution, pending invitations, and inviting someone
 * by a code / link (phone invites wait for the SMS provider, D21). Role changes and switching off
 * follow the server's membership rules.
 */
@Composable
fun MembersScreen(repo: TenantRepository, canInvite: Boolean, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var data by remember { mutableStateOf<Members?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var inviting by remember { mutableStateOf(false) }
    var created by remember { mutableStateOf<CreatedInvite?>(null) }
    var editing by remember { mutableStateOf<MemberRow?>(null) }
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
    editing?.let { m ->
        MemberDialog(m, data?.roles.orEmpty(), onSave = { role, active ->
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

    Surface(Modifier.fillMaxSize()) {
        Box(Modifier.safeDrawingPadding().fillMaxSize()) {
            Column(Modifier.fillMaxSize()) {
                Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    BackButton(onBack)
                    Text(stringResource(S.string.members_title), style = MaterialTheme.typography.titleLarge)
                }
                error?.let { Text(it, color = MaterialTheme.colorScheme.error, modifier = Modifier.padding(horizontal = 16.dp)) }
                val d = data
                if (d == null) {
                    CircularProgressIndicator(Modifier.padding(24.dp))
                } else {
                    LazyColumn(Modifier.fillMaxSize()) {
                        items(d.members, key = { it.userId }) { m ->
                            Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp)) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Column(Modifier.weight(1f)) {
                                        Text((m.name ?: m.email ?: "—") + if (m.me) " " + stringResource(S.string.members_you) else "")
                                        Text(
                                            listOfNotNull(
                                                roleName(m),
                                                m.email,
                                                if (m.status !=
                                                    "active"
                                                ) {
                                                    stringResource(S.string.members_off)
                                                } else {
                                                    null
                                                }
                                            )
                                                .joinToString(" · "),
                                            style = MaterialTheme.typography.bodySmall
                                        )
                                    }
                                    if (!m.me) TextButton(onClick = { editing = m }) { Text(stringResource(S.string.next_change)) }
                                }
                            }
                            HorizontalDivider()
                        }
                        if (d.invites.isNotEmpty()) {
                            item {
                                Text(
                                    stringResource(S.string.members_pending),
                                    style = MaterialTheme.typography.labelMedium,
                                    modifier = Modifier.padding(16.dp, 12.dp, 16.dp, 4.dp)
                                )
                            }
                            items(d.invites, key = { it.id }) { inv ->
                                Row(
                                    Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Column(Modifier.weight(1f)) {
                                        Text(inv.nameHint ?: inv.target ?: stringResource(S.string.members_code_invite))
                                        Text(
                                            (d.roles.firstOrNull { it.key == inv.roleKey }?.name ?: inv.roleKey) + " · " +
                                                stringResource(S.string.members_expires, inv.expiresAt.take(10)),
                                            style = MaterialTheme.typography.bodySmall
                                        )
                                    }
                                    TextButton(onClick = { scope.launch { repo.revokeInvite(inv.id).onSuccess { reload() } } }) {
                                        Text(stringResource(S.string.members_revoke))
                                    }
                                }
                                HorizontalDivider()
                            }
                        }
                        item { Box(Modifier.padding(48.dp)) }
                    }
                }
            }
            if (canInvite) {
                ExtendedFloatingActionButton(onClick = { inviting = true }, modifier = Modifier.align(Alignment.BottomEnd).padding(16.dp)) {
                    Text("＋ " + stringResource(S.string.members_invite))
                }
            }
        }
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
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(S.string.members_invite)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(value = name, onValueChange = {
                    name = it.take(120)
                }, label = { Text(stringResource(S.string.members_name_hint)) }, singleLine = true)
                OutlinedTextField(value = email, onValueChange = {
                    email = it.take(254)
                }, label = { Text(stringResource(S.string.members_email_optional)) }, singleLine = true)
                Text(stringResource(S.string.members_role), style = MaterialTheme.typography.labelMedium)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    roles.forEach { r -> FilterChip(role == r.key, onClick = { role = r.key }, label = { Text(r.name) }) }
                }
                Text(stringResource(S.string.members_valid_for), style = MaterialTheme.typography.labelMedium)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    listOf(1, 3, 7, 30).forEach { d ->
                        FilterChip(days == d, onClick = { days = d }, label = { Text(stringResource(S.string.members_days, d)) })
                    }
                }
                Text(stringResource(S.string.members_invite_hint), style = MaterialTheme.typography.bodySmall)
            }
        },
        confirmButton = {
            Button(enabled = role != null, onClick = { role?.let { onCreate(it, email, name.ifBlank { null }, days) } }) {
                Text(stringResource(S.string.members_create))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) } }
    )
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
private fun MemberDialog(m: MemberRow, roles: List<RoleChoice>, onSave: (String, Boolean) -> Unit, onDismiss: () -> Unit) {
    var role by remember { mutableStateOf(m.roleKey) }
    var active by remember { mutableStateOf(m.status == "active") }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(m.name ?: m.email ?: "—") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(stringResource(S.string.members_role), style = MaterialTheme.typography.labelMedium)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    roles.filter { it.canOffer || it.key == m.roleKey }.forEach { r ->
                        FilterChip(role == r.key, onClick = { role = r.key }, label = { Text(r.name) })
                    }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(S.string.members_active), modifier = Modifier.weight(1f))
                    androidx.compose.material3.Switch(active, onCheckedChange = { active = it })
                }
            }
        },
        confirmButton = { Button(onClick = { onSave(role, active) }) { Text(stringResource(S.string.common_save)) } },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) } }
    )
}
