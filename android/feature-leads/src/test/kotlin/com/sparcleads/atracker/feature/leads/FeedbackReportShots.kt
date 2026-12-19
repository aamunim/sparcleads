package com.sparcleads.atracker.feature.leads

import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.FeedbackDay
import com.sparcleads.atracker.core.model.FeedbackHost
import com.sparcleads.atracker.core.model.FeedbackKind
import com.sparcleads.atracker.core.model.FeedbackReport
import com.sparcleads.atracker.core.model.FeedbackReportAnswer
import com.sparcleads.atracker.core.model.FeedbackSkip
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.AtScreen
import java.time.LocalDate
import java.time.ZoneId
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Reports → Applicant feedback (D243). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h2600dp-xhdpi")
class FeedbackReportShots {
    @get:Rule val rule = createComposeRule()

    private val zone = ZoneId.of("Asia/Dhaka")
    private val today = LocalDate.now(zone)

    private fun at(days: Long) = today.minusDays(days).atTime(15, 0).atZone(zone).toInstant().toString()

    private val report = FeedbackReport(
        sent = 48,
        answeredOfSent = 21,
        expired = 9,
        answered = 22,
        average = 4.1,
        before = 3.7,
        low = 3,
        contactOk = 2,
        commentsN = 8,
        counts = listOf(1, 2, 3, 6, 10),
        days = (0L..5L).map {
            FeedbackDay(today.minusDays(it * 2).toString(), answered = (5 - it).toInt().coerceAtLeast(1), average = 4.0)
        },
        hosts = listOf(
            FeedbackHost("u1", "করিম", sent = 25, answered = 12, average = 4.4),
            FeedbackHost("u2", "সুমি আক্তার", sent = 18, answered = 8, average = 3.6, low = 2),
            FeedbackHost(null, null, sent = 5, answered = 2, average = 4.0, low = 1)
        ),
        kinds = listOf(FeedbackKind("visit", 22, 4.1)),
        skipped = listOf(FeedbackSkip("opted_out", 3), FeedbackSkip("no_number", 1)),
        answers = listOf(
            FeedbackReportAnswer(
                "l1",
                "নীলা আক্তার",
                2,
                "দুপুরে অফিস বন্ধ ছিল, অনেকক্ষণ অপেক্ষা করতে হয়েছে।",
                true,
                at(1),
                "visit",
                "সুমি আক্তার"
            ),
            FeedbackReportAnswer("l2", "রাহিম উদ্দিন", 5, "অফিসের সবাই খুব আন্তরিক ছিলেন।", false, at(2), "visit", "করিম"),
            FeedbackReportAnswer("l3", "তানভীর হাসান", 4, null, false, at(3), "visit", "করিম")
        )
    )

    private fun shot(name: String, data: FeedbackReport?, filter: String = FeedbackReport.ALL) {
        rule.setContent {
            AppTheme {
                AtScreen("আবেদনকারীর মতামত", onBack = {}) {
                    FeedbackReportBody("30", {}, data, null, {}, filter, {}, zone, {})
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/$name.png")
    }

    @Test fun feedbackReport() = shot("report-feedback", report)

    @Test fun feedbackReportLow() = shot("report-feedback-low", report, FeedbackReport.LOW)

    @Test fun feedbackReportEmpty() = shot("report-feedback-empty", FeedbackReport(skipped = listOf(FeedbackSkip("sms_off", 4))))
}
