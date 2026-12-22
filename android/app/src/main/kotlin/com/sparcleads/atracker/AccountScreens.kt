package com.sparcleads.atracker

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.sparcleads.atracker.core.data.SecurityRepository
import com.sparcleads.atracker.core.data.TotpSetup
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.AccountRules
import com.sparcleads.atracker.core.model.MyProfile
import com.sparcleads.atracker.core.model.PasswordChecks
import com.sparcleads.atracker.core.model.SecurityStatus
import com.sparcleads.atracker.core.model.UserSession
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.NavRow
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.TextButton
import com.sparcleads.atracker.feature.auth.rememberPasswordProblem
import com.sparcleads.atracker.feature.notifications.NoticeFormat
import com.sparcleads.atracker.feature.notifications.NoticeTime
import com.sparcleads.atracker.shared.BdMobile
import java.io.ByteArrayOutputStream
import java.time.Instant
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

// ---------------------------------------------------------------------------------------------
// My profile (§1.9)
// ---------------------------------------------------------------------------------------------

/** More → profile card: name, mobile and WhatsApp number; email is shown, not changed here. */
@Composable
fun MyProfileScreen(
    security: SecurityRepository,
    role: String,
    institution: String,
    onPassword: () -> Unit,
    onSecurity: () -> Unit,
    onBack: () -> Unit
) {
    BackHandler(onBack = onBack)
    val context = LocalContext.current
    var photo by remember { mutableStateOf<ImageBitmap?>(null) }
    var photoBusy by remember { mutableStateOf(false) }
    var photoError by remember { mutableStateOf<String?>(null) }
    var pendingEmail by remember { mutableStateOf<String?>(null) }
    var emailOpen by remember { mutableStateOf(false) }
    var newEmail by remember { mutableStateOf("") }
    var emailPassword by remember { mutableStateOf("") }
    var emailError by remember { mutableStateOf<String?>(null) }
    val wrongPassword = stringResource(S.string.acc_password_wrong)
    val badPicture = stringResource(S.string.acc_photo_bad)
    var loaded by remember { mutableStateOf<MyProfile?>(null) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var name by remember { mutableStateOf("") }
    var phone by remember { mutableStateOf("") }
    var whatsapp by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf(false) }
    var tries by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tries) {
        security.profile().onSuccess { p ->
            loaded = p
            name = p.fullName.orEmpty()
            phone = p.phone.orEmpty()
            whatsapp = p.whatsappNumber.orEmpty()
            p.avatarUrl?.let { path -> security.photo(path).onSuccess { photo = decodePhoto(it) } }
        }.onFailure { loadError = it.message }
        security.pendingEmail().onSuccess { pendingEmail = it }
    }
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        photoBusy = true
        photoError = null
        scope.launch {
            val jpeg = squareJpeg(context, uri)
            if (jpeg == null) {
                photoError = badPicture
            } else {
                security.setPhoto(jpeg)
                    .onSuccess { photo = decodePhoto(jpeg) }
                    .onFailure { photoError = it.message }
            }
            photoBusy = false
        }
    }
    if (emailOpen) {
        EmailDialog(
            newEmail = newEmail,
            password = emailPassword,
            busy = busy,
            error = emailError,
            onEmail = { newEmail = it.take(120) },
            onPassword = { emailPassword = it },
            onDismiss = { emailOpen = false },
            onSend = {
                busy = true
                emailError = null
                scope.launch {
                    security.checkPassword(emailPassword)
                        .onSuccess { ok ->
                            if (ok) {
                                security.changeEmail(newEmail)
                                    .onSuccess {
                                        pendingEmail = newEmail.trim()
                                        emailOpen = false
                                        emailPassword = ""
                                    }
                                    .onFailure { emailError = it.message }
                            } else {
                                emailError = wrongPassword
                            }
                        }
                        .onFailure { emailError = it.message }
                    busy = false
                }
            }
        )
    }
    ProfileForm(
        profile = loaded,
        loadError = loadError,
        role = role,
        institution = institution,
        name = name,
        phone = phone,
        whatsapp = whatsapp,
        busy = busy,
        error = error,
        saved = saved,
        onName = {
            name = it.take(120)
            saved = false
        },
        onPhone = {
            phone = BdMobile.toAsciiDigits(it).take(16)
            saved = false
        },
        onWhatsapp = {
            whatsapp = BdMobile.toAsciiDigits(it).take(16)
            saved = false
        },
        onRetry = {
            loadError = null
            tries++
        },
        onSave = {
            busy = true
            error = null
            scope.launch {
                security.saveProfile(name, phone, whatsapp)
                    .onSuccess { p ->
                        loaded = p
                        name = p.fullName.orEmpty()
                        phone = p.phone.orEmpty()
                        whatsapp = p.whatsappNumber.orEmpty()
                        saved = true
                    }
                    .onFailure { error = it.message }
                busy = false
            }
        },
        onPassword = onPassword,
        onSecurity = onSecurity,
        onBack = onBack,
        photo = photo,
        photoBusy = photoBusy,
        photoError = photoError,
        pendingEmail = pendingEmail,
        onPickPhoto = { pick.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
        onRemovePhoto = {
            photoBusy = true
            photoError = null
            scope.launch {
                security.removePhoto().onSuccess { photo = null }.onFailure { photoError = it.message }
                photoBusy = false
            }
        },
        onChangeEmail = {
            newEmail = ""
            emailPassword = ""
            emailError = null
            emailOpen = true
        }
    )
}

