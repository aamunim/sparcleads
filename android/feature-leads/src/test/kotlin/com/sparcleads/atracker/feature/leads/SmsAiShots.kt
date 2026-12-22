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
}
