package com.sparcleads.atracker

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.data.TotpSetup
import com.sparcleads.atracker.core.model.AccountRules
import com.sparcleads.atracker.core.model.MyProfile
import com.sparcleads.atracker.core.model.SecurityStatus
import com.sparcleads.atracker.core.model.UserSession
import com.sparcleads.atracker.core.ui.AppTheme
import java.time.Instant
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** More → my account (D226) in Bangla, with made-up sample data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1100dp-xhdpi")
class AccountShots {
    @get:Rule val rule = createComposeRule()

    private val now = Instant.parse("2026-12-10T10:00:00Z")
    private val profile = MyProfile("রাফিদ হাসান", "rafid@example.com", "01300000123", null)
    private val sessions = listOf(
        UserSession("s1", "this-phone", "Samsung A15 · Android 14", "android", "1.4.0", "2026-10-03T08:00:00Z", "2026-12-10T09:59:50Z"),
        UserSession(
            "s2",
            "other-phone",
            "Xiaomi Redmi 13 · Android 14",
            "android",
            "1.3.2",
            "2026-11-01T08:00:00Z",
            "2026-12-10T08:00:00Z"
        ),
        UserSession("s3", "web-1", "Chrome", "web", null, "2026-11-20T08:00:00Z", "2026-12-05T08:00:00Z")
    )

    private fun shot(name: String, dark: Boolean = false, content: @Composable () -> Unit) {
        rule.setContent { AppTheme(darkTheme = dark) { content() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/$name.png")
    }

    @Test fun profile() = shot("account-profile") {
        ProfileForm(
            profile, null, "মালিক", "গ্রিনফিল্ড কলেজ", "রাফিদ হাসান", "01300000123", "", false, null, false,
            {}, {}, {}, {}, {}, {}, {}, {}
        )
    }

    @Test fun profileEmailPending() = shot("account-profile-email-pending") {
        ProfileForm(
            profile.copy(email = "rafid@example.com"), null, "মালিক", "গ্রিনফিল্ড কলেজ", "রাফিদ হাসান", "01300000123", "", false,
            null, false, {}, {}, {}, {}, {}, {}, {}, {}, pendingEmail = "rafid.hasan@example.com"
        )
    }

    @Test fun password() = shot("account-password") {
        PasswordForm(
            "rafid@example.com", "xxxxxxxx", "Nodi-Pahar-2026", "Nodi-Pahar-2026",
            AccountRules.passwordChecks("Nodi-Pahar-2026", listOf("রাফিদ হাসান", "01300000123")),
            true, false, null, {}, {}, {}, {}, {}, {}
        )
    }

    @Test fun securityOff() = shot("account-security") {
        SecurityOverview(
            SecurityView(SecurityStatus(requiredFrom = "2026-12-01T00:00:00Z"), null, sessions, "this-phone", "গ্রিনফিল্ড কলেজ"),
            null, false, null, null, now, {}, {}, {}, {}, {}, {}, {}, {}
        )
    }

    @Test fun securityOnDark() = shot("account-security-on-dark", dark = true) {
        SecurityOverview(
            SecurityView(SecurityStatus(recoveryCodesLeft = 7, aal = "aal2"), "factor-1", sessions.take(2), "this-phone"),
            null, false, null, null, now, {}, {}, {}, {}, {}, {}, {}, {}
        )
    }

    @Test fun setup() = shot("account-2fa-setup") {
        AuthenticatorSetup(TotpSetup("f", "JBSWY3DPEHPK3PXPJBSWY3DP", "otpauth://totp/x"), "1234", false, null, {}, {}, {}, {}, {})
    }

    @Test fun codes() = shot("account-2fa-codes") {
        RecoveryCodesScreen(
            listOf(
                "ab3de-fg7hk", "mn2pq-rs4tv", "wx5yz-ab6cd", "ef8gh-jk9mn", "pq2rs-tu3vw",
                "xy4za-bc5de", "fg6hj-km7np", "qr8st-uv9wx", "yz2ab-cd3ef", "gh4jk-mn5pq"
            ),
            false,
            {},
            {},
            {},
            {}
        )
    }

    @Test fun delete() = shot("account-delete") {
        DeleteForm("rafid@example.com", "", "", "", false, null, {}, {}, {}, {}, {})
    }
}