@Composable
internal fun ProfileForm(
    profile: MyProfile?,
    loadError: String?,
    role: String,
    institution: String,
    name: String,
    phone: String,
    whatsapp: String,
    busy: Boolean,
    error: String?,
    saved: Boolean,
    onName: (String) -> Unit,
    onPhone: (String) -> Unit,
    onWhatsapp: (String) -> Unit,
    onRetry: () -> Unit,
    onSave: () -> Unit,
    onPassword: () -> Unit,
    onSecurity: () -> Unit,
    onBack: () -> Unit,
    photo: ImageBitmap? = null,
    photoBusy: Boolean = false,
    photoError: String? = null,
    pendingEmail: String? = null,
    onPickPhoto: () -> Unit = {},
    onRemovePhoto: () -> Unit = {},
    onChangeEmail: () -> Unit = {}
) {
    val c = At.colors
    val changed = profile != null &&
        (
            name.trim() != profile.fullName.orEmpty() || phone.trim() != profile.phone.orEmpty() ||
                whatsapp.trim() != profile.whatsappNumber.orEmpty()
            )
    val waWrong = whatsapp.isNotBlank() && !whatsapp.trim().startsWith("+") && BdMobile.normalize(whatsapp) == null
    val phoneWrong = phone.isNotBlank() && BdMobile.normalize(phone) == null
    AtScreen(
        stringResource(S.string.acc_profile_title),
        onBack = onBack,
        subtitle = stringResource(S.string.acc_profile_sub),
        bottomBar = {
            BottomActionBar {
                Text(
                    stringResource(if (saved) S.string.acc_saved else S.string.acc_save_hint),
                    style = At.type.bodySmall,
                    color = if (saved) c.ok.fg else c.textMuted,
                    modifier = Modifier.weight(1f)
                )
                AtButton(
                    stringResource(S.string.common_save),
                    onSave,
                    enabled = changed && !busy && name.trim().length >= 2 && !waWrong && !phoneWrong
                )
            }
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            AtCard {
                Column(
                    Modifier.fillMaxWidth(),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Avatar(AccountRules.initials(profile?.fullName ?: name, profile?.email), 72, photo)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        TextButton(onClick = onPickPhoto, enabled = profile != null && !photoBusy) {
                            Text(stringResource(if (photo == null) S.string.acc_photo_add else S.string.acc_photo_change))
                        }
                        if (photo != null) {
                            TextButton(onClick = onRemovePhoto, enabled = !photoBusy) { Text(stringResource(S.string.acc_photo_remove)) }
                        }
                    }
                    Text(name.ifBlank { stringResource(S.string.acc_no_name) }, style = At.type.title, color = c.text)
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Pill(role, c.info)
                        Text(institution, style = At.type.bodySmall, color = c.textMuted)
                    }
                    Text(
                        stringResource(S.string.acc_photo_who),
                        style = At.type.caption,
                        color = c.textMuted,
                        textAlign = TextAlign.Center
                    )
                    if (photoError != null) Text(photoError, style = At.type.caption, color = c.danger.fg, textAlign = TextAlign.Center)
                    Text(
                        stringResource(S.string.acc_role_hint),
                        style = At.type.caption,
                        color = c.textMuted,
                        textAlign = TextAlign.Center
                    )
                }
            }
            if (loadError != null) {
                Banner(
                    loadError,
                    c.danger,
                    icon = AtIcons.TriangleAlert,
                    action = stringResource(S.string.common_retry),
                    onAction = onRetry
                )
            }
            if (profile == null && loadError == null) {
                Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            }
            if (profile != null) {
                CapText(stringResource(S.string.acc_your_details), Modifier.padding(start = 4.dp, top = 4.dp))
                AtCard {
                    OutlinedTextField(
                        value = name,
                        onValueChange = onName,
                        label = { Text(stringResource(S.string.acc_full_name)) },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth()
                    )
                    OutlinedTextField(
                        value = phone,
                        onValueChange = onPhone,
                        label = { Text(stringResource(S.string.acc_mobile)) },
                        singleLine = true,
                        isError = phoneWrong,
                        supportingText = { Text(stringResource(if (phoneWrong) S.string.acc_mobile_wrong else S.string.acc_mobile_hint)) },
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone),
                        modifier = Modifier.fillMaxWidth()
                    )
                    OutlinedTextField(
                        value = whatsapp,
                        onValueChange = onWhatsapp,
                        label = { Text(stringResource(S.string.acc_whatsapp)) },
                        placeholder = { Text("01XXXXXXXXX") },
                        singleLine = true,
                        isError = waWrong,
                        supportingText = { Text(stringResource(if (waWrong) S.string.acc_whatsapp_wrong else S.string.acc_whatsapp_hint)) },
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone),
                        modifier = Modifier.fillMaxWidth()
                    )
                    if (phone.isNotBlank() && !phoneWrong && BdMobile.normalize(phone) != BdMobile.normalize(whatsapp)) {
                        TextButton(onClick = { onWhatsapp(phone) }) { Text(stringResource(S.string.acc_same_as_mobile)) }
                    }
                }
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
                CapText(stringResource(S.string.acc_sign_in), Modifier.padding(start = 4.dp, top = 4.dp))
                if (pendingEmail != null) {
                    Banner(stringResource(S.string.acc_email_pending, pendingEmail, profile.email ?: "—"), c.info, icon = AtIcons.Mail)
                }
                RowGroup(
                    rows = listOf(
                        {
                            NavRow(
                                stringResource(S.string.acc_email),
                                subtitle = profile.email ?: "—",
                                icon = AtIcons.Mail,
                                tone = c.neutral,
                                onClick = onChangeEmail
                            )
                        },
                        {
                            NavRow(
                                stringResource(S.string.acc_change_password),
                                icon = AtIcons.KeyRound,
                                tone = c.info,
                                onClick = onPassword
                            )
                        },
                        { NavRow(stringResource(S.string.acc_security), icon = AtIcons.ShieldCheck, tone = c.ok, onClick = onSecurity) }
                    )
                )
            }
        }
    }
}

