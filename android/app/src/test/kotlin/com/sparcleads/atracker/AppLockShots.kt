package com.sparcleads.atracker

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.AppLockPolicy
import com.sparcleads.atracker.core.ui.AppTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** App lock (D247, fingerprint D263): the PIN pad, choosing a PIN when the institution requires it, and More → App lock. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h900dp-xhdpi")
class AppLockShots {
    @get:Rule val rule = createComposeRule()

    private fun shot(name: String, content: @Composable () -> Unit) {
        rule.setContent { AppTheme { content() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/$name.png")
    }

    @Test fun locked() = shot("applock-locked") { AppLockPad(check = { false }, onUnlocked = {}, onSignOut = {}) }

    @Test fun lockedFinger() = shot("applock-locked-finger") {
        AppLockPad(check = { false }, onUnlocked = {}, onSignOut = {}, finger = FingerAsk { })
    }

    @Test fun setupRequired() = shot("applock-setup-required") { PinSetup(required = true, onDone = {}, onCancel = null) }

    @Test fun settings() = shot("applock-settings") {
        AppLockSettingsBody(AppLockPolicy("optional", 15), hasPin = true, minutes = 5, onSetPin = {
        }, onTurnOff = {}, onMinutes = {}, onBack = {})
    }

    @Test fun settingsFinger() = shot("applock-settings-finger") {
        AppLockSettingsBody(AppLockPolicy("optional", 15), hasPin = true, minutes = 5, onSetPin = {
        }, onTurnOff = {}, onMinutes = {}, onBack = {}, finger = FingerState.READY, fingerOn = true)
    }

    @Test fun settingsFingerNone() = shot("applock-settings-finger-none") {
        AppLockSettingsBody(AppLockPolicy("required", 5), hasPin = true, minutes = 5, onSetPin = {
        }, onTurnOff = {}, onMinutes = {}, onBack = {}, finger = FingerState.NONE_ADDED)
    }

    @Test fun settingsRequired() = shot("applock-settings-required") {
        AppLockSettingsBody(AppLockPolicy("required", 5), hasPin = false, minutes = 5, onSetPin = {
        }, onTurnOff = {}, onMinutes = {}, onBack = {})
    }
}
