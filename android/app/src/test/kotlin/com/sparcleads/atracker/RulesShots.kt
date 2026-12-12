package com.sparcleads.atracker

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.NoContactConfig
import com.sparcleads.atracker.core.model.QuietHours
import com.sparcleads.atracker.core.model.ScoreBandCounts
import com.sparcleads.atracker.core.model.ScoreConfig
import com.sparcleads.atracker.core.model.SlaSettings
import com.sparcleads.atracker.core.model.SpeedConfig
import com.sparcleads.atracker.core.model.Stage
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.feature.leads.ScoringBody
import com.sparcleads.atracker.feature.leads.SlaBody
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Rules, first part (D231) in Bangla, with made-up sample data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1900dp-xhdpi")
class RulesShots {
    @get:Rule val rule = createComposeRule()

    private fun shot(name: String, content: @Composable () -> Unit) {
        rule.setContent { AppTheme { content() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/$name.png")
    }

    private val points = mapOf(
        "visited" to 25, "visit_planned" to 10, "fee_talk" to 15, "answered" to 15, "interested_stage" to 10,
        "ready_stage" to 10, "referral" to 10, "hot" to 10, "cold" to -10, "silent_7" to -15, "silent_30" to -15,
        "missed_3" to -20, "wrong_number" to -40
    )

    @Test fun scoring() = shot("rs-scoring") {
        ScoringBody(
            cfg = ScoreConfig(true, 30, points + ("visited" to 30)),
            current = ScoreBandCounts(likely = 105, maybe = 322, unlikely = 943, open = 1370),
            preview = ScoreBandCounts(likely = 120, maybe = 340, unlikely = 910, open = 1370),
            changed = true,
            loadError = null,
            error = null,
            saved = null,
            busy = false,
            onChange = {},
            onReset = {},
            onSave = {},
            onRetry = {},
            onBack = {}
        )
    }

    private val stages = listOf(
        Stage("1", "new", "New", "নতুন", sortOrder = 1),
        Stage("2", "interested", "Interested", "আগ্রহী", sortOrder = 2),
        Stage("3", "campus_visit", "Campus visit", "ভিজিট", sortOrder = 3),
        Stage("4", "papers_pending", "Papers pending", "কাগজ বাকি", sortOrder = 4)
    )

    @Test fun sla() = shot("rs-sla") {
        SlaBody(
            s = SlaSettings(
                speed = SpeedConfig(minutes = 15, teamLeadHours = 4, adminHours = null, workingHoursOnly = true),
                speedVersion = 2,
                noContact = NoContactConfig(stages = mapOf("new" to 2, "interested" to 5, "campus_visit" to 3)),
                noContactVersion = 1,
                quiet = QuietHours(22 * 60, 8 * 60),
                quietVersion = 0,
                notifications = JsonObject(mapOf("assigned_in_quiet_hours" to JsonPrimitive(false))),
                notificationsVersion = 0
            ),
            stages = stages,
            counts = mapOf("new" to 7, "interested" to 12),
            canSpeed = true,
            canQuiet = true,
            changed = true,
            loadError = null,
            error = null,
            saved = false,
            busy = false,
            onChange = {},
            onSave = {},
            onRetry = {},
            onBack = {}
        )
    }
}
