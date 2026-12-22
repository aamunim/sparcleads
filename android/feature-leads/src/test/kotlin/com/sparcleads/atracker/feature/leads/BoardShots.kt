package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.LeadRow
import com.sparcleads.atracker.core.model.LookupItem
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

/** The redesigned pipeline board (D284): header with stage bar and tabs, and one lane. Names and numbers are made up. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h900dp-xhdpi")
class BoardShots {
    @get:Rule val rule = createComposeRule()

    private val zone = ZoneId.of("Asia/Dhaka")
    private val now = Instant.parse("2026-12-21T05:00:00Z")
    private fun at(hours: Long) = now.plus(hours, ChronoUnit.HOURS).toString()

    private val stages = listOf(
        Stage("s1", "new", "New", nameBn = "নতুন", color = "#64748B"),
        Stage("s2", "counselling", "Counselling", nameBn = "কাউন্সেলিং", color = "#0369A1"),
        Stage("s3", "visit", "Visit", nameBn = "ক্যাম্পাস ভিজিট", color = "#7C3AED"),
        Stage("s4", "papers", "Papers", nameBn = "কাগজপত্র", color = "#B45309")
    )
    private val rows = listOf(
        LeadRow(
            "1",
            "তানভীর হাসান",
            phone = "01300004521",
            stageId = "s2",
            rating = "hot",
            nextFollowUpAt = at(-1),
            lastContactedAt = at(-96),
            createdAt = at(-300),
            stageSince = at(-72)
        ),
        LeadRow(
            "2",
            "মাহিন ইসলাম",
            phone = "01300004522",
            stageId = "s2",
            nextFollowUpAt = at(2),
            lastContactedAt = at(-48),
            createdAt = at(-300),
            stageSince = at(-400)
        ),
        LeadRow(
            "3",
            "নুসরাত জাহান",
            phone = "01300004523",
            stageId = "s2",
            rating = "warm",
            nextFollowUpAt = at(5),
            lastContactedAt = at(-2),
            createdAt = at(-300)
        ),
        LeadRow("4", "আরিফ হোসেন", phone = "01300004524", stageId = "s2", nextFollowUpAt = at(26), createdAt = at(-300)),
        LeadRow(
            "5",
            "ফারহানা মিম",
            phone = "01300004525",
            stageId = "s2",
            lastContactedAt = at(-360),
            createdAt = at(-400),
            stageSince = at(-400)
        )
    )
    private val columns = listOf(
        BoardColumn(stages[0], total = 62),
        BoardColumn(stages[1], rows = rows, total = 48, late = 3, today = 11, stuck = 6),
        BoardColumn(stages[2], total = 34),
        BoardColumn(stages[3], total = 22)
    )

    private fun shot(name: String, dark: Boolean = false, dropOn: String? = null) {
        rule.setContent {
            AppTheme(darkTheme = dark) {
                Column(Modifier.fillMaxWidth().background(At.colors.background)) {
                    BoardCourses(listOf(LookupItem("bba", "BBA"), LookupItem("cse", "CSE"), LookupItem("eee", "EEE")), "bba") {}
                    BoardHeader(columns, current = 1, onPick = {}, dropTarget = dropOn, dragging = dropOn != null)
                    BoardLane(
                        columns[1],
                        zone,
                        now,
                        onOpen = {},
                        onLongPress = {},
                        onCall = {},
                        modifier = Modifier.padding(16.dp).width(300.dp).height(560.dp)
                    )
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/$name.png")
    }

    @Test fun board() = shot("board")

    @Test fun boardDark() = shot("board-dark", dark = true)

    // D297: a card held over the "Visit" tab
    @Test fun boardDrag() = shot("board-drag", dropOn = "s3")
}