@Composable
internal fun Avatar(initials: String, size: Int, photo: ImageBitmap? = null) {
    val c = At.colors
    if (photo != null) {
        Image(photo, contentDescription = null, Modifier.size(size.dp).clip(CircleShape), contentScale = ContentScale.Crop)
        return
    }
    Box(Modifier.size(size.dp).clip(CircleShape).background(c.primary), contentAlignment = Alignment.Center) {
        Text(initials, style = At.type.heading.copy(fontSize = (size / 2.6).sp, fontWeight = FontWeight.Bold), color = c.onPrimary)
    }
}

@Composable
private fun EmailDialog(
    newEmail: String,
    password: String,
    busy: Boolean,
    error: String?,
    onEmail: (String) -> Unit,
    onPassword: (String) -> Unit,
    onDismiss: () -> Unit,
    onSend: () -> Unit
) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(S.string.acc_email_change)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(stringResource(S.string.acc_email_change_hint), style = At.type.bodySmall)
                OutlinedTextField(
                    value = newEmail,
                    onValueChange = onEmail,
                    label = { Text(stringResource(S.string.acc_email_new)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email),
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    value = password,
                    onValueChange = onPassword,
                    label = { Text(stringResource(S.string.acc_email_password)) },
                    singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                    modifier = Modifier.fillMaxWidth()
                )
                if (error != null) Text(error, style = At.type.bodySmall, color = At.colors.danger.fg)
            }
        },
        confirmButton = {
            val valid = newEmail.trim().matches(Regex("[^@\\s]+@[^@\\s]+\\.[^@\\s]+"))
            TextButton(onClick = onSend, enabled = !busy && valid && password.isNotEmpty()) {
                Text(stringResource(S.string.acc_email_send))
            }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) } }
    )
}

private fun decodePhoto(bytes: ByteArray): ImageBitmap? = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.asImageBitmap()

/** The middle square of a picked picture as a JPEG of at most 512 px (§1.13). */
private suspend fun squareJpeg(context: Context, uri: Uri): ByteArray? = withContext(Dispatchers.IO) {
    runCatching {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        context.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        var sample = 1
        while (minOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= PHOTO_PX) sample *= 2
        val bmp = context.contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
        } ?: return@runCatching null
        // camera pictures carry their turn in EXIF
        val turn = context.contentResolver.openInputStream(uri)?.use {
            ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
        }
        val side = minOf(bmp.width, bmp.height)
        val matrix = Matrix().apply {
            val scale = minOf(1f, PHOTO_PX.toFloat() / side)
            postScale(scale, scale)
            when (turn) {
                ExifInterface.ORIENTATION_ROTATE_90 -> postRotate(90f)
                ExifInterface.ORIENTATION_ROTATE_180 -> postRotate(180f)
                ExifInterface.ORIENTATION_ROTATE_270 -> postRotate(270f)
            }
        }
        val out = Bitmap.createBitmap(bmp, (bmp.width - side) / 2, (bmp.height - side) / 2, side, side, matrix, true)
        ByteArrayOutputStream().use { s ->
            out.compress(Bitmap.CompressFormat.JPEG, 80, s)
            s.toByteArray()
        }
    }.getOrNull()
}

private const val PHOTO_PX = 512

// ---------------------------------------------------------------------------------------------
// Change password (§1.7 §1.7, §1.26 §7)
// ---------------------------------------------------------------------------------------------

