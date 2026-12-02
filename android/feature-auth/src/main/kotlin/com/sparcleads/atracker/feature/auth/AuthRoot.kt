package com.sparcleads.atracker.feature.auth

import androidx.compose.material3.Button
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.res.stringResource
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.BlockReason
import com.sparcleads.atracker.core.model.BootStatus
import com.sparcleads.atracker.core.ui.AppTheme

/**
 * The root of the app: shows only what the current status allows (§1.7 §1.1). [active] draws the
 * signed-in app once an institution is open.
 */
@Composable
fun AuthRoot(
    vm: BootViewModel,
    onOpenStore: (androidPackage: String?) -> Unit,
    active: @Composable (status: BootStatus.Active, onSwitch: () -> Unit, onSignOut: () -> Unit) -> Unit
) {
    val state by vm.state.collectAsStateWithLifecycle()
    AppTheme(accent = state.brand?.accentColor) {
        AuthContent(vm, state, onOpenStore, active)
    }
}

@Composable
private fun AuthContent(
    vm: BootViewModel,
    state: BootUiState,
    onOpenStore: (androidPackage: String?) -> Unit,
    active: @Composable (status: BootStatus.Active, onSwitch: () -> Unit, onSignOut: () -> Unit) -> Unit
) {
    if (state.notConfigured) {
        MessageScreen(stringResource(S.string.boot_error_title), stringResource(S.string.boot_not_configured)) {}
        return
    }
    val status = state.status
    val invite = state.pendingInviteToken
    val signedIn = status !is BootStatus.Loading && status !is BootStatus.SignedOut && status !is BootStatus.Error
    if (invite != null && signedIn && status !is BootStatus.MustChangePassword) {
        JoinScreen(vm, invite)
        return
    }
    if (state.switcherOpen && status is BootStatus.Active) {
        ChooseInstitutionScreen(state.memberships, status.bootstrap.institution.id, vm::choose, vm::closeSwitcher, vm::signOut)
        return
    }
    when (status) {
        BootStatus.Loading -> LoadingScreen()
        is BootStatus.UpdateRequired -> MessageScreen(
            stringResource(S.string.update_required_title),
            stringResource(S.string.update_required_body)
        ) {
            Button(onClick = { onOpenStore(status.androidPackage) }) { Text(stringResource(S.string.update_required_button)) }
        }
        BootStatus.SignedOut -> SignInScreen(vm)
        is BootStatus.Error -> MessageScreen(
            stringResource(S.string.boot_error_title),
            status.message?.takeIf { it.isNotBlank() } ?: stringResource(S.string.boot_error_default)
        ) {
            TextButton(onClick = vm::refresh) { Text(stringResource(S.string.common_retry)) }
            TextButton(onClick = vm::signOut) { Text(stringResource(S.string.auth_sign_out)) }
        }
        BootStatus.MustChangePassword -> ChangePasswordScreen(vm)
        BootStatus.NoInstitution -> NoInstitutionScreen(vm)
        is BootStatus.PendingApproval -> MessageScreen(
            stringResource(S.string.boot_pending_title),
            stringResource(S.string.boot_pending_body, status.institutionNames.joinToString())
        ) {
            TextButton(onClick = vm::refresh) { Text(stringResource(S.string.boot_check_again)) }
            TextButton(onClick = vm::signOut) { Text(stringResource(S.string.auth_sign_out)) }
        }
        is BootStatus.ChooseInstitution -> ChooseInstitutionScreen(status.memberships, null, vm::choose, null, vm::signOut)
        is BootStatus.InstitutionBlocked -> MessageScreen(
            status.institutionName,
            when (status.reason) {
                BlockReason.SUSPENDED -> stringResource(S.string.boot_blocked_suspended, status.institutionName)
                BlockReason.BEING_CLOSED -> stringResource(S.string.boot_blocked_closing, status.institutionName)
                BlockReason.DELETED -> stringResource(S.string.boot_blocked_deleted, status.institutionName)
            }
        ) {
            if (status.canSwitch) TextButton(onClick = vm::openSwitcherFromBlocked) { Text(stringResource(S.string.switcher_switch)) }
            TextButton(onClick = vm::signOut) { Text(stringResource(S.string.auth_sign_out)) }
        }
        is BootStatus.NeedsMfa -> MessageScreen(
            stringResource(S.string.boot_mfa_title),
            stringResource(S.string.boot_mfa_body, status.institutionName)
        ) {
            if (state.memberships.size >
                1
            ) {
                TextButton(onClick = vm::openSwitcherFromBlocked) { Text(stringResource(S.string.switcher_switch)) }
            }
            TextButton(onClick = vm::signOut) { Text(stringResource(S.string.auth_sign_out)) }
        }
        is BootStatus.Active -> active(status, vm::openSwitcher, vm::signOut)
    }
}
