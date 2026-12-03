package com.sparcleads.atracker.feature.auth

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.InvitePreview
import com.sparcleads.atracker.core.model.Membership
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.TextButton
import kotlinx.coroutines.launch

private val EMAIL = Regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$")

/** Scrollable column that stays above the keyboard (spec §1.21: fields are never hidden by it). */
@Composable
internal fun AuthPage(title: String, subtitle: String? = null, content: @Composable ColumnScope.() -> Unit) {
    Surface(modifier = Modifier.fillMaxSize()) {
        Column(
            modifier = Modifier
                .safeDrawingPadding()
                .imePadding()
                .verticalScroll(rememberScrollState())
                .padding(24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Text(title, style = MaterialTheme.typography.headlineSmall)
            if (subtitle != null) Text(subtitle, style = MaterialTheme.typography.bodyMedium)
            content()
        }
    }
}

@Composable
internal fun ErrorText(message: String?) {
    if (message.isNullOrBlank()) return
    Text(
        message,
        color = MaterialTheme.colorScheme.error,
        style = MaterialTheme.typography.bodyMedium,
        modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite }
    )
}

@Composable
internal fun BusyButton(label: String, busy: Boolean, onClick: () -> Unit) {
    Button(onClick = onClick, enabled = !busy, modifier = Modifier.fillMaxWidth()) {
        if (busy) CircularProgressIndicator(modifier = Modifier.padding(2.dp), strokeWidth = 2.dp) else Text(label)
    }
}

@Composable
private fun EmailField(value: String, onChange: (String) -> Unit) = OutlinedTextField(
    value = value,
    onValueChange = onChange,
    label = { Text(stringResource(S.string.auth_email)) },
    singleLine = true,
    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email, imeAction = ImeAction.Next),
    modifier = Modifier.fillMaxWidth()
)

@Composable
private fun PasswordField(label: String, value: String, onChange: (String) -> Unit, done: Boolean = false) = OutlinedTextField(
    value = value,
    onValueChange = onChange,
    label = { Text(label) },
    singleLine = true,
    visualTransformation = PasswordVisualTransformation(),
    keyboardOptions = KeyboardOptions(
        keyboardType = KeyboardType.Password,
        imeAction = if (done) ImeAction.Done else ImeAction.Next
    ),
    modifier = Modifier.fillMaxWidth()
)

@Composable
fun LoadingScreen() {
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        CircularProgressIndicator()
    }
}

/** Generic message screen: errors, waiting, blocked institutions. */
@Composable
fun MessageScreen(title: String, body: String, actions: @Composable ColumnScope.() -> Unit) {
    AuthPage(title = title, subtitle = body) { actions() }
}

@Composable
fun SignInScreen(vm: BootViewModel) {
    var mode by rememberSaveable { mutableStateOf("sign_in") }
    when (mode) {
        "sign_up" -> SignUpForm(vm, onBack = { mode = "sign_in" })
        "reset" -> ResetForm(vm, onBack = { mode = "sign_in" })
        else -> SignInForm(vm, onSignUp = { mode = "sign_up" }, onForgot = { mode = "reset" })
    }
}

