package com.sparcleads.atracker.feature.auth

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import com.sparcleads.atracker.core.data.TotpSetup
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.TextButton
import com.sparcleads.atracker.shared.BdMobile
import kotlinx.coroutines.launch

/**
 * Two-step sign-in for an institution that requires it (§1.26 §3): the code of a verified
 * authenticator, or setting one up, or a recovery code.
 */
@Composable
fun MfaScreen(vm: BootViewModel, institutionName: String, onSwitch: (() -> Unit)?) {
    var factorId by remember { mutableStateOf<String?>(null) }
    var setup by remember { mutableStateOf<TotpSetup?>(null) }
    var loaded by remember { mutableStateOf(false) }
    var recovery by remember { mutableStateOf(false) }
    var code by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val wrongCode = stringResource(S.string.mfa_wrong_code)

    LaunchedEffect(Unit) {
        val verified = vm.verifiedAuthenticator().getOrNull()
        if (verified != null) {
            factorId = verified
        } else {
            vm.startAuthenticator().onSuccess { setup = it }.onFailure { error = it.message }
        }
        loaded = true
    }
    if (!loaded) {
        LoadingScreen()
        return
    }

    val intro = when {
        recovery -> stringResource(S.string.mfa_use_recovery)
        setup != null -> stringResource(S.string.mfa_setup_intro, institutionName)
        else -> stringResource(S.string.mfa_enter_code, institutionName)
    }
    AuthPage(stringResource(S.string.boot_mfa_title), intro) {
        val currentSetup = setup
        if (!recovery && currentSetup != null) {
            OutlinedButton(onClick = {
                runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(currentSetup.uri))) }
            }) { Text(stringResource(S.string.mfa_open_app)) }
            SelectionContainer {
                Text(stringResource(S.string.mfa_setup_key, currentSetup.secret.chunked(4).joinToString(" ")))
            }
        }
        OutlinedTextField(
            value = code,
            onValueChange = { v -> code = if (recovery) v.take(11) else BdMobile.toAsciiDigits(v).filter { it.isDigit() }.take(6) },
            label = { Text(stringResource(if (recovery) S.string.mfa_recovery_label else S.string.mfa_code_label)) },
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = if (recovery) KeyboardType.Ascii else KeyboardType.NumberPassword),
            modifier = Modifier.fillMaxWidth()
        )
        ErrorText(error)
        BusyButton(stringResource(S.string.mfa_verify), busy) {
            busy = true
            error = null
            scope.launch {
                if (recovery) {
                    vm.useRecoveryCode(code).onSuccess { left -> if (left == null) error = wrongCode }.onFailure { error = it.message }
                } else {
                    val id = factorId ?: setup?.factorId
                    if (id != null) vm.verifyCode(id, code).onFailure { error = wrongCode }
                }
                busy = false
            }
        }
        TextButton(onClick = {
            recovery = !recovery
            code = ""
            error = null
        }) { Text(stringResource(if (recovery) S.string.mfa_use_app else S.string.mfa_use_recovery)) }
        if (onSwitch != null) TextButton(onClick = onSwitch) { Text(stringResource(S.string.switcher_switch)) }
        TextButton(onClick = vm::signOut) { Text(stringResource(S.string.auth_sign_out)) }
    }
}
