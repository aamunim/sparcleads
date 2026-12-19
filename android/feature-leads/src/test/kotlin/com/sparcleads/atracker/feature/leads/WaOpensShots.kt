package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.WaDay
import com.sparcleads.atracker.core.model.WaOpen
import com.sparcleads.atracker.core.model.WaOpenSummary
import com.sparcleads.atracker.core.model.WaTemplateRef
import com.sparcleads.atracker.core.model.WaUnsure
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import java.time.LocalDate
import java.time.ZoneId
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** WhatsApp opens (D242): the sheet on return, the lead page card, and fixing not-sure opens. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1200dp-xhdpi")
class WaOpensShots {
    @get:Rule val rule = createComposeRule()

    private val zone = ZoneId.of("Asia/Dhaka")
    private val today = LocalDate.now(zone)

    private fun at(daysAgo: Long, hour: Int, minute: Int = 0) =
        today.minusDays(daysAgo).atTime(hour, minute).atZone(zone).toInstant().toString()

    private fun shot(name: String, content: @androidx.compose.runtime.Composable () -> Unit) {
        rule.setContent {
            AppTheme {
                Box(Modifier.background(At.colors.background)) { content() }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/$name.png")
    }

    @Test
    fun returnSheet() = shot("wa-return-sheet") {
        WaReturnBody(
            WaOpen("wa-1", "l1", "রাহিম উদ্দিন", "template", templateId = "t1", templateName = "ফি-এর তথ্য", withText = true, openedAt = 0),
            onAnswer = {}
        )
    }

    @Test
    fun summaryCard() = shot("wa-lead-card") {
        Column(Modifier.padding(16.dp)) {
            WaSummaryBody(
                WaOpenSummary(
                    opens = 6,
                    sent = 3,
                    called = 1,
                    estimated = 1,
                    replies = 2,
                    days = listOf(
                        WaDay(
                            today.toString(), "u1", "করিম", opens = 3, sent = 2, unknown = 1,
                            templates = listOf(WaTemplateRef("t1", "ফি-এর তথ্য")), firstAt = at(0, 10, 5), lastAt = at(0, 15, 40)
                        ),
                        WaDay(
                            today.minusDays(1).toString(),
                            "u2",
                            "সুমি",
                            opens = 2,
                            sent = 1,
                            called = 1,
                            firstAt = at(1, 11),
                            lastAt = at(1, 17)
                        )
                    ),
                    unsure = listOf(WaUnsure("o1", at(0, 15, 40), "lead_page", withText = true, estimated = true))
                ),
                zone,
                onFix = {}
            )
        }
    }

    @Test
    fun fixSheet() = shot("wa-fix-sheet") {
        WaFixBody(
            listOf(
                WaUnsure("o1", at(0, 15, 40), "lead_page", withText = true, estimated = true),
                WaUnsure("o2", at(2, 12, 10), "template", template = "ভর্তির শেষ তারিখ", withText = true)
            ),
            zone,
            null
        ) { _, _ -> }
    }
}
