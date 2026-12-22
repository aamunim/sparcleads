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
import java.time.ZoneId
import java.time.ZonedDateTime
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The long-press action sheet and the bulk bar (D279). Names and numbers are made up. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h900dp-xhdpi")
class LeadActionShots {
    @get:Rule val rule = createComposeRule()

    private val zone = ZoneId.of("Asia/Dhaka")
    private val now = ZonedDateTime.of(2026, 12, 21, 11, 0, 0, 0, zone)
    private val lookups = Lookups(
        stages = listOf(
            Stage("s1", "new", "New", nameBn = "নতুন", color = "#64748B", sortOrder = 1),
            Stage("s2", "counselling", "Counselling", nameBn = "কাউন্সেলিং", color = "#0369A1", sortOrder = 2),
            Stage("s3", "visit", "Campus visit", nameBn = "ক্যাম্পাস ভিজিট", color = "#7C3AED", sortOrder = 3, askDate = true),
            Stage("s4", "papers", "Papers", nameBn = "কাগজপত্র", color = "#059669", sortOrder = 4)
        )
    )
    private val row = LeadRow(
        "1",
        "তানভীর হাসান",
        phone = "01300004521",
        stageId = "s2",
        createdAt = now.minusDays(9).toInstant().toString(),
        lastTouch = LastTouch("call", now.minusHours(3).toInstant().toString(), outcome = "connected")
    )
    private val h = LeadActionHandlers(onCall = {}, onSms = {}, onGive = {}, onNotNow = {})

    private fun shot(name: String, mode: String, dark: Boolean = false) {
        rule.setContent {
            AppTheme(darkTheme = dark) {
                Column(
                    Modifier.fillMaxWidth().background(At.colors.surface).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(16.dp)
                ) {
                    LeadActionBody(row, lookups, zone, mode, false, null, h, {}, {}, {}, {}, {}, now = now)
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/$name.png")
    }

    @Test fun main() = shot("lead-actions", "main")

    @Test fun mainDark() = shot("lead-actions-dark", "main", dark = true)

    @Test fun next() = shot("lead-actions-next", "next")

    @Test fun stage() = shot("lead-actions-stage", "stage")

    @Test fun bulk() {
        rule.setContent {
            AppTheme {
                BulkTiles({}, {}, {}, {}, {}, {}, {}, {}, {})
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/lead-bulk-tiles.png")
    }
}
