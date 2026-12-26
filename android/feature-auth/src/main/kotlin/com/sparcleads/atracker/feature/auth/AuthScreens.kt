package com.sparcleads.atracker.feature.auth

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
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
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.InvitePreview
import com.sparcleads.atracker.core.model.Membership
import com.sparcleads.atracker.core.ui.AppMark
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Avatar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.TextButton
import kotlinx.coroutines.launch

private val EMAIL = Regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$")

/**
 * Scrollable column that stays above the keyboard (spec §1.21: fields are never hidden by it).
 * Mockup #1: the app's mark, a centred title, then the form in a white card. [brand] shows the mark.
 */
@Composable
internal fun AuthPage(title: String, subtitle: String? = null, brand: Boolean = false, content: @Composable ColumnScope.() -> Unit) {
    val c = At.colors
    Surface(modifier = Modifier.fillMaxSize(), color = c.background) {
        Column(Modifier.fillMaxSize()) {
            // every page gets the app header; the sign-in style pages show the big mark instead (D223)
            if (!brand) {
                Box(Modifier.fillMaxWidth().background(c.surface).statusBarsPadding()) {
                    AtTopBar(
                        stringResource(S.string.app_name),
                        leading = { AppMark(32.dp, c.primary, c.onPrimary) }
                    )
                }
            }
            AuthBody(title, subtitle, brand, content)
        }
    }
}

@Composable
private fun AuthBody(title: String, subtitle: String?, brand: Boolean, content: @Composable ColumnScope.() -> Unit) {
    val c = At.colors
    // with the header above, the status bar is already taken care of
    val insets = if (brand) {
        WindowInsets.safeDrawing
    } else {
        WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal + WindowInsetsSides.Bottom)
    }
    Column(
        modifier = Modifier
            .windowInsetsPadding(insets)
            .imePadding()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = 24.dp, vertical = if (brand) 32.dp else 24.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        if (brand) AppMark(72.dp, c.primary, c.onPrimary, Modifier.padding(top = 24.dp, bottom = 8.dp))
        Text(
            title,
            style = if (brand) At.type.title.copy(fontSize = 26.sp, lineHeight = 32.sp) else At.type.title,
            color = c.text,
            textAlign = TextAlign.Center
        )
        if (subtitle != null) {
            Text(subtitle, style = At.type.body, color = c.textMuted, textAlign = TextAlign.Center)
        }
        AtCard(Modifier.fillMaxWidth().padding(top = 12.dp), padding = PaddingValues(20.dp)) {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp), content = content)
        }
    }
}

@Composable
internal fun ErrorText(message: String?) {
    if (message.isNullOrBlank()) return
    Banner(
        message,
        At.colors.danger,
        icon = AtIcons.TriangleAlert,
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
    // the start-up mark on the theme background, the same colour as the window, so no flash (D223)
    val c = At.colors
    Box(Modifier.fillMaxSize().background(c.background), contentAlignment = Alignment.Center) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(20.dp)) {
            AppMark(72.dp, c.primary, c.onPrimary)
            CircularProgressIndicator(Modifier.size(24.dp), color = c.primary, strokeWidth = 2.5.dp)
        }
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
        "sms" -> SmsSignInForm(vm, onBack = { mode = "sign_in" })
        else -> SignInForm(vm, onSignUp = { mode = "sign_up" }, onForgot = { mode = "reset" }, onSms = { mode = "sms" })
    }
}

@Composable
private fun SignInForm(vm: BootViewModel, onSignUp: () -> Unit, onForgot: () -> Unit, onSms: () -> Unit) {
    var smsReady by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { smsReady = vm.otpLoginReady() }
    var email by rememberSaveable { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val badEmail = stringResource(S.string.auth_error_email)
    val boot by vm.state.collectAsStateWithLifecycle()
    SignInLayout(
        email = email,
        onEmail = { email = it },
        password = password,
        onPassword = { password = it },
        error = error,
        busy = busy,
        onSubmit = {
            if (!EMAIL.matches(email.trim())) {
                error = badEmail
            } else {
                busy = true
                error = null
                scope.launch {
                    vm.signIn(email.trim(), password).onFailure { error = it.message }
                    busy = false
                }
            }
        },
        onForgot = onForgot,
        onSignUp = onSignUp,
        onSms = onSms.takeIf { smsReady },
        brand = boot.brand,
        logo = boot.brandLogo
    )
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
fun ChangePasswordScreen(vm: BootViewModel, expired: Boolean = false) {
    var first by remember { mutableStateOf("") }
    var second by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val errShort = stringResource(S.string.auth_error_password_short)
    val errMatch = stringResource(S.string.auth_error_password_match)
    val problem = rememberPasswordProblem()
    AuthPage(
        stringResource(S.string.auth_change_password_title),
        stringResource(if (expired) S.string.auth_password_expired_note else S.string.auth_change_password_note)
    ) {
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
                vm.changePassword(first).onFailure { error = problem(it) }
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
        memberships.forEachIndexed { i, m ->
            if (i > 0) HorizontalDivider(color = At.colors.divider)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable { onChoose(m.institutionId) }
                    .padding(vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Avatar(m.name, letters = 2, tone = if (m.institutionId == currentId) At.colors.info else At.colors.neutral)
                Column(Modifier.weight(1f)) {
                    Text(m.name, style = At.type.name, color = At.colors.text)
                    Text(
                        m.roleKey.replace('_', ' ').replaceFirstChar {
                            it.uppercase()
                        },
                        style = At.type.bodySmall,
                        color = At.colors.textMuted
                    )
                }
                when (m.institutionStatus) {
                    "read_only" -> Pill(stringResource(S.string.switcher_read_only), At.colors.warn)
                    "suspended" -> Pill(stringResource(S.string.switcher_suspended), At.colors.danger)
                }
                if (m.institutionId == currentId) Icon(AtIcons.Check, null, Modifier.size(20.dp), tint = At.colors.primary)
            }
        }
        if (onClose != null) TextButton(onClick = onClose) { Text(stringResource(S.string.auth_back)) }
        TextButton(onClick = onSignOut) { Text(stringResource(S.string.auth_sign_out)) }
    }
}
