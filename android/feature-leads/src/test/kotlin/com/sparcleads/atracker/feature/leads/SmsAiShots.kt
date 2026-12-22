package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.SmsAiGroup
import com.sparcleads.atracker.core.model.SmsAiResult
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The inside of "SMS with AI" (D313), with made-up drafts. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1000dp-xhdpi")
class SmsAiShots {
    @get:Rule val rule = createComposeRule()

    @Test
    fun drafts() {
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.fillMaxWidth().background(At.colors.background).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    SmsAiBody(
                        form = SmsAiForm(goal = "ভর্তির শেষ তারিখ ৩০ নভেম্বর", parts = 2),
                        canImprove = true,
                        drafts = listOf("প্রিয় {first_name}, {course} কোর্সে ভর্তির শেষ তারিখ ৩০ নভেম্বর। যোগাযোগ: {owner_phone}"),
                        busy = false,
                        error = null,
                        onChange = {},
                        onWrite = {},
                        onUse = {}
                    )
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/sms-ai.png")
    }

    @Test
    fun plan() {
        val r = SmsAiResult(
            status = "done",
            suggestions = listOf(
                SmsAiGroup(
                    "visit_soon",
                    count = 8,
                    why = "কাল আসার কথা, মনে করিয়ে দিলে বেশি জন আসবেন।",
                    message = "প্রিয় {first_name}, ক্যাম্পাসে আপনার অপেক্ষায় থাকব। কোনো প্রশ্ন থাকলে কল করুন: {owner_phone}"
                ),
                SmsAiGroup(
                    "papers_missing",
                    "admitted",
                    23,
                    why = "ভর্তি শেষ করতে কাগজ লাগবে।",
                    message = "প্রিয় {name}, আপনার কিছু কাগজ এখনো বাকি।"
                )
            ),
            others = listOf(SmsAiGroup("quiet_14", count = 140), SmsAiGroup("not_now_1_6m", "not_now", 61))
        )
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.fillMaxWidth().background(At.colors.background).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    SmsPlanCard {}
                    SmsPlanBody(SmsPlan(result = r, used = "visit_soon"), busy = false, error = null, onChange = {}, onAsk = {}, onUse = {})
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/sms-plan.png")
    }
}
