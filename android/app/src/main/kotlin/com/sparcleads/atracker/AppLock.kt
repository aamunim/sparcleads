package com.sparcleads.atracker

import android.content.Context
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import com.sparcleads.atracker.core.data.SecurityRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.AppLockPolicy
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.core.ui.TextButton
import java.security.MessageDigest
import java.security.SecureRandom
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * App lock on this phone (§1.26.4, D247): a 4–6 digit PIN asked when the app comes back after the
 * chosen wait. The institution's policy turns it off, leaves it to each person, or requires it, and
 * caps the wait. The PIN is kept only as a salted hash on this phone and is removed at sign-out.
 */
internal object AppLockStore {
    private const val PREFS = "app_lock"
    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun hasPin(context: Context) = prefs(context).getString("hash", null) != null

    fun setPin(context: Context, pin: String) {
        val salt = ByteArray(16).also { SecureRandom().nextBytes(it) }.joinToString("") { "%02x".format(it) }
        prefs(
            context
        ).edit().putString("salt", salt).putString("hash", hash(salt, pin)).putInt("len", pin.length).putInt("wrong", 0).apply()
    }

    fun check(context: Context, pin: String): Boolean {
        val p = prefs(context)
        val salt = p.getString("salt", null) ?: return false
        return MessageDigest.isEqual(hash(salt, pin).toByteArray(), p.getString("hash", "").orEmpty().toByteArray())
    }

    fun pinLength(context: Context) = prefs(context).getInt("len", 4)

    fun clear(context: Context) = prefs(context).edit().clear().apply()

    /** The wait the person chose, in minutes (5 unless changed). */
    fun chosenMin(context: Context) = prefs(context).getInt("minutes", 5)

    fun setChosenMin(context: Context, minutes: Int) = prefs(context).edit().putInt("minutes", minutes).apply()

    fun wrong(context: Context) = prefs(context).getInt("wrong", 0)

    fun setWrong(context: Context, n: Int) = prefs(context).edit().putInt("wrong", n).apply()

    /** The last policy seen, so the lock works before the server answers (or offline). */
    fun policy(context: Context) = AppLockPolicy(
        prefs(context).getString("mode", "optional") ?: "optional",
        prefs(context).getInt("max", 15)
    )

    fun savePolicy(context: Context, policy: AppLockPolicy) =
        prefs(context).edit().putString("mode", policy.mode).putInt("max", policy.maxTimeoutMin).apply()

    private fun hash(salt: String, pin: String): String =
        MessageDigest.getInstance("SHA-256").digest("$salt:$pin".toByteArray()).joinToString("") { "%02x".format(it) }
}

/** Shows [content], or the PIN screen when the app is locked, or the PIN set-up when the institution requires a lock. */
@Composable
fun AppLockGate(security: SecurityRepository, institutionId: String, onSignOut: () -> Unit, content: @Composable () -> Unit) {
    val context = LocalContext.current
    var policy by remember { mutableStateOf(AppLockStore.policy(context)) }
    var hasPin by remember { mutableStateOf(AppLockStore.hasPin(context)) }
    // a fresh start of the app counts as coming back
    var locked by remember { mutableStateOf(hasPin && policy.allowed) }
    var leftAt by remember { mutableStateOf<Long?>(null) }

    LaunchedEffect(institutionId) {
        security.status().onSuccess { s ->
            policy = s.appLock
            AppLockStore.savePolicy(context, s.appLock)
        }
    }
    LifecycleEventEffect(Lifecycle.Event.ON_STOP) { leftAt = System.currentTimeMillis() }
    LifecycleEventEffect(Lifecycle.Event.ON_START) {
        hasPin = AppLockStore.hasPin(context)
        val wait = policy.timeout(AppLockStore.chosenMin(context))
        if (hasPin && policy.allowed && AppLockPolicy.shouldLock(leftAt, System.currentTimeMillis(), wait)) locked = true
        leftAt = null
    }

    when {
        policy.required && !hasPin -> PinSetup(required = true, onDone = { pin ->
            AppLockStore.setPin(context, pin)
            hasPin = true
        }, onCancel = null)
        locked && hasPin && policy.allowed -> AppLockPad(
            check = { AppLockStore.check(context, it) },
            onUnlocked = { locked = false },
            onSignOut = {
                AppLockStore.clear(context)
                onSignOut()
            }
        )
        else -> content()
    }
}