@Composable
fun ChangeMyPasswordScreen(security: SecurityRepository, email: String?, avoid: List<String?>, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    var current by remember { mutableStateOf("") }
    var next by remember { mutableStateOf("") }
    var again by remember { mutableStateOf("") }
    var signOutOthers by remember { mutableStateOf(true) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var done by remember { mutableStateOf(false) }
    val wrong = stringResource(S.string.acc_password_wrong)
    val same = stringResource(S.string.acc_password_same)
    val problem = rememberPasswordProblem()
    val scope = rememberCoroutineScope()
    if (done) {
        AlertDialog(
            onDismissRequest = onBack,
            title = { Text(stringResource(S.string.acc_password_done)) },
            text = { Text(stringResource(S.string.acc_password_done_body)) },
            confirmButton = { TextButton(onClick = onBack) { Text(stringResource(S.string.common_ok)) } }
        )
    }
    PasswordForm(
        email = email,
        current = current,
        next = next,
        again = again,
        checks = AccountRules.passwordChecks(next, avoid),
        signOutOthers = signOutOthers,
        busy = busy,
        error = error,
        onCurrent = { current = it },
        onNext = { next = it },
        onAgain = { again = it },
        onSignOutOthers = { signOutOthers = it },
        onSave = {
            busy = true
            error = null
            scope.launch {
                val ok = security.checkPassword(current)
                ok.onFailure { error = it.message }
                if (ok.getOrNull() == false) error = wrong
                if (ok.getOrNull() == true) {
                    security.changePassword(next, signOutOthers)
                        .onSuccess { done = true }
                        .onFailure { e ->
                            error =
                                if (e.message.orEmpty().contains("different", true) ||
                                    e.message.orEmpty().contains("same_password")
                                ) {
                                    same
                                } else {
                                    problem(e)
                                }
                        }
                }
                busy = false
            }
        },
        onBack = onBack
    )
}

@Composable
internal fun PasswordForm(
    email: String?,
    current: String,
    next: String,
    again: String,
    checks: PasswordChecks,
    signOutOthers: Boolean,
    busy: Boolean,
    error: String?,
    onCurrent: (String) -> Unit,
    onNext: (String) -> Unit,
    onAgain: (String) -> Unit,
    onSignOutOthers: (Boolean) -> Unit,
    onSave: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    val mismatch = again.isNotEmpty() && again != next
    AtScreen(
        stringResource(S.string.acc_change_password),
        onBack = onBack,
        subtitle = email,
        bottomBar = {
            BottomActionBar {
                TextButton(onClick = onBack) { Text(stringResource(S.string.common_cancel)) }
                Spacer(Modifier.weight(1f))
                AtButton(
                    stringResource(S.string.acc_password_save),
                    onSave,
                    enabled = !busy && current.isNotEmpty() && checks.ok && again == next
                )
            }
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            AtCard {
                SecretField(current, onCurrent, stringResource(S.string.acc_password_current))
                Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))
                SecretField(next, onNext, stringResource(S.string.acc_password_new))
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    repeat(3) { i ->
                        Box(
                            Modifier.weight(1f).height(5.dp).clip(CircleShape)
                                .background(if (next.isNotEmpty() && i < checks.score) c.ok.fg else c.outline)
                        )
                    }
                }
                Rule(checks.long, stringResource(S.string.acc_rule_length, AccountRules.MIN_PASSWORD))
                Rule(checks.notPersonal, stringResource(S.string.acc_rule_personal))
                Rule(checks.notEasy, stringResource(S.string.acc_rule_easy))
                SecretField(
                    again,
                    onAgain,
                    stringResource(S.string.acc_password_again),
                    error = if (mismatch) stringResource(S.string.acc_password_mismatch) else null
                )
            }
            Banner(stringResource(S.string.acc_password_note), c.info, icon = AtIcons.Info)
            AtCard(onClick = { onSignOutOthers(!signOutOthers) }) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Checkbox(checked = signOutOthers, onCheckedChange = onSignOutOthers)
                    Text(
                        stringResource(S.string.acc_sign_out_others_check),
                        style = At.type.body,
                        color = c.text,
                        modifier = Modifier.weight(1f)
                    )
                }
            }
            if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
        }
    }
}

@Composable
private fun Rule(ok: Boolean, text: String) {
    val c = At.colors
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(if (ok) AtIcons.Check else AtIcons.X, null, Modifier.size(16.dp), tint = if (ok) c.ok.fg else c.textMuted)
        Text(text, style = At.type.bodySmall, color = if (ok) c.ok.fg else c.textMuted)
    }
}

@Composable
private fun SecretField(value: String, onChange: (String) -> Unit, label: String, error: String? = null) {
    var shown by remember { mutableStateOf(false) }
    OutlinedTextField(
        value = value,
        onValueChange = { onChange(it.take(72)) },
        label = { Text(label) },
        singleLine = true,
        isError = error != null,
        supportingText = error?.let { { Text(it) } },
        visualTransformation = if (shown) VisualTransformation.None else PasswordVisualTransformation(),
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
        trailingIcon = {
            Icon(
                if (shown) AtIcons.EyeOff else AtIcons.Eye,
                stringResource(if (shown) S.string.acc_hide else S.string.acc_show),
                Modifier.size(20.dp).clickable(role = Role.Button) { shown = !shown }
            )
        },
        modifier = Modifier.fillMaxWidth()
    )
}

// ---------------------------------------------------------------------------------------------
// Security: two-step sign-in and signed-in devices (§1.26 §3, §5, §6)
// ---------------------------------------------------------------------------------------------

private sealed interface SecurityStep {
    data object Overview : SecurityStep
    data class Setup(val setup: TotpSetup) : SecurityStep
    data class Codes(val codes: List<String>) : SecurityStep
}

/** What the overview shows; loaded once per visit. */
internal data class SecurityView(
    val status: SecurityStatus,
    /** The verified authenticator's id, or null when two-step sign-in is off. */
    val factorId: String?,
    val sessions: List<UserSession>,
    val thisDevice: String,
    /** The institution that requires it, when one does. */
    val requiredBy: String? = null
)

