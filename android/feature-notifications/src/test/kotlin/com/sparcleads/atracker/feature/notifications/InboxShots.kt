package com.sparcleads.atracker.feature.notifications

import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.Notice
import com.sparcleads.atracker.core.model.UnreadCounts
import com.sparcleads.atracker.core.ui.AppTheme
import java.time.Instant
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The inbox with sample notices (mockup #12). Names are made up. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "w390dp-h900dp-xhdpi")
class InboxShots {
    @get:Rule val rule = createComposeRule()

    private val now = Instant.parse("2026-12-03T06:00:00Z")

    private val notices = listOf(
        Notice("1", "security", "Someone asked to sign in", "Tania · new phone", urgent = true, createdAt = "2026-12-03T04:00:00Z"),
        Notice("2", "handover", "Mizan handed you 6 leads", "“Call them before Saturday”", createdAt = "2026-12-03T04:15:00Z"),
        Notice("3", "lead_admitted", "Admitted: Nusrat Jahan", "BBA · 2 steps left", createdAt = "2026-12-03T03:40:00Z"),
        Notice("4", "discount", "Concession request · Tanvir Hasan", "৳3,500 merit", createdAt = "2026-12-03T03:05:00Z", readAt = "x"),
        Notice(
            "5",
            "auto_assigned",
            "5 new leads from the apply form",
            "Assigned to you",
            createdAt = "2026-12-02T13:52:00Z",
            readAt = "x"
        ),
        Notice("6", "missed_call", "Missed call from Rafiq Islam", "", createdAt = "2026-12-02T10:30:00Z", readAt = "x")
    )

    @Test fun inbox() {
        rule.setContent {
            AppTheme {
                InboxContent(
                    InboxState(notices = notices, counts = UnreadCounts(3), loading = false),
                    notificationsAllowed = false,
                    testMessage = null,
                    onTurnOn = {}, onTest = {}, onMarkAll = {}, onRetry = {}, onMore = {}, onOpen = {}, onBack = {},
                    now = now
                )
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/notifications/inbox.png")
    }
}
