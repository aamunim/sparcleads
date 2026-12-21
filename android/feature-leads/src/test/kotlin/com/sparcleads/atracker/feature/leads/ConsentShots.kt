package com.sparcleads.atracker.feature.leads

import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.ConsentEvent
import com.sparcleads.atracker.core.model.ConsentInfo
import com.sparcleads.atracker.core.model.ConsentState
import com.sparcleads.atracker.core.ui.AppTheme
import java.time.ZoneId
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The lead page's Consent card (D275) in Bangla, with made-up data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h900dp-xhdpi")
class ConsentShots {
    @get:Rule val rule = createComposeRule()

    @Test fun consentCard() {
        val phone = ConsentInfo(
            "p1",
            mapOf(
                "sms" to ConsentState("opted_in", "public_form", "2026-12-02T10:00:00Z"),
                "whatsapp" to ConsentState("opted_out", "wa_keyword", "2026-12-15T08:30:00Z")
            ),
            listOf(
                ConsentEvent("whatsapp", "opt_out", "wa_keyword", at = "2026-12-15T08:30:00Z"),
                ConsentEvent("sms", "opt_in", "public_form", at = "2026-12-02T10:00:00Z"),
                ConsentEvent(
                    "whatsapp",
                    "opt_in",
                    "staff_verbal",
                    by = "Rakib Hasan",
                    note = "Said yes on the phone",
                    at = "2026-12-01T09:00:00Z"
                )
            )
        )
        val email = ConsentInfo("e1", mapOf("email" to ConsentState("unknown")))
        rule.setContent { AppTheme { ConsentBody(phone, email, ZoneId.of("Asia/Dhaka"), canEdit = true, onRecord = {}) } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/consent-card.png")
    }
}