@Composable
fun SecurityScreen(security: SecurityRepository, institution: String, onSignedOutEverywhere: () -> Unit, onBack: () -> Unit) {
    var step by remember { mutableStateOf<SecurityStep>(SecurityStep.Overview) }
    var view by remember { mutableStateOf<SecurityView?>(null) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var tries by remember { mutableIntStateOf(0) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    var askCode by remember { mutableStateOf<String?>(null) }
    var confirm by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val wrongCode = stringResource(S.string.mfa_wrong_code)
    val signedOutMsg = stringResource(S.string.acc_signed_out_n)

    LaunchedEffect(tries) {
        val status = security.status()
        val factor = security.verifiedAuthenticator()
        val sessions = security.sessions()
        val s = status.getOrNull()
        if (s == null) {
            loadError = status.exceptionOrNull()?.message
        } else {
            loadError = null
            view = SecurityView(
                status = s,
                factorId = factor.getOrNull(),
                sessions = sessions.getOrDefault(emptyList()),
                thisDevice = security.deviceKey(),
                requiredBy = institution.takeIf { s.requiredFrom != null }
            )
        }
    }
    fun reload() {
        tries++
    }

    when (val st = step) {
        is SecurityStep.Setup -> {
            BackHandler { step = SecurityStep.Overview }
            var code by remember { mutableStateOf("") }
            AuthenticatorSetup(
                setup = st.setup,
                code = code,
                busy = busy,
                error = error,
                onCode = { code = BdMobile.toAsciiDigits(it).filter { ch -> ch.isDigit() }.take(6) },
                onOpenApp = { runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(st.setup.uri))) } },
                onCopyKey = { copy(context, st.setup.secret) },
                onVerify = {
                    busy = true
                    error = null
                    scope.launch {
                        security.verify(st.setup.factorId, code)
                            .onSuccess {
                                security.makeRecoveryCodes()
                                    .onSuccess { step = SecurityStep.Codes(it) }
                                    .onFailure {
                                        step = SecurityStep.Overview
                                        reload()
                                    }
                            }
                            .onFailure { error = wrongCode }
                        busy = false
                    }
                },
                onBack = { step = SecurityStep.Overview }
            )
            return
        }
        is SecurityStep.Codes -> {
            var saved by remember { mutableStateOf(false) }
            BackHandler(enabled = !saved) {}
            RecoveryCodesScreen(
                codes = st.codes,
                saved = saved,
                onSaved = { saved = it },
                onCopy = { copy(context, st.codes.joinToString("\n")) },
                onShare = {
                    runCatching {
                        context.startActivity(
                            Intent.createChooser(
                                Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, st.codes.joinToString("\n")),
                                null
                            )
                        )
                    }
                },
                onDone = {
                    step = SecurityStep.Overview
                    reload()
                }
            )
            return
        }
        SecurityStep.Overview -> Unit
    }

    BackHandler(onBack = onBack)
    askCode?.let { purpose ->
        CodeDialog(
            title = stringResource(if (purpose == "off") S.string.acc_2fa_off_title else S.string.acc_codes_new_title),
            busy = busy,
            error = error,
            onDismiss = {
                askCode = null
                error = null
            },
            onConfirm = { code ->
                val factor = view?.factorId ?: return@CodeDialog
                busy = true
                error = null
                scope.launch {
                    if (purpose == "off") {
                        security.turnOffAuthenticator(factor, code)
                            .onSuccess {
                                askCode = null
                                reload()
                            }
                            .onFailure { e -> error = if (e.message.orEmpty().contains("two-step", true)) e.message else wrongCode }
                    } else {
                        security.verify(factor, code)
                            .onSuccess {
                                security.makeRecoveryCodes()
                                    .onSuccess {
                                        askCode = null
                                        step = SecurityStep.Codes(it)
                                    }
                                    .onFailure { error = it.message }
                            }
                            .onFailure { error = wrongCode }
                    }
                    busy = false
                }
            }
        )
    }
    confirm?.let { what ->
        AlertDialog(
            onDismissRequest = { confirm = null },
            title = {
                Text(
                    stringResource(
                        when (what) {
                            "all" -> S.string.acc_sign_out_all_q
                            "notme" -> S.string.acc_not_me_q
                            else -> S.string.acc_sign_out_one_q
                        }
                    )
                )
            },
            text = { if (what == "notme") Text(stringResource(S.string.acc_not_me_body)) },
            confirmButton = {
                TextButton(onClick = {
                    confirm = null
                    busy = true
                    scope.launch {
                        when (what) {
                            "notme" -> security.reportNotMe().onSuccess { onSignedOutEverywhere() }.onFailure { error = it.message }
                            "all" -> security.signOutSessions(null).onSuccess { n -> message = signedOutMsg.format(n) }.onFailure {
                                error =
                                    it.message
                            }
                            else -> security.signOutSessions(what).onSuccess { n -> message = signedOutMsg.format(n) }.onFailure {
                                error =
                                    it.message
                            }
                        }
                        busy = false
                        reload()
                    }
                }) { Text(stringResource(if (what == "notme") S.string.acc_not_me else S.string.auth_sign_out)) }
            },
            dismissButton = { TextButton(onClick = { confirm = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
    SecurityOverview(
        view = view,
        loadError = loadError,
        busy = busy,
        error = if (askCode == null) error else null,
        message = message,
        now = Instant.now(),
        onRetry = ::reload,
        onTurnOn = {
            busy = true
            error = null
            scope.launch {
                security.startAuthenticator().onSuccess { step = SecurityStep.Setup(it) }.onFailure { error = it.message }
                busy = false
            }
        },
        onNewCodes = { askCode = "codes" },
        onTurnOff = { askCode = "off" },
        onSignOut = { confirm = it },
        onSignOutAll = { confirm = "all" },
        onNotMe = { confirm = "notme" },
        onBack = onBack
    )
}

private fun copy(context: Context, text: String) {
    (context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager)?.setPrimaryClip(ClipData.newPlainText("codes", text))
}

@Composable
internal fun SecurityOverview(
    view: SecurityView?,
    loadError: String?,
    busy: Boolean,
    error: String?,
    message: String?,
    now: Instant,
    onRetry: () -> Unit,
    onTurnOn: () -> Unit,
    onNewCodes: () -> Unit,
    onTurnOff: () -> Unit,
    onSignOut: (String) -> Unit,
    onSignOutAll: () -> Unit,
    onNotMe: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    AtScreen(stringResource(S.string.acc_security), onBack = onBack, subtitle = stringResource(S.string.acc_security_sub)) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) {
                Banner(
                    loadError,
                    c.danger,
                    icon = AtIcons.TriangleAlert,
                    action = stringResource(S.string.common_retry),
                    onAction = onRetry
                )
            }
            if (view == null) {
                if (loadError ==
                    null
                ) {
                    Box(Modifier.fillMaxWidth().padding(32.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                }
                return@Column
            }
            message?.let { Banner(it, c.ok, icon = AtIcons.CircleCheck) }
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }

            CapText(stringResource(S.string.acc_2fa), Modifier.padding(start = 4.dp))
            val on = view.factorId != null
            AtCard {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    val tone = if (on) c.ok else c.warn
                    Box(Modifier.size(40.dp).clip(AtShape.control).background(tone.bg), contentAlignment = Alignment.Center) {
                        Icon(if (on) AtIcons.ShieldCheck else AtIcons.Shield, null, Modifier.size(20.dp), tint = tone.fg)
                    }
                    Column(Modifier.weight(1f)) {
                        Text(stringResource(if (on) S.string.acc_2fa_on else S.string.acc_2fa_off), style = At.type.name, color = c.text)
                        Text(
                            if (on) {
                                stringResource(S.string.acc_codes_left, view.status.recoveryCodesLeft)
                            } else {
                                stringResource(S.string.acc_2fa_why)
                            },
                            style = At.type.bodySmall,
                            color = c.textMuted
                        )
                    }
                }
                if (!on && view.requiredBy != null) {
                    Banner(stringResource(S.string.acc_2fa_required, view.requiredBy), c.warn, icon = AtIcons.Info)
                }
                if (on && view.status.recoveryCodesLeft <= 3) {
                    Banner(stringResource(S.string.acc_codes_low), c.warn, icon = AtIcons.TriangleAlert)
                }
                if (on) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        AtButton(
                            stringResource(S.string.acc_codes_new),
                            onNewCodes,
                            Modifier.weight(1f),
                            kind = ButtonKind.Outline,
                            compact = true,
                            enabled = !busy
                        )
                        if (view.requiredBy == null) {
                            AtButton(
                                stringResource(S.string.acc_2fa_turn_off),
                                onTurnOff,
                                Modifier.weight(1f),
                                kind = ButtonKind.DangerOutline,
                                compact = true,
                                enabled = !busy
                            )
                        }
                    }
                } else {
                    AtButton(stringResource(S.string.acc_2fa_turn_on), onTurnOn, Modifier.fillMaxWidth(), enabled = !busy)
                    Text(stringResource(S.string.acc_2fa_how), style = At.type.caption, color = c.textMuted)
                }
            }

            CapText(stringResource(S.string.acc_devices, view.sessions.size), Modifier.padding(start = 4.dp, top = 8.dp))
            val sorted = view.sessions.sortedByDescending { it.deviceKey == view.thisDevice }
            if (sorted.isNotEmpty()) {
                RowGroup(
                    rows = sorted.map { s ->
                        {
                            val mine = s.deviceKey == view.thisDevice
                            NavRow(
                                s.label ?: stringResource(if (s.platform == "web") S.string.acc_device_web else S.string.acc_device_phone),
                                subtitle = listOfNotNull(
                                    if (mine) stringResource(S.string.acc_this_phone) else s.lastSeenAt?.let { lastSeen(it, now) },
                                    s.appVersion?.let { "v$it" }
                                ).joinToString(" · "),
                                icon = if (s.platform == "web") AtIcons.Globe else AtIcons.Smartphone,
                                tone = if (mine) c.info else c.neutral,
                                trailing = {
                                    if (mine) {
                                        Pill(stringResource(S.string.acc_this_one), c.ok)
                                    } else {
                                        AtButton(stringResource(S.string.auth_sign_out), {
                                            onSignOut(s.sessionId)
                                        }, kind = ButtonKind.DangerOutline, compact = true, enabled = !busy)
                                    }
                                }
                            )
                        }
                    }
                )
            }
            if (sorted.count { it.deviceKey != view.thisDevice } > 0) {
                AtButton(
                    stringResource(S.string.acc_sign_out_all),
                    onSignOutAll,
                    Modifier.fillMaxWidth(),
                    kind = ButtonKind.DangerOutline,
                    enabled = !busy
                )
            }

            AtCard {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Column(Modifier.weight(1f)) {
                        Text(stringResource(S.string.acc_not_me_title), style = At.type.name, color = c.text)
                        Text(stringResource(S.string.acc_not_me_sub), style = At.type.bodySmall, color = c.textMuted)
                    }
                    AtButton(stringResource(S.string.acc_not_me), onNotMe, kind = ButtonKind.Danger, compact = true, enabled = !busy)
                }
            }
        }
    }
}

