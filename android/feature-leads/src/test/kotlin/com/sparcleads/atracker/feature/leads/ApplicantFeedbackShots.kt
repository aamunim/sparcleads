package com.sparcleads.atracker.feature.leads

import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.ApplicantFeedbackConfig
import com.sparcleads.atracker.core.model.ApplicantFeedbackInfo
import com.sparcleads.atracker.core.model.FeedbackAnswer
import com.sparcleads.atracker.core.model.FeedbackSummary
import com.sparcleads.atracker.core.ui.AppTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Applicant feedback (D241): the last 30 days, then when and how to ask. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h2600dp-xhdpi")
class ApplicantFeedbackShots {
    @get:Rule val rule = createComposeRule()

    private val cfg = ApplicantFeedbackConfig(enabled = true, askAfter = listOf("visit"))
    private val info = ApplicantFeedbackInfo(
        value = cfg.toJson(),
        version = 2,
        canEdit = true,
        smsReady = true,
        linkReady = true,
        summary = FeedbackSummary(sent = 48, answered = 21, average = 4.2, counts = listOf(1, 2, 2, 6, 10)),
        latest = listOf(
            FeedbackAnswer("l1", "রাহিম উদ্দিন", 5, "অফিসের সবাই খুব আন্তরিক ছিলেন।"),
            FeedbackAnswer("l2", "নীলা আক্তার", 2, "দুপুরে অফিস বন্ধ ছিল, অনেকক্ষণ অপেক্ষা করতে হয়েছে।", contactOk = true)
        )
    )

    @Test
    fun feedbackSettings() {
        rule.setContent {
            AppTheme {
                ApplicantFeedbackBody(info, cfg, false, null, null, false, false, {}, {}, {}, {}, {})
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/settings-applicant-feedback.png")
    }

    @Test
    fun feedbackAfterTestByEmail() {
        val c = cfg.copy(askAfter = listOf("visit", "test"), channel = ApplicantFeedbackConfig.EMAIL_SMS)
        rule.setContent {
            AppTheme {
                ApplicantFeedbackBody(info.copy(value = c.toJson()), c, false, null, null, false, false, {}, {}, {}, {}, {})
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/settings-applicant-feedback-test.png")
    }

    @Test
    fun feedbackSmsOff() {
        val off = info.copy(smsReady = false, summary = FeedbackSummary(), latest = emptyList())
        rule.setContent {
            AppTheme {
                ApplicantFeedbackBody(off, ApplicantFeedbackConfig(), false, null, null, false, false, {}, {}, {}, {}, {})
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/settings-applicant-feedback-off.png")
    }
}
