package com.sparcleads.atracker

import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.MyQuietHours
import com.sparcleads.atracker.core.model.NoticeKind
import com.sparcleads.atracker.core.model.QuietHours
import com.sparcleads.atracker.core.model.QuietWindow
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.feature.leads.MyQuietHoursBody
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** More → My quiet hours (D265) in Bangla. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h900dp-xhdpi")
class MyQuietHoursShots {
    @get:Rule val rule = createComposeRule()

    @Test fun myQuietHours() {
        rule.setContent {
            AppTheme {
                MyQuietHoursBody(
                    data = MyQuietHours(QuietWindow("22:00", "08:00"), QuietWindow("21:00", "09:00")),
                    draft = QuietHours(21 * 60, 9 * 60), changed = false, loadError = null, error = null, saved = false, busy = false,
                    onChange = {}, onSave = {}, onRetry = {}, onBack = {}
                )
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/my-quiet-hours.png")
    }

    @Test fun myQuietHoursOwner() {
        rule.setContent {
            AppTheme {
                MyQuietHoursBody(
                    data = MyQuietHours(QuietWindow("22:00", "08:00"), null),
                    draft = null, changed = false, loadError = null, error = null, saved = false, busy = false,
                    onChange = {}, onSave = {}, onRetry = {}, onBack = {},
                    kinds = listOf(
                        NoticeKind("assigned", titleEn = "Lead given to you", titleBn = "আপনাকে লিড দেওয়া হয়েছে"),
                        NoticeKind("follow_up", titleEn = "Next call", titleBn = "পরের কল"),
                        NoticeKind("lead_admitted", titleEn = "Lead admitted", titleBn = "লিড ভর্তি হয়েছে"),
                        NoticeKind("leaderboard", titleEn = "Leaderboard", titleBn = "লিডারবোর্ড")
                    ),
                    muted = setOf("leaderboard")
                )
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/my-quiet-hours-owner.png")
    }
}