@Composable
private fun lastSeen(at: String, now: Instant): String = when (val t = NoticeFormat.time(at, now)) {
    NoticeTime.Now -> stringResource(S.string.acc_active_now)
    is NoticeTime.Minutes -> stringResource(S.string.acc_last_active, stringResource(S.string.inbox_time_minutes, t.n))
    is NoticeTime.Hours -> stringResource(S.string.acc_last_active, stringResource(S.string.inbox_time_hours, t.n))
    is NoticeTime.Date -> stringResource(S.string.acc_last_active, t.text)
}

@Composable
internal fun CodeDialog(title: String, busy: Boolean, error: String?, onDismiss: () -> Unit, onConfirm: (String) -> Unit) {
    var code by remember { mutableStateOf("") }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(stringResource(S.string.acc_code_from_app), style = At.type.bodySmall)
                OutlinedTextField(
                    value = code,
                    onValueChange = { code = BdMobile.toAsciiDigits(it).filter { ch -> ch.isDigit() }.take(6) },
                    label = { Text(stringResource(S.string.mfa_code_label)) },
                    singleLine = true,
                    isError = error != null,
                    supportingText = error?.let { { Text(it) } },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                    modifier = Modifier.fillMaxWidth()
                )
            }
        },
        confirmButton = {
            TextButton(onClick = { onConfirm(code) }, enabled = code.length == 6 && !busy) { Text(stringResource(S.string.mfa_verify)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) } }
    )
}

