package com.sparcleads.atracker

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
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
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.TenantRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.StaffMember
import com.sparcleads.atracker.core.model.StaffSecurity
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.StaffAvatar
import com.sparcleads.atracker.core.ui.TextButton
import java.time.Instant
import kotlinx.coroutines.launch

/**
 * Staff security (§1.26, D270): who meets the two-step rule, codes left, devices and last seen; an admin can sign
 * a member out of this institution's devices or reset a lost two-step sign-in (`staff_security`,
 * `sign_out_member`, `reset_member_two_step`).
 */
@Composable
fun StaffSecurityScreen(repo: TenantRepository, canSignOut: Boolean, canReset: Boolean, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var data by remember { mutableStateOf<StaffSecurity?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    // what just happened: devices signed out, or a two-step reset
    var signedOut by remember { mutableStateOf<Int?>(null) }
    var resetOk by remember { mutableStateOf(false) }
    var open by remember { mutableStateOf<StaffMember?>(null) }
    var confirmReset by remember { mutableStateOf<StaffMember?>(null) }
    var busy by remember { mutableStateOf(false) }
    BackHandler(onBack = onBack)

    fun reload() {
        scope.launch { repo.staffSecurity().onSuccess { data = it }.onFailure { error = it.message } }
    }
    LaunchedEffect(Unit) { reload() }

    open?.let { m ->
        StaffMemberSheet(
            m,
            canSignOut = canSignOut,
            canReset = canReset,
            busy = busy,
            onSignOut = {
                busy = true
                scope.launch {
                    repo.signOutMember(m.userId)
                        .onSuccess { n ->
                            signedOut = n
                            resetOk = false
                            error = null
                            open = null
                            reload()
                        }
                        .onFailure {
                            error = it.message
                            open = null
                        }
                    busy = false
                }
            },
            onReset = {
                open = null
                confirmReset = m
            },
            onDismiss = { open = null }
        )
    }
    confirmReset?.let { m ->
        AlertDialog(
            onDismissRequest = { confirmReset = null },
            title = { Text(stringResource(S.string.stsec_reset_confirm, m.name)) },
            text = { Text(stringResource(S.string.stsec_reset_hint)) },
            confirmButton = {
                TextButton(onClick = {
                    confirmReset = null
                    scope.launch {
                        repo.resetMemberTwoStep(m.userId)
                            .onSuccess {
                                resetOk = true
                                signedOut = null
                                error = null
                                reload()
                            }
                            .onFailure { error = it.message }
                    }
                }) { Text(stringResource(S.string.stsec_reset)) }
            },
            dismissButton = { TextButton(onClick = { confirmReset = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }

    Column(Modifier.fillMaxSize().background(At.colors.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.stsec_title), onBack = onBack)
        val message = when {
            resetOk -> stringResource(S.string.stsec_reset_done)
            signedOut != null -> stringResource(S.string.stsec_signed_out, signedOut ?: 0)
            else -> null
        }
        StaffSecurityList(data, Instant.now(), error, message, onMember = { open = it })
    }
}

/** The list itself, kept free of the repository for screenshots. */
@Composable
internal fun StaffSecurityList(data: StaffSecurity?, now: Instant, error: String?, message: String?, onMember: (StaffMember) -> Unit) {
    val c = At.colors
    LazyColumn(
        Modifier.fillMaxSize(),
        contentPadding = PaddingValues(start = AtSpace.screen, end = AtSpace.screen, bottom = 24.dp),
        verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
    ) {
        error?.let { e -> item { Banner(e, c.danger, icon = AtIcons.TriangleAlert) } }
        message?.let { m -> item { Banner(m, c.ok, icon = AtIcons.ShieldCheck) } }
        if (data == null) {
            if (error == null) {
                item { Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() } }
            }
            return@LazyColumn
        }
        if (data.members.isEmpty()) {
            item { Text(stringResource(S.string.stsec_empty), style = At.type.body, color = c.textMuted) }
            return@LazyColumn
        }
        item {
            CapText(stringResource(S.string.stsec_summary, data.meeting, data.total), Modifier.padding(start = 4.dp, top = 4.dp))
        }
        item {
            RowGroup(rows = data.sorted.map<StaffMember, @Composable () -> Unit> { m -> { StaffLine(m, now) { onMember(m) } } })
        }
    }
}

@Composable
private fun StaffLine(m: StaffMember, now: Instant, onClick: () -> Unit) {
    val c = At.colors
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        StaffAvatar(m.userId, m.name.ifBlank { "?" }, tone = if (m.meetsRules) c.neutral else c.danger)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(m.name.ifBlank { "—" }, style = At.type.name, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(staffFacts(m, now), style = At.type.bodySmall, color = c.textMuted, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
        StaffPill(m, now)
    }
}

@Composable
private fun StaffPill(m: StaffMember, now: Instant) {
    val c = At.colors
    val from = m.twoStepRequiredFrom?.let(::parseAt)
    when {
        !m.meetsRules -> Pill(stringResource(S.string.stsec_missing), c.danger)
        from != null && from.isAfter(now) && m.recoveryCodesLeft == 0 ->
            Pill(stringResource(S.string.stsec_due), c.warn)
        else -> Pill(stringResource(S.string.stsec_ok), c.ok)
    }
}

@Composable
private fun staffFacts(m: StaffMember, now: Instant): String = listOfNotNull(
    m.twoStepRequiredFrom?.takeIf { m.meetsRules && m.recoveryCodesLeft == 0 && parseAt(it)?.isAfter(now) == true }
        ?.let { stringResource(S.string.stsec_due_by, it.take(10)) },
    stringResource(S.string.stsec_codes, m.recoveryCodesLeft),
    stringResource(S.string.stsec_devices, m.sessions),
    m.lastSeenAt?.let { stringResource(S.string.stsec_seen, agoText(it, now)) } ?: stringResource(S.string.stsec_never)
).joinToString(" · ")

@Composable
internal fun StaffMemberSheet(
    m: StaffMember,
    canSignOut: Boolean,
    canReset: Boolean,
    busy: Boolean,
    onSignOut: () -> Unit,
    onReset: () -> Unit,
    onDismiss: () -> Unit,
    now: Instant = Instant.now()
) {
    val c = At.colors
    AtSheet(
        title = m.name.ifBlank { "—" },
        onDismiss = onDismiss,
        buttons = { OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_close)) } }
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) { StaffPill(m, now) }
        Text(staffFacts(m, now), style = At.type.body, color = c.text)
        if (m.otherSessions > 0) {
            Text(stringResource(S.string.stsec_other_devices, m.otherSessions), style = At.type.bodySmall, color = c.textMuted)
        }
        if (canSignOut && m.sessions > 0) {
            AtButton(
                stringResource(S.string.stsec_sign_out),
                onSignOut,
                kind = ButtonKind.Outline,
                icon = AtIcons.LogOut,
                enabled = !busy,
                modifier = Modifier.fillMaxWidth()
            )
            Text(stringResource(S.string.stsec_sign_out_hint), style = At.type.caption, color = c.textMuted)
        }
        if (canReset) {
            AtButton(
                stringResource(S.string.stsec_reset),
                onReset,
                kind = ButtonKind.Outline,
                icon = AtIcons.KeyRound,
                enabled = !busy,
                modifier = Modifier.fillMaxWidth()
            )
            Text(stringResource(S.string.stsec_reset_hint), style = At.type.caption, color = c.textMuted)
        }
    }
}

/** A server time ("…Z" or "…+00:00"), or null. */
private fun parseAt(at: String): Instant? = runCatching { java.time.OffsetDateTime.parse(at).toInstant() }.getOrNull()
