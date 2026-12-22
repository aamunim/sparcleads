package com.sparcleads.atracker.feature.auth

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.OtpCode
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.TextButton
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Sign in with a code to the mobile (§1.4, D313): the number, then the six digits. */
@Composable
internal fun SmsSignInForm(vm: BootViewModel, onBack: () -> Unit) {
    var phone by rememberSaveable { mutableStateOf("") }
    var code by remember { mutableStateOf("") }
    var sent by rememberSaveable { mutableStateOf(false) }
    var wait by rememberSaveable { mutableIntStateOf(0) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val texts = mapOf(
        "bad_number" to stringResource(S.string.auth_sms_bad_number),
        "too_many" to stringResource(S.string.auth_sms_too_many),
        "wrong" to stringResource(S.string.auth_sms_wrong),
        "expired" to stringResource(S.string.auth_sms_expired)
    )
    val failed = stringResource(S.string.auth_sms_failed)
    fun send() {
        if (!OtpCode.isMobile(phone)) {
            error = texts["bad_number"]
            return
        }
        busy = true
        error = null
        scope.launch {
            vm.otpLoginSend(phone.trim()).onSuccess { a ->
                // "wait": a code went out moments ago, so the code page is right too
                if (a.ok || a.error == "wait") {
                    sent = true
                    code = ""
                    wait = a.wait ?: 30
                } else {
                    error = texts[a.error] ?: failed
                }
            }.onFailure { error = it.message ?: failed }
            busy = false
        }
    }
    fun verify() {
        busy = true
        error = null
        scope.launch {
            vm.otpLoginVerify(phone.trim(), code).onSuccess { a ->
                if (!a.ok) {
                    error = texts[a.error] ?: failed
                    code = ""
                }
            }.onFailure { error = it.message ?: failed }
            busy = false
        }
    }
    LaunchedEffect(wait) {
        if (wait > 0) {
            delay(1_000)
            wait--
        }
    }
    BackHandler { if (sent) sent = false else onBack() }
    SmsSignInBody(
        phone = phone,
        onPhone = {
            phone = it.take(20)
            error = null
        },
        code = code,
        onCode = {
            val next = OtpCode.clean(it)
            val full = next.length == OtpCode.LENGTH && next != code
            code = next
            // the sixth digit signs in by itself
            if (full && !busy) verify()
        },
        sent = sent,
        wait = wait,
        busy = busy,
        error = error,
        onSend = ::send,
        onVerify = ::verify,
        onChangeNumber = {
            sent = false
            error = null
        },
        onBack = onBack
    )
}

@Composable
internal fun SmsSignInBody(
    phone: String,
    onPhone: (String) -> Unit,
    code: String,
    onCode: (String) -> Unit,
    sent: Boolean,
    wait: Int,
    busy: Boolean,
    error: String?,
    onSend: () -> Unit,
    onVerify: () -> Unit,
    onChangeNumber: () -> Unit,
    onBack: () -> Unit
) {
    AuthPage(
        stringResource(S.string.auth_sms_title),
        if (sent) stringResource(S.string.auth_sms_sent, phone.trim()) else stringResource(S.string.auth_sms_note)
    ) {
        if (!sent) {
            OutlinedTextField(
                value = phone,
                onValueChange = onPhone,
                label = { Text(stringResource(S.string.auth_sms_phone)) },
                placeholder = { Text("01711-000000") },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone, imeAction = ImeAction.Done),
                modifier = Modifier.fillMaxWidth()
            )
            ErrorText(error)
            BusyButton(stringResource(S.string.auth_sms_send), busy, onSend)
            TextButton(onClick = onBack) { Text(stringResource(S.string.auth_sms_password)) }
        } else {
            OutlinedTextField(
                value = code,
                onValueChange = onCode,
                label = { Text(stringResource(S.string.auth_sms_code)) },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword, imeAction = ImeAction.Done),
                modifier = Modifier.fillMaxWidth().semantics { contentType = ContentType.SmsOtpCode }
            )
            ErrorText(error)
            BusyButton(stringResource(S.string.auth_sign_in_button), busy, onVerify)
            if (wait > 0) {
                Text(stringResource(S.string.auth_sms_again_in, wait), style = At.type.bodySmall, color = At.colors.textMuted)
            } else {
                TextButton(onClick = onSend) { Text(stringResource(S.string.auth_sms_again)) }
            }
            TextButton(onClick = onChangeNumber) { Text(stringResource(S.string.auth_sms_change)) }
        }
    }
}