@Composable
private fun SignInForm(vm: BootViewModel, onSignUp: () -> Unit, onForgot: () -> Unit) {
    var email by rememberSaveable { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val badEmail = stringResource(S.string.auth_error_email)
    AuthPage(stringResource(S.string.auth_sign_in_title), stringResource(S.string.auth_sign_in_subtitle)) {
        EmailField(email) { email = it }
        PasswordField(stringResource(S.string.auth_password), password, { password = it }, done = true)
        ErrorText(error)
        BusyButton(stringResource(S.string.auth_sign_in_button), busy) {
            if (!EMAIL.matches(email.trim())) {
                error = badEmail
                return@BusyButton
            }
            busy = true
            error = null
            scope.launch {
                vm.signIn(email, password).onFailure { error = it.message }
                busy = false
            }
        }
        TextButton(onClick = onForgot) { Text(stringResource(S.string.auth_forgot_password)) }
        HorizontalDivider()
        OutlinedButton(onClick = onSignUp, modifier = Modifier.fillMaxWidth()) {
            Text(stringResource(S.string.auth_create_account))
        }
    }
}

@Composable
private fun SignUpForm(vm: BootViewModel, onBack: () -> Unit) {
    var name by rememberSaveable { mutableStateOf("") }
    var email by rememberSaveable { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var done by rememberSaveable { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val errName = stringResource(S.string.auth_error_name)
    val errEmail = stringResource(S.string.auth_error_email)
    val errShort = stringResource(S.string.auth_error_password_short)
    AuthPage(stringResource(S.string.auth_sign_up_title), stringResource(S.string.auth_sign_up_note)) {
        if (done) {
            Text(stringResource(S.string.auth_sign_up_done))
        } else {
            OutlinedTextField(
                value = name,
                onValueChange = { name = it },
                label = { Text(stringResource(S.string.auth_full_name)) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
            EmailField(email) { email = it }
            PasswordField(stringResource(S.string.auth_password), password, { password = it }, done = true)
            Text(stringResource(S.string.auth_new_password_hint), style = MaterialTheme.typography.bodySmall)
            ErrorText(error)
            BusyButton(stringResource(S.string.auth_sign_up_button), busy) {
                error = when {
                    name.isBlank() -> errName
                    !EMAIL.matches(email.trim()) -> errEmail
                    password.length < 8 -> errShort
                    else -> null
                }
                if (error != null) return@BusyButton
                busy = true
                scope.launch {
                    vm.signUp(name, email, password).onSuccess { done = true }.onFailure { error = it.message }
                    busy = false
                }
            }
        }
        TextButton(onClick = onBack) { Text(stringResource(S.string.auth_back)) }
    }
}

@Composable
private fun ResetForm(vm: BootViewModel, onBack: () -> Unit) {
    var email by rememberSaveable { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var sent by rememberSaveable { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val errEmail = stringResource(S.string.auth_error_email)
    AuthPage(stringResource(S.string.auth_reset_title), stringResource(S.string.auth_reset_note)) {
        if (sent) {
            // The same answer whether or not the account exists (§1.7 §1.3 additions).
            Text(stringResource(S.string.auth_reset_done))
        } else {
            EmailField(email) { email = it }
            ErrorText(error)
            BusyButton(stringResource(S.string.auth_reset_button), busy) {
                if (!EMAIL.matches(email.trim())) {
                    error = errEmail
                    return@BusyButton
                }
                busy = true
                scope.launch {
                    vm.sendPasswordReset(email)
                    sent = true
                    busy = false
                }
            }
        }
        TextButton(onClick = onBack) { Text(stringResource(S.string.auth_back)) }
    }
}

@Composable
fun ChangePasswordScreen(vm: BootViewModel) {
    var first by remember { mutableStateOf("") }
    var second by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val errShort = stringResource(S.string.auth_error_password_short)
    val errMatch = stringResource(S.string.auth_error_password_match)
    AuthPage(stringResource(S.string.auth_change_password_title), stringResource(S.string.auth_change_password_note)) {
        PasswordField(stringResource(S.string.auth_new_password), first, { first = it })
        PasswordField(stringResource(S.string.auth_new_password_again), second, { second = it }, done = true)
        ErrorText(error)
        BusyButton(stringResource(S.string.auth_save_password), busy) {
            error = when {
                first.length < 8 -> errShort
                first != second -> errMatch
                else -> null
            }
            if (error != null) return@BusyButton
            busy = true
            scope.launch {
                vm.changePassword(first).onFailure { error = it.message }
                busy = false
            }
        }
        TextButton(onClick = vm::signOut) { Text(stringResource(S.string.auth_sign_out)) }
    }
}

/** No membership yet: type an invite code (§1.29.4). */
@Composable
fun NoInstitutionScreen(vm: BootViewModel) {
    var code by rememberSaveable { mutableStateOf("") }
    var preview by remember { mutableStateOf<InvitePreview?>(null) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val invalid = stringResource(S.string.invite_not_valid)
    var creating by rememberSaveable { mutableStateOf(false) }
    val current = preview
    if (current != null) {
        JoinCard(vm, current, token = null, code = InviteLinks.normaliseCode(code), onBack = { preview = null })
        return
    }
    if (creating) {
        CreateInstitutionScreen(vm, onBack = { creating = false })
        return
    }
    AuthPage(stringResource(S.string.boot_no_institution_title), stringResource(S.string.boot_no_institution_body)) {
        OutlinedTextField(
            value = code,
            onValueChange = { code = it.take(12) },
            label = { Text(stringResource(S.string.invite_code_label)) },
            placeholder = { Text(stringResource(S.string.invite_code_hint)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        ErrorText(error)
        BusyButton(stringResource(S.string.invite_check), busy) {
            val normalised = InviteLinks.normaliseCode(code)
            if (normalised == null) {
                error = invalid
                return@BusyButton
            }
            busy = true
            error = null
            scope.launch {
                vm.previewInvite(null, normalised)
                    .onSuccess { if (it.state == "not_found") error = invalid else preview = it }
                    .onFailure { error = it.message }
                busy = false
            }
        }
        TextButton(onClick = vm::refresh) { Text(stringResource(S.string.boot_check_again)) }
        OutlinedButton(onClick = { creating = true }, modifier = Modifier.fillMaxWidth()) {
            Text(stringResource(S.string.create_institution))
        }
        TextButton(onClick = vm::signOut) { Text(stringResource(S.string.auth_sign_out)) }
    }
}

/** Opened from an invite link (token) or after checking a typed code. */
@Composable
fun JoinScreen(vm: BootViewModel, token: String) {
    var preview by remember(token) { mutableStateOf<InvitePreview?>(null) }
    var error by remember(token) { mutableStateOf<String?>(null) }
    LaunchedEffect(token) {
        vm.previewInvite(token, null).onSuccess { preview = it }.onFailure { error = it.message }
    }
    val current = preview
    when {
        current != null -> JoinCard(vm, current, token = token, code = null, onBack = vm::dismissInvite)
        error != null -> MessageScreen(stringResource(S.string.boot_error_title), error.orEmpty()) {
            TextButton(onClick = vm::dismissInvite) { Text(stringResource(S.string.auth_back)) }
        }
        else -> LoadingScreen()
    }
}

@Composable
private fun JoinCard(vm: BootViewModel, preview: InvitePreview, token: String?, code: String?, onBack: () -> Unit) {
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val inviter = preview.inviterName ?: "—"
    val institution = preview.institutionName.orEmpty()
    val bangla = LocalConfiguration.current.locales[0].language == "bn"
    val role = (if (bangla) preview.roleNameBn else preview.roleNameEn) ?: preview.roleNameEn.orEmpty()
    val stateMessage = when (preview.state) {
        "expired" -> stringResource(S.string.invite_expired, inviter)
        "revoked", "not_found" -> stringResource(S.string.invite_not_valid)
        "used" -> stringResource(S.string.invite_used, inviter)
        "institution_unavailable" -> stringResource(S.string.invite_unavailable)
        else -> null
    }
    AuthPage(stringResource(S.string.invite_title, institution), stringResource(S.string.invite_body, inviter, role)) {
        when {
            preview.alreadyMember -> Text(stringResource(S.string.invite_already_member, institution))
            stateMessage != null -> ErrorText(stateMessage)
            else -> {
                ErrorText(error)
                BusyButton(stringResource(S.string.invite_join), busy) {
                    busy = true
                    error = null
                    scope.launch {
                        vm.acceptInvite(token, code)
                            .onSuccess { r -> if (r.error != null) error = r.error }
                            .onFailure { error = it.message }
                        busy = false
                    }
                }
            }
        }
        TextButton(onClick = onBack) { Text(stringResource(S.string.auth_back)) }
    }
}

/** The switcher (§1.29.5): one row per institution with its role and status. */
@Composable
fun ChooseInstitutionScreen(
    memberships: List<Membership>,
    currentId: String?,
    onChoose: (String) -> Unit,
    onClose: (() -> Unit)?,
    onSignOut: () -> Unit
) {
    AuthPage(stringResource(S.string.switcher_title)) {
        memberships.forEach { m ->
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable { onChoose(m.institutionId) }
                    .padding(vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(Modifier.weight(1f)) {
                    Text(m.name, style = MaterialTheme.typography.titleMedium)
                    Text(m.roleKey, style = MaterialTheme.typography.bodySmall)
                }
                when (m.institutionStatus) {
                    "read_only" -> Text(stringResource(S.string.switcher_read_only), style = MaterialTheme.typography.labelMedium)
                    "suspended" -> Text(stringResource(S.string.switcher_suspended), style = MaterialTheme.typography.labelMedium)
                }
                if (m.institutionId == currentId) Text("  ✓")
            }
            HorizontalDivider()
        }
        if (onClose != null) TextButton(onClick = onClose) { Text(stringResource(S.string.auth_back)) }
        TextButton(onClick = onSignOut) { Text(stringResource(S.string.auth_sign_out)) }
    }
}
