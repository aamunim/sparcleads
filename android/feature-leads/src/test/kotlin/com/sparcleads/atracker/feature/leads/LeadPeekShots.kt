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
import com.sparcleads.atracker.core.model.LastTouch
import com.sparcleads.atracker.core.model.LeadRow
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.Stage
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import java.time.Instant
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The peek sheet behind a lead card's last call or note (D277). Names and numbers are made up. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h900dp-xhdpi")
class LeadPeekShots {
    @get:Rule val rule = createComposeRule()

    private val zone = ZoneId.of("Asia/Dhaka")
    private val now = Instant.parse("2026-12-21T08:00:00Z")
    private fun at(hours: Long) = now.plus(hours, ChronoUnit.HOURS).toString()
    private val state =
        LeadsState(lookups = Lookups(stages = listOf(Stage("s2", "counselling", "Counselling", nameBn = "কাউন্সেলিং", color = "#0369A1"))))
    private val row = LeadRow("1", "তানভীর হাসান", phone = "01300004521", stageId = "s2", nextFollowUpAt = at(3), createdAt = at(-200))

    private fun shot(name: String, peek: LeadPeek, dark: Boolean = false) {
        rule.setContent {
            AppTheme(darkTheme = dark) {
                Column(
                    Modifier.fillMaxWidth().background(At.colors.surface).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    LastTouchStrip(peek.touches?.firstOrNull() ?: LastTouch("note", at(-1)), row.name, zone) {}
                    LeadPeekBody(row, state, peek, zone, now) {}
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/$name.png")
    }

    private val touches = listOf(
        LastTouch(
            "call",
            at(-2),
            by = "করিম",
            outcome = "connected",
            durationSec = 95,
            text = "হোস্টেল চান; রবিবার বাবা কাগজ নিয়ে আসবেন।"
        ),
        LastTouch("note", at(-26), by = "রিনা", text = "বৃত্তির কথা জিজ্ঞেস করেছেন।"),
        LastTouch("call", at(-50), by = "করিম", outcome = "no_answer", channel = "whatsapp")
    )

    @Test fun peek() = shot("lead-peek", LeadPeek("1", touches = touches))

    @Test fun peekDark() = shot("lead-peek-dark", LeadPeek("1", touches = touches), dark = true)

    @Test fun peekEmpty() = shot("lead-peek-empty", LeadPeek("1", touches = emptyList(), noteError = ""))
}
