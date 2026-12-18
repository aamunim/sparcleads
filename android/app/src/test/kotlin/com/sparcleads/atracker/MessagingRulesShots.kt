package com.sparcleads.atracker

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.MessagingInbound
import com.sparcleads.atracker.core.model.MessagingPolicy
import com.sparcleads.atracker.core.model.MessagingRulesInfo
import com.sparcleads.atracker.core.model.MessagingStats
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.feature.leads.MessagingRulesBody
import java.time.Instant
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Communication → Messaging rules (D233) in Bangla, with made-up sample data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h2600dp-xhdpi")
class MessagingRulesShots {
    @get:Rule val rule = createComposeRule()

    private fun shot(name: String, content: @Composable () -> Unit) {
        rule.setContent { AppTheme { content() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/$name.png")
    }

    private val policy = Json.parseToJsonElement(
        """{"promo_requires_opt_in": {"sms": false, "whatsapp": true, "email": false},
            "optout_blocks_transactional": false,
            "keywords": {"stop": ["stop", "unsubscribe", "বন্ধ", "বাতিল"], "stop_all": ["stop all"], "start": ["start", "চালু"]},
            "confirm_text": {"en": "You will not get messages from {institution} any more. Reply START to receive them again.",
                             "bn": "{institution} থেকে আর মেসেজ পাবেন না। আবার পেতে START লিখে পাঠান।"},
            "promo_window": {"start": "09:00", "end": "20:00", "days": ["sat", "sun", "mon", "tue", "wed", "thu"], "hold_on_holidays": false},
            "transactional_window": {"start": "07:00", "end": "22:00"},
            "caps": {"sms_promo_day": 1, "sms_promo_7d": 3, "sms_promo_30d": 8, "wa_promo_day": 1, "wa_promo_7d": 4,
                     "all_day": 2, "transactional_day": 10},
            "freq_cap_action": "skip", "optout_link_in_promo": true, "optout_alert_pct": 3, "call_dnc_mode": "warn"}"""
    ).jsonObject

    private val now = Instant.parse("2026-12-17T08:00:00Z")

    @Test
    fun messagingRules() = shot("mr-rules") {
        MessagingRulesBody(
            info = MessagingRulesInfo(
                policy = policy,
                version = 2,
                canEdit = true,
                inbound = MessagingInbound("k3J9xQ2mZr7Lw4Pd8Tn1Vb6Hc5Fy0Gs3", lastReceivedAt = "2026-12-17T06:00:00Z"),
                stopLinkExample = "https://example.test/i/demo/stop/Ab12Cd34Ef56",
                stats = MessagingStats(optedOut = 34, suppressed7d = 12, waiting = 5)
            ),
            draft = MessagingPolicy.from(policy).withWord("stop", "না"),
            inboundBase = "https://project.supabase.co/functions/v1/sms-inbound/",
            changed = true,
            loadError = null,
            error = null,
            saved = false,
            busy = false,
            now = now,
            onChange = {},
            onCopy = {},
            onRotate = {},
            onSave = {},
            onRetry = {},
            onBack = {}
        )
    }
}
