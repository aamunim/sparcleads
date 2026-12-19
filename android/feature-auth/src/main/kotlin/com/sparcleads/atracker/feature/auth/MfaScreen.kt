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
import com.sparcleads.atracker.core.model.MfaMethods
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.TextButton
import com.sparcleads.atracker.shared.BdMobile
import kotlinx.coroutines.launch

/**
 * Two-step sign-in for an institution that requires it (§1.26 §3): the code of a verified
 * authenticator, or setting one up, a code by email or SMS (D247), or a recovery code.
 */
@Composable
fun MfaScreen(vm: BootViewModel, institutionName: String, onSwitch: (() -> Unit)?) {
    var factorId by remember { mutableStateOf<String?>(null) }
    var setup by remember { mutableStateOf<TotpSetup?>(null) }
    var methods by remember { mutableStateOf(MfaMethods()) }
    var loaded by remember { mutableStateOf(false) }
    // app, recovery, email or sms
    var mode by remember { mutableStateOf("app") }
    var sentTo by remember { mutableStateOf<String?>(null) }
    var code by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val res = context.resources
    val wrongCode = stringResource(S.string.mfa_wrong_code)

    suspend fun beginApp() {
        if (factorId == null && setup == null) vm.startAuthenticator().onSuccess { setup = it }.onFailure { error = it.message }
    }

    LaunchedEffect(Unit) {
        methods = vm.mfaMethods().getOrNull() ?: MfaMethods()
        val verified = vm.verifiedAuthenticator().getOrNull()
        when {
            verified != null -> factorId = verified
            // an authenticator is offered, or nothing else is ready (so nobody is locked out)
            methods.authenticator || (!methods.email.usable && !methods.sms.usable) -> beginApp()
            methods.email.usable -> mode = "email"
            else -> mode = "sms"
        }
        loaded = true
    }
    if (!loaded) {
        LoadingScreen()
        return
    }

    fun switchTo(next: String) {
        mode = next
        code = ""
        error = null
        sentTo = null
        if (next == "app") scope.launch { beginApp() }
    }

    val byCode = mode == "email" || mode == "sms"
    val way = if (mode == "email") methods.email else methods.sms
    val intro = when {
        mode == "recovery" -> stringResource(S.string.mfa_use_recovery)
        byCode && sentTo != null -> stringResource(S.string.mfa_sent, sentTo.orEmpty())
        byCode -> stringResource(S.string.mfa_send_intro, way.to.orEmpty())
        setup != null -> stringResource(S.string.mfa_setup_intro, institutionName)
        else -> stringResource(S.string.mfa_enter_code, institutionName)
    }
    AuthPage(stringResource(S.string.boot_mfa_title), intro) {
        val currentSetup = setup
        if (mode == "app" && currentSetup != null) {
            OutlinedButton(onClick = {
                runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(currentSetup.uri))) }
            }) { Text(stringResource(S.string.mfa_open_app)) }
            SelectionContainer {
                Text(stringResource(S.string.mfa_setup_key, currentSetup.secret.chunked(4).joinToString(" ")))
            }
        }
        if (byCode) {
            OutlinedButton(onClick = {
                busy = true
                error = null
                scope.launch {
                    vm.sendCode(mode)
                        .onSuccess { (to, err) ->
                            if (to != null) {
                                sentTo = to
                            } else {
                                error = res.getString(if (err == "too_many") S.string.mfa_too_many else S.string.mfa_not_ready)
                            }
                        }
                        .onFailure { error = it.message }
                    busy = false
                }
            }, enabled = !busy) { Text(stringResource(if (sentTo == null) S.string.mfa_send else S.string.mfa_send_again)) }
        }
        if (!byCode || sentTo != null) {
            val recovery = mode == "recovery"
            OutlinedTextField(
                value = code,
                onValueChange = { v -> code = if (recovery) v.take(11) else BdMobile.toAsciiDigits(v).filter { it.isDigit() }.take(6) },
                label = { Text(stringResource(if (recovery) S.string.mfa_recovery_label else S.string.mfa_code_label)) },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = if (recovery) KeyboardType.Ascii else KeyboardType.NumberPassword),
                modifier = Modifier.fillMaxWidth()
            )
        }
        ErrorText(error)
        if (!byCode || sentTo != null) {
            BusyButton(stringResource(S.string.mfa_verify), busy) {
                busy = true
                error = null
                scope.launch {
                    when (mode) {
                        "recovery" -> vm.useRecoveryCode(code).onSuccess { left ->
                            if (left ==
                                null
                            ) {
                                error = wrongCode
                            }
                        }.onFailure { error = it.message }
                        "email", "sms" -> vm.verifySentCode(code)
                            .onSuccess { err ->
                                error = when (err) {
                                    null -> null
                                    "expired" -> res.getString(S.string.mfa_code_expired)
                                    "locked" -> res.getString(S.string.mfa_code_locked)
                                    else -> wrongCode
                                }
                            }
                            .onFailure { error = it.message }
                        else -> {
                            val id = factorId ?: setup?.factorId
                            if (id != null) vm.verifyCode(id, code).onFailure { error = wrongCode }
                        }
                    }
                    busy = false
                }
            }
        }
        // the other ways
        if (mode != "app" && (factorId != null || methods.authenticator)) {
            TextButton(onClick = { switchTo("app") }) { Text(stringResource(S.string.mfa_use_app)) }
        }
        if (mode != "email" && methods.email.usable) {
            TextButton(onClick = { switchTo("email") }) { Text(stringResource(S.string.mfa_by_email)) }
        }
        if (mode != "sms" && methods.sms.usable) {
            TextButton(onClick = { switchTo("sms") }) { Text(stringResource(S.string.mfa_by_sms)) }
        }
        if (mode != "recovery") TextButton(onClick = { switchTo("recovery") }) { Text(stringResource(S.string.mfa_use_recovery)) }
        if (onSwitch != null) TextButton(onClick = onSwitch) { Text(stringResource(S.string.switcher_switch)) }
        TextButton(onClick = vm::signOut) { Text(stringResource(S.string.auth_sign_out)) }
    }
}
