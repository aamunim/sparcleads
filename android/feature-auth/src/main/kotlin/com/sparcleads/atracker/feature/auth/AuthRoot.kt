package com.sparcleads.atracker.feature.auth

import android.app.Activity
import android.graphics.drawable.ColorDrawable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.stringResource
import androidx.core.view.WindowCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.sparcleads.atracker.core.data.ThemePrefs
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.BlockReason
import com.sparcleads.atracker.core.model.BootStatus
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.TextButton

/**
 * The root of the app: shows only what the current status allows (§1.7 §1.1). [active] draws the
 * signed-in app once an institution is open.
 */
@Composable
fun AuthRoot(
    vm: BootViewModel,
    onOpenStore: (androidPackage: String?) -> Unit,
    /** Shown from the "no internet" screen, when there is something to do without internet (D319). */
    offline: (@Composable (onClose: () -> Unit) -> Unit)? = null,
    active: @Composable (status: BootStatus.Active, onSwitch: () -> Unit, onSignOut: () -> Unit) -> Unit
) {
    val state by vm.state.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val mode by ThemePrefs.mode(context).collectAsStateWithLifecycle()
    val dark = when (mode) {
        ThemePrefs.DARK -> true
        ThemePrefs.LIGHT -> false
        else -> isSystemInDarkTheme()
    }
    // status and navigation bar icons follow the app's theme, not only the phone's (D223)
    val view = LocalView.current
    SideEffect {
        val window = (view.context as? Activity)?.window ?: return@SideEffect
        window.setBackgroundDrawable(ColorDrawable(if (dark) DARK_WINDOW else LIGHT_WINDOW))
        WindowCompat.getInsetsController(window, view).apply {
            isAppearanceLightStatusBars = !dark
            isAppearanceLightNavigationBars = !dark
        }
    }
    AppTheme(darkTheme = dark, accent = state.brand?.accentColor) {
        AuthContent(vm, state, onOpenStore, offline, active)
    }
}

/** The window behind the app, the same as At.colors.background (also set before the first frame). */
const val LIGHT_WINDOW = 0xFFF4F6FA.toInt()
const val DARK_WINDOW = 0xFF0E1424.toInt()

@Composable
private fun AuthContent(
    vm: BootViewModel,
    state: BootUiState,
    onOpenStore: (androidPackage: String?) -> Unit,
    offline: (@Composable (onClose: () -> Unit) -> Unit)?,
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
    var offlineOpen by remember { mutableStateOf(false) }
    if (status is BootStatus.Error && offlineOpen && offline != null) {
        offline { offlineOpen = false }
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
            if (offline != null) Button(onClick = { offlineOpen = true }) { Text(stringResource(S.string.ev_off_open)) }
            TextButton(onClick = vm::refresh) { Text(stringResource(S.string.common_retry)) }
            TextButton(onClick = vm::signOut) { Text(stringResource(S.string.auth_sign_out)) }
        }
        is BootStatus.MustChangePassword -> ChangePasswordScreen(vm, status.expired)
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
        is BootStatus.NeedsMfa -> MfaScreen(
            vm = vm,
            institutionName = status.institutionName,
            onSwitch = if (state.memberships.size > 1) vm::openSwitcherFromBlocked else null
        )
        is BootStatus.Active -> active(status, vm::openSwitcher, vm::signOut)
    }
}