/** The PIN pad shown when the app is locked. Five wrong PINs → wait 30 seconds; ten → signed out. */
@Composable
internal fun AppLockPad(check: (String) -> Boolean, onUnlocked: () -> Unit, onSignOut: () -> Unit) {
    val context = LocalContext.current
    val length = remember { AppLockStore.pinLength(context) }
    var pin by remember { mutableStateOf("") }
    var wrong by remember { mutableIntStateOf(AppLockStore.wrong(context)) }
    var waitSec by remember { mutableIntStateOf(0) }
    var error by remember { mutableStateOf<String?>(null) }
    val wrongText = stringResource(S.string.alock_wrong)
    LaunchedEffect(waitSec) {
        if (waitSec > 0) {
            delay(1000)
            waitSec--
        }
    }
    BackHandler { (context as? android.app.Activity)?.moveTaskToBack(true) }
    PinPad(
        title = stringResource(S.string.alock_title),
        note = when {
            waitSec > 0 -> stringResource(S.string.alock_wait, waitSec)
            else -> error ?: stringResource(S.string.alock_note)
        },
        noteIsError = waitSec > 0 || error != null,
        pin = pin,
        enabled = waitSec == 0,
        dots = length,
        onPin = { next ->
            pin = next
            if (next.length == length && check(next)) {
                AppLockStore.setWrong(context, 0)
                onUnlocked()
            } else if (next.length == length) {
                wrong++
                AppLockStore.setWrong(context, wrong)
                pin = ""
                if (wrong >= 10) onSignOut()
                if (wrong % 5 == 0) waitSec = 30
                error = wrongText.format(10 - wrong)
            }
        },
        extra = {
            TextButton(onClick = onSignOut) { Text(stringResource(S.string.alock_forgot)) }
        }
    )
}

/** Choosing a PIN: type it, then type it again. */
@Composable
internal fun PinSetup(required: Boolean, onDone: (String) -> Unit, onCancel: (() -> Unit)?) {
    var first by remember { mutableStateOf<String?>(null) }
    var pin by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    val easy = stringResource(S.string.alock_pin_easy)
    val mismatch = stringResource(S.string.alock_pin_mismatch)
    if (onCancel != null) BackHandler(onBack = onCancel)
    PinPad(
        title = stringResource(if (first == null) S.string.alock_set_title else S.string.alock_again_title),
        note = error ?: stringResource(if (required) S.string.alock_required_note else S.string.alock_set_note),
        noteIsError = error != null,
        pin = pin,
        enabled = true,
        onPin = { pin = it },
        extra = {
            AtButton(
                stringResource(if (first == null) S.string.alock_next else S.string.alock_save),
                {
                    val f = first
                    when {
                        f == null && !AppLockPolicy.pinOk(pin) -> {
                            error = easy
                            pin = ""
                        }
                        f == null -> {
                            first = pin
                            pin = ""
                            error = null
                        }
                        f != pin -> {
                            error = mismatch
                            first = null
                            pin = ""
                        }
                        else -> onDone(pin)
                    }
                },
                enabled = pin.length >= 4
            )
            if (onCancel != null) TextButton(onClick = onCancel) { Text(stringResource(S.string.common_cancel)) }
        }
    )
}

@Composable
private fun PinPad(
    title: String,
    note: String,
    noteIsError: Boolean,
    pin: String,
    enabled: Boolean,
    onPin: (String) -> Unit,
    dots: Int = 6,
    extra: @Composable () -> Unit
) {
    val c = At.colors
    Box(Modifier.fillMaxSize().background(c.background).safeDrawingPadding(), contentAlignment = Alignment.Center) {
        Column(
            Modifier.widthIn(max = 360.dp).fillMaxWidth().verticalScroll(rememberScrollState()).padding(24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            Box(Modifier.size(56.dp).clip(CircleShape).background(c.info.bg), contentAlignment = Alignment.Center) {
                Icon(AtIcons.Lock, null, Modifier.size(28.dp), tint = c.info.fg)
            }
            Text(title, style = At.type.title, color = c.text, textAlign = TextAlign.Center)
            Text(note, style = At.type.bodySmall, color = if (noteIsError) c.danger.fg else c.textMuted, textAlign = TextAlign.Center)
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                repeat(dots) { i ->
                    val filled = i < pin.length
                    Box(
                        Modifier.size(14.dp).clip(CircleShape)
                            .background(if (filled) c.info.fg else c.surface)
                            .border(1.5.dp, if (filled) c.info.fg else c.outline, CircleShape)
                    )
                }
            }
            val keys = listOf("1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "<")
            keys.chunked(3).forEach { row ->
                Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                    row.forEach { k ->
                        Box(
                            Modifier.size(68.dp).clip(CircleShape)
                                .background(if (k.isEmpty()) c.background else c.surface)
                                .then(
                                    if (k.isEmpty() || !enabled) {
                                        Modifier
                                    } else {
                                        Modifier.clickable(role = Role.Button) {
                                            if (k == "<") {
                                                onPin(pin.dropLast(1))
                                            } else if (pin.length < dots) {
                                                onPin(pin + k)
                                            }
                                        }
                                    }
                                ),
                            contentAlignment = Alignment.Center
                        ) {
                            when (k) {
                                "<" -> Icon(AtIcons.ArrowLeft, stringResource(S.string.alock_erase), Modifier.size(22.dp), tint = c.text)
                                "" -> Unit
                                else -> Text(k, style = At.type.title, color = if (enabled) c.text else c.textMuted)
                            }
                        }
                    }
                }
            }
            Spacer(Modifier.height(4.dp))
            extra()
        }
    }
}

