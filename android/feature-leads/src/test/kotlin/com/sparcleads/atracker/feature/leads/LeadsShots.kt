package com.sparcleads.atracker.feature.leads

import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.LeadRow
import com.sparcleads.atracker.core.model.LookupItem
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.Stage
import com.sparcleads.atracker.core.ui.AppTheme
import java.time.Instant
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The Leads list with sample leads (mockup #3). Names and numbers are made up. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "w390dp-h1100dp-xhdpi")
class LeadsShots {
    @get:Rule val rule = createComposeRule()

    private val zone = ZoneId.of("Asia/Dhaka")
    private val now = Instant.now()
    private fun at(hours: Long) = now.plus(hours, ChronoUnit.HOURS).toString()

    private val lookups = Lookups(
        stages = listOf(
            Stage("s1", "new", "New", color = "#2A47B8"),
            Stage("s2", "counselling", "Counselling", color = "#0369A1"),
            Stage("s3", "visited", "Visited", color = "#15803D")
        ),
        sources = listOf(LookupItem("f", "Facebook ad"), LookupItem("r", "Referral"), LookupItem("w", "Walk-in")),
        courses = listOf(LookupItem("bba", "BBA"), LookupItem("cse", "CSE"), LookupItem("eee", "EEE"))
    )

    private val rows = listOf(
        LeadRow(
            "1", "Tanvir Hasan", phone = "01300004521", stageId = "s2", rating = "hot", score = 82, sourceId = "f",
            courseIds = listOf(
                "bba"
            ),
            nextFollowUpAt = at(-20), lastContactedAt = at(-2), createdAt = at(-200), starred = true
        ),
        LeadRow(
            "2", "Sumaiya Akter", phone = "01300004522", stageId = "s1", rating = "warm", sourceId = "r", courseIds = listOf("cse"),
            nextFollowUpAt = at(1), lastContactedAt = at(-5), createdAt = at(-100)
        ),
        LeadRow(
            "3",
            "Rafiq Islam",
            phone = "01300004523",
            stageId = "s1",
            sourceId = "w",
            courseIds = listOf("eee"),
            nextFollowUpAt = at(30),
            createdAt = at(-10)
        ),
        LeadRow(
            "4", "Nusrat Jahan", phone = "01300004524", stageId = "s3", rating = "hot", score = 64, sourceId = "w",
            courseIds = listOf(
                "bba"
            ),
            nextFollowUpAt = at(80), lastContactedAt = at(-72), createdAt = at(-300)
        ),
        LeadRow(
            "5",
            "Jannatul Ferdous",
            phone = "01300004525",
            stageId = "s1",
            courseIds = listOf("cse"),
            createdAt = at(-400),
            closedAt = at(-48)
        )
    )

    private fun shot(name: String, dark: Boolean = false, state: LeadsState) {
        rule.setContent {
            AppTheme(darkTheme = dark) {
                LeadsContent(state, LeadsActions(), zone, canAdd = true, onOpen = {
                }, onAdd = {}, onBack = {}, onHandovers = {}, onDuplicates = {}, onCall = {})
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/$name.png")
    }

    @Test fun list() = shot("leads", state = LeadsState(rows = rows, total = 1284, lookups = lookups, loading = false))

    @Test fun listDark() = shot(
        "leads-dark",
        dark = true,
        state = LeadsState(rows = rows, total = 1284, lookups = lookups, loading = false)
    )

    @Test fun empty() = shot("leads-empty", state = LeadsState(lookups = lookups, loading = false))
}