@Composable
internal fun AuthenticatorSetup(
    setup: TotpSetup,
    code: String,
    busy: Boolean,
    error: String?,
    onCode: (String) -> Unit,
    onOpenApp: () -> Unit,
    onCopyKey: () -> Unit,
    onVerify: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    AtScreen(
        stringResource(S.string.acc_2fa),
        onBack = onBack,
        subtitle = stringResource(S.string.acc_step_n, 1, 2),
        bottomBar = {
            BottomActionBar {
                TextButton(onClick = onBack) { Text(stringResource(S.string.common_cancel)) }
                Spacer(Modifier.weight(1f))
                AtButton(stringResource(S.string.mfa_verify), onVerify, enabled = code.length == 6 && !busy)
            }
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            Text(stringResource(S.string.acc_setup_title), style = At.type.title, color = c.text)
            Text(stringResource(S.string.acc_setup_body), style = At.type.body, color = c.textMuted)
            AtCard {
                StepLine(1, stringResource(S.string.acc_setup_s1))
                AtButton(
                    stringResource(S.string.mfa_open_app),
                    onOpenApp,
                    Modifier.fillMaxWidth(),
                    kind = ButtonKind.Tonal,
                    icon = AtIcons.ExternalLink
                )
                Text(stringResource(S.string.acc_setup_or_key), style = At.type.bodySmall, color = c.textMuted)
                Row(
                    Modifier.fillMaxWidth().clip(AtShape.tile).background(c.surfaceMuted).padding(horizontal = 12.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        setup.secret.chunked(4).joinToString(" "),
                        style = At.type.body.copy(fontFamily = FontFamily.Monospace, letterSpacing = 1.sp),
                        color = c.text,
                        modifier = Modifier.weight(1f)
                    )
                    TextButton(onClick = onCopyKey) { Text(stringResource(S.string.acc_copy)) }
                }
            }
            AtCard {
                StepLine(2, stringResource(S.string.acc_setup_s2))
                OutlinedTextField(
                    value = code,
                    onValueChange = onCode,
                    label = { Text(stringResource(S.string.mfa_code_label)) },
                    singleLine = true,
                    isError = error != null,
                    supportingText = error?.let { { Text(it) } },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                    modifier = Modifier.fillMaxWidth()
                )
            }
        }
    }
}

@Composable
private fun StepLine(n: Int, text: String) {
    val c = At.colors
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Box(Modifier.size(26.dp).clip(CircleShape).background(c.info.bg), contentAlignment = Alignment.Center) {
            Text("$n", style = At.type.label, color = c.info.fg)
        }
        Text(text, style = At.type.body, color = c.text, modifier = Modifier.weight(1f))
    }
}