/** More → App lock: turn it on, change the PIN, choose the wait, or turn it off where the policy allows. */
@Composable
fun AppLockSettingsScreen(security: SecurityRepository, onBack: () -> Unit) {
    val context = LocalContext.current
    var policy by remember { mutableStateOf(AppLockStore.policy(context)) }
    var hasPin by remember { mutableStateOf(AppLockStore.hasPin(context)) }
    var minutes by remember { mutableIntStateOf(AppLockStore.chosenMin(context)) }
    var setting by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(Unit) {
        scope.launch {
            security.status().onSuccess { s ->
                policy = s.appLock
                AppLockStore.savePolicy(context, s.appLock)
            }
        }
    }
    if (setting) {
        PinSetup(required = false, onDone = { pin ->
            AppLockStore.setPin(context, pin)
            hasPin = true
            setting = false
        }, onCancel = { setting = false })
        return
    }
    AppLockSettingsBody(
        policy = policy,
        hasPin = hasPin,
        minutes = policy.timeout(minutes),
        onSetPin = { setting = true },
        onTurnOff = {
            AppLockStore.clear(context)
            hasPin = false
        },
        onMinutes = {
            minutes = it
            AppLockStore.setChosenMin(context, it)
        },
        onBack = onBack
    )
}

@Composable
internal fun AppLockSettingsBody(
    policy: AppLockPolicy,
    hasPin: Boolean,
    minutes: Int,
    onSetPin: () -> Unit,
    onTurnOff: () -> Unit,
    onMinutes: (Int) -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    BackHandler(onBack = onBack)
    AtScreen(stringResource(S.string.alock_settings_title), onBack = onBack, subtitle = stringResource(S.string.alock_settings_sub)) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            when {
                !policy.allowed -> Banner(stringResource(S.string.alock_policy_off), c.info, icon = AtIcons.Info)
                policy.required -> Banner(stringResource(S.string.alock_policy_required), c.warn, icon = AtIcons.ShieldCheck)
                else -> Unit
            }
            if (policy.allowed) {
                AtCard {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Icon(AtIcons.Lock, null, Modifier.size(22.dp), tint = if (hasPin) c.ok.fg else c.textMuted)
                        Column(Modifier.weight(1f)) {
                            Text(
                                stringResource(if (hasPin) S.string.alock_is_on else S.string.alock_is_off),
                                style = At.type.label,
                                color = c.text
                            )
                            Text(stringResource(S.string.alock_what), style = At.type.bodySmall, color = c.textMuted)
                        }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        AtButton(
                            stringResource(if (hasPin) S.string.alock_change_pin else S.string.alock_turn_on),
                            onSetPin,
                            kind = if (hasPin) ButtonKind.Outline else ButtonKind.Primary,
                            compact = true
                        )
                        if (hasPin && !policy.required) {
                            AtButton(stringResource(S.string.alock_turn_off), onTurnOff, kind = ButtonKind.DangerOutline, compact = true)
                        }
                    }
                }
                if (hasPin) {
                    AtCard {
                        Text(stringResource(S.string.alock_after), style = At.type.label, color = c.text)
                        Segmented(
                            policy.choices.map {
                                "$it" to if (it == 0) stringResource(S.string.is_sec_now) else stringResource(S.string.is_sec_minutes, it)
                            },
                            "$minutes",
                            { onMinutes(it.toInt()) }
                        )
                        Text(stringResource(S.string.alock_after_note, policy.maxTimeoutMin), style = At.type.caption, color = c.textMuted)
                    }
                }
            }
        }
    }
}
