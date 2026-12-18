package com.sparcleads.atracker

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.BoardConfig
import com.sparcleads.atracker.core.model.MemberRow
import com.sparcleads.atracker.core.model.RoleChoice
import com.sparcleads.atracker.core.model.VisitConfig
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.feature.leads.BoardSettingsBody
import com.sparcleads.atracker.feature.leads.VisitSettingsBody
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Leads: Pipeline board and Campus visit (D234) in Bangla, with made-up sample data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1100dp-xhdpi")
class LeadsSettingsShots {
    @get:Rule val rule = createComposeRule()

    private fun shot(name: String, content: @Composable () -> Unit) {
        rule.setContent { AppTheme { content() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/$name.png")
    }

    private val roles = listOf(
        RoleChoice("admin", "Admin", "অ্যাডমিন"),
        RoleChoice("team_leader", "Team Lead", "টিম লিড"),
        RoleChoice("counsellor", "Counsellor", "কাউন্সেলর"),
        RoleChoice("front_desk", "Front desk", "ফ্রন্ট ডেস্ক")
    )

    @Test
    fun board() = shot("ls-board") {
        BoardSettingsBody(
            cfg = BoardConfig(enabled = true, closedColumns = false, mode = "roles", roles = listOf("team_leader")),
            roles = roles,
            people = listOf(MemberRow("u1", "রাকিব হাসান", roleKey = "counsellor", status = "active")),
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

    @Test
    fun visits() = shot("ls-visits") {
        VisitSettingsBody(
            cfg = VisitConfig(enabled = true, visitedMovesToInterested = true, missedDays = 2),
            changed = false,
            loadError = null,
            error = null,
            saved = true,
            busy = false,
            onChange = {},
            onSave = {},
            onRetry = {},
            onBack = {}
        )
    }
}
