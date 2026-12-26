package com.sparcleads.atracker.feature.auth

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.Brand
import com.sparcleads.atracker.core.ui.AppMark
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtHero
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.TextButton

/**
 * Sign-in (D223): a brand gradient with the app's mark and promise, then the form on a card that
 * overlaps it. Stateless, so the screenshot tests draw it as it ships.
 */
@Composable
internal fun SignInLayout(
    email: String,
    onEmail: (String) -> Unit,
    password: String,
    onPassword: (String) -> Unit,
    error: String?,
    busy: Boolean,
    onSubmit: () -> Unit,
    onForgot: () -> Unit,
    onSignUp: () -> Unit,
    /** Sign in with an SMS code; null while no institution offers it. */
    onSms: (() -> Unit)? = null,
    /** The institution last used on this phone: its name, words and logo (Settings → Branding, D393). */
    brand: Brand? = null,
    logo: ImageBitmap? = null
) {
    val c = At.colors
    var showPassword by rememberSaveable { mutableStateOf(false) }
    Box(Modifier.fillMaxSize().background(c.background)) {
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).imePadding(),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Hero(brand, logo)
            AtCard(
                Modifier.widthIn(max = 480.dp).fillMaxWidth().padding(horizontal = 20.dp).offset(y = (-56).dp),
                padding = PaddingValues(22.dp)
            ) {
                Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(
                            stringResource(S.string.auth_welcome),
                            style = At.type.title,
                            color = c.text,
                            modifier = Modifier.semantics { heading() }
                        )
                        Text(stringResource(S.string.auth_sign_in_subtitle), style = At.type.bodySmall, color = c.textMuted)
                    }
                    OutlinedTextField(
                        value = email,
                        onValueChange = onEmail,
                        label = { Text(stringResource(S.string.auth_email)) },
                        leadingIcon = { Icon(AtIcons.Mail, null, Modifier.size(20.dp), tint = c.textMuted) },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email, imeAction = ImeAction.Next),
                        modifier = Modifier.fillMaxWidth()
                    )
                    OutlinedTextField(
                        value = password,
                        onValueChange = onPassword,
                        label = { Text(stringResource(S.string.auth_password)) },
                        leadingIcon = { Icon(AtIcons.Lock, null, Modifier.size(20.dp), tint = c.textMuted) },
                        trailingIcon = {
                            val label = stringResource(if (showPassword) S.string.auth_hide_password else S.string.auth_show_password)
                            Box(
                                Modifier
                                    .size(40.dp)
                                    .clip(CircleShape)
                                    .clickable(role = Role.Button) { showPassword = !showPassword }
                                    .semantics { contentDescription = label },
                                contentAlignment = Alignment.Center
                            ) {
                                Icon(if (showPassword) AtIcons.EyeOff else AtIcons.Eye, null, Modifier.size(20.dp), tint = c.textMuted)
                            }
                        },
                        singleLine = true,
                        visualTransformation = if (showPassword) VisualTransformation.None else PasswordVisualTransformation(),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Done),
                        keyboardActions = KeyboardActions(onDone = { if (!busy) onSubmit() }),
                        modifier = Modifier.fillMaxWidth()
                    )
                    Row(Modifier.fillMaxWidth().offset(y = (-6).dp), horizontalArrangement = Arrangement.End) {
                        TextButton(onClick = onForgot) { Text(stringResource(S.string.auth_forgot_password)) }
                    }
                    ErrorText(error)
                    BusyButton(stringResource(S.string.auth_sign_in_button), busy, onSubmit)
                    if (onSms != null) {
                        TextButton(onClick = onSms, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.auth_sms_link)) }
                    }
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        HorizontalDivider(Modifier.weight(1f), color = c.divider)
                        Text(stringResource(S.string.auth_new_here), style = At.type.caption, color = c.textMuted)
                        HorizontalDivider(Modifier.weight(1f), color = c.divider)
                    }
                    OutlinedButton(onClick = onSignUp, modifier = Modifier.fillMaxWidth()) {
                        Text(stringResource(S.string.auth_create_account))
                    }
                }
            }
            Row(
                Modifier.offset(y = (-40).dp).padding(horizontal = 24.dp).navigationBarsPadding(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Icon(AtIcons.ShieldCheck, null, Modifier.size(14.dp), tint = c.textFaint)
                Text(stringResource(S.string.auth_secure_note), style = At.type.caption, color = c.textFaint, textAlign = TextAlign.Center)
            }
        }
    }
}

/** The gradient top: the mark, the app's name and what it is for, or the institution's own logo and words. Soft circles give it depth. */
@Composable
private fun Hero(brand: Brand?, logo: ImageBitmap?) {
    val bangla = LocalConfiguration.current.locales[0].language == "bn"
    val fg = AtHero.content
    val glass = AtHero.glass
    Box(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(bottomStart = 32.dp, bottomEnd = 32.dp))
            .background(AtHero.brush)
            .drawBehind {
                drawCircle(
                    Color.White.copy(alpha = 0.07f),
                    radius = size.width * 0.42f,
                    center = Offset(
                        size.width * 0.95f,
                        size.height * 0.1f
                    )
                )
                drawCircle(
                    Color.White.copy(alpha = 0.05f),
                    radius = size.width * 0.3f,
                    center = Offset(
                        size.width * 0.05f,
                        size.height * 0.95f
                    )
                )
            }
    ) {
        Column(
            Modifier.statusBarsPadding().fillMaxWidth().padding(start = 24.dp, end = 24.dp, top = 40.dp, bottom = 88.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            if (brand != null && logo != null) {
                Image(
                    logo,
                    brand.name,
                    Modifier.size(68.dp).clip(RoundedCornerShape(19.dp)).background(Color.White).padding(6.dp),
                    contentScale = ContentScale.Fit
                )
            } else {
                AppMark(68.dp, glass, fg)
            }
            Spacer(Modifier.height(4.dp))
            Text(
                if (brand == null) {
                    stringResource(S.string.app_name)
                } else {
                    brand.loginTitle ?: stringResource(
                        S.string.is_brand_default_title,
                        brand.nameBn?.takeIf { bangla && it.isNotBlank() } ?: brand.name
                    )
                },
                style = At.type.title.copy(fontSize = 27.sp, lineHeight = 34.sp, fontWeight = FontWeight.Bold),
                color = fg,
                textAlign = TextAlign.Center
            )
            Text(
                brand?.loginNote ?: stringResource(if (brand == null) S.string.auth_tagline else S.string.is_brand_default_note),
                style = At.type.body,
                color = AtHero.contentMuted,
                textAlign = TextAlign.Center
            )
        }
    }
}
