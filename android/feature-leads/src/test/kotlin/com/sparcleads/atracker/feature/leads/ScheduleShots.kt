package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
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

/** The parts of a report's schedule added in D311: the day of the month and the email copy. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h700dp-xhdpi")
class ScheduleShots {
    @get:Rule val rule = createComposeRule()

    @Test
    fun monthlyAndEmail() {
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.fillMaxWidth().background(At.colors.background).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    val days = listOf("রবিবার", "সোমবার", "মঙ্গলবার", "বুধবার", "বৃহস্পতিবার", "শুক্রবার", "শনিবার")
                    Text(scheduleDay("daily", null, null, days), color = At.colors.text)
                    Text(scheduleDay("weekly", 6, null, days), color = At.colors.text)
                    Text(scheduleDay("monthly", null, 5, days), color = At.colors.text)
                    Text(scheduleDay("monthly", null, 31, days), color = At.colors.text)
                    MonthDays(5) {}
                    Text(scheduleMailText(listOf("xlsx", "pdf")), color = At.colors.text)
                    ScheduleMail(true, listOf("xlsx"), onFiles = {}) {}
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/report-schedule.png")
    }
}
