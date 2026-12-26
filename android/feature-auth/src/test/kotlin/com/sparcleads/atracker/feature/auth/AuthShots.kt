package com.sparcleads.atracker.feature.auth

import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.Brand
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.TextButton
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The sign-in, a message page with the app header, and start-up, light and dark (D223). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "w390dp-h844dp-xhdpi")
class AuthShots {
    @get:Rule val rule = createComposeRule()

    private fun shot(name: String, dark: Boolean = false, content: @Composable () -> Unit) {
        rule.setContent { AppTheme(darkTheme = dark) { content() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/auth/$name.png")
    }

    @Composable
    private fun SignIn(error: String? = null, brand: Brand? = null) = SignInLayout(
        email = "rahim@greenfield.edu.bd",
        onEmail = {},
        password = "secret-pass",
        onPassword = {},
        error = error,
        busy = false,
        onSubmit = {},
        onForgot = {},
        onSignUp = {},
        brand = brand
    )

    @Test fun signInBrand() = shot("sign-in-brand") {
        SignIn(brand = Brand("1", "Greenfield College", loginTitle = "Greenfield admission office", loginNote = "Session 2027"))
    }

    @Test fun signIn() = shot("sign-in") { SignIn() }

    @Test fun signInDark() = shot("sign-in-dark", dark = true) { SignIn() }

    @Test fun signInError() = shot("sign-in-error") { SignIn("Invalid login credentials") }

    @Test fun smsNumber() = shot("sms-number") { Sms(sent = false) }

    @Test fun smsCode() = shot("sms-code") { Sms(sent = true) }

    @Composable
    private fun Sms(sent: Boolean) = SmsSignInBody(
        phone = "01300000001",
        onPhone = {},
        code = if (sent) "123" else "",
        onCode = {},
        sent = sent,
        wait = 24,
        busy = false,
        error = null,
        onSend = {},
        onVerify = {},
        onChangeNumber = {},
        onBack = {}
    )

    @Test fun message() = shot("message") {
        MessageScreen("Waiting for approval", "Greenfield College will let you in soon.") {
            TextButton(onClick = {}) { Text("Check again") }
        }
    }

    @Test fun loadingDark() = shot("loading-dark", dark = true) { LoadingScreen() }
}