@Composable
internal fun RecoveryCodesScreen(
    codes: List<String>,
    saved: Boolean,
    onSaved: (Boolean) -> Unit,
    onCopy: () -> Unit,
    onShare: () -> Unit,
    onDone: () -> Unit
) {
    val c = At.colors
    AtScreen(
        stringResource(S.string.acc_codes_title),
        subtitle = stringResource(S.string.acc_step_n, 2, 2),
        bottomBar = {
            BottomActionBar {
                Spacer(Modifier.weight(1f))
                AtButton(stringResource(S.string.acc_done), onDone, enabled = saved)
            }
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            Banner(
                stringResource(S.string.acc_codes_body),
                c.warn,
                icon = AtIcons.KeyRound,
                title = stringResource(S.string.acc_codes_once)
            )
            AtCard {
                codes.chunked(2).forEach { pair ->
                    Row(Modifier.fillMaxWidth()) {
                        pair.forEach { code ->
                            Text(
                                code,
                                style = At.type.body.copy(fontFamily = FontFamily.Monospace, fontSize = 17.sp, letterSpacing = 1.sp),
                                color = c.text,
                                textAlign = TextAlign.Center,
                                modifier = Modifier.weight(1f).padding(vertical = 6.dp)
                            )
                        }
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    AtButton(
                        stringResource(S.string.acc_copy_all),
                        onCopy,
                        Modifier.weight(1f),
                        kind = ButtonKind.Outline,
                        icon = AtIcons.Copy,
                        compact = true
                    )
                    AtButton(
                        stringResource(S.string.acc_share),
                        onShare,
                        Modifier.weight(1f),
                        kind = ButtonKind.Outline,
                        icon = AtIcons.Share2,
                        compact = true
                    )
                }
            }
            AtCard(onClick = { onSaved(!saved) }) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Checkbox(checked = saved, onCheckedChange = onSaved)
                    Text(stringResource(S.string.acc_codes_saved), style = At.type.body, color = c.text)
                }
            }
        }
    }
}

// ---------------------------------------------------------------------------------------------
// Delete my account (§1.10)
// ---------------------------------------------------------------------------------------------

@Composable
fun DeleteAccountScreen(security: SecurityRepository, email: String?, onDeleted: () -> Unit, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    var password by remember { mutableStateOf("") }
    var reason by remember { mutableStateOf("") }
    var typed by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var done by remember { mutableStateOf(false) }
    val wrong = stringResource(S.string.acc_password_wrong)
    val scope = rememberCoroutineScope()
    if (done) {
        AlertDialog(
            onDismissRequest = {},
            title = { Text(stringResource(S.string.acc_deleted_title)) },
            text = { Text(stringResource(S.string.acc_deleted_body)) },
            confirmButton = { TextButton(onClick = onDeleted) { Text(stringResource(S.string.common_ok)) } }
        )
    }
    DeleteForm(
        email = email,
        password = password,
        reason = reason,
        typed = typed,
        busy = busy,
        error = error,
        onPassword = { password = it },
        onReason = { reason = it.take(500) },
        onTyped = { typed = it.take(10) },
        onDelete = {
            busy = true
            error = null
            scope.launch {
                security.deleteAccount(password, reason)
                    .onSuccess { r ->
                        if (r.deleted) {
                            done = true
                        } else if (r.wrongPassword) {
                            error = wrong
                        }
                    }
                    .onFailure { error = it.message }
                busy = false
            }
        },
        onBack = onBack
    )
}

@Composable
internal fun DeleteForm(
    email: String?,
    password: String,
    reason: String,
    typed: String,
    busy: Boolean,
    error: String?,
    onPassword: (String) -> Unit,
    onReason: (String) -> Unit,
    onTyped: (String) -> Unit,
    onDelete: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    AtScreen(
        stringResource(S.string.acc_delete_title),
        onBack = onBack,
        subtitle = email,
        bottomBar = {
            BottomActionBar {
                TextButton(onClick = onBack) { Text(stringResource(S.string.common_cancel)) }
                Spacer(Modifier.weight(1f))
                AtButton(
                    stringResource(S.string.acc_delete_go),
                    onDelete,
                    kind = ButtonKind.Danger,
                    enabled = !busy && password.isNotEmpty() && AccountRules.deleteConfirmed(typed)
                )
            }
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            AtCard {
                ListHead(AtIcons.Trash2, stringResource(S.string.acc_delete_goes), c.danger.fg)
                Text(stringResource(S.string.acc_delete_goes_list), style = At.type.body, color = c.text)
                Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))
                ListHead(AtIcons.Check, stringResource(S.string.acc_delete_stays), c.ok.fg)
                Text(stringResource(S.string.acc_delete_stays_list), style = At.type.body, color = c.text)
            }
            Banner(stringResource(S.string.acc_delete_owner_note), c.warn, icon = AtIcons.TriangleAlert)
            AtCard {
                SecretField(password, onPassword, stringResource(S.string.acc_password))
                OutlinedTextField(
                    value = reason,
                    onValueChange = onReason,
                    label = { Text(stringResource(S.string.acc_delete_reason)) },
                    minLines = 2,
                    modifier = Modifier.fillMaxWidth()
                )
                OutlinedTextField(
                    value = typed,
                    onValueChange = onTyped,
                    label = { Text(stringResource(S.string.acc_delete_type)) },
                    placeholder = { Text("DELETE") },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Ascii),
                    modifier = Modifier.fillMaxWidth()
                )
            }
            if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
        }
    }
}

@Composable
private fun ListHead(icon: androidx.compose.ui.graphics.vector.ImageVector, text: String, color: androidx.compose.ui.graphics.Color) {
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, Modifier.size(18.dp), tint = color)
        Text(text, style = At.type.name, color = color)
    }
}
