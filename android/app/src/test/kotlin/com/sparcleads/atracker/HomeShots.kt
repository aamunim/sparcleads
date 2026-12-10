package com.sparcleads.atracker

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.AtBottomBar
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.NavTab
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Home and More with sample data (mockups #2 and #8). Sample names and numbers are made up. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "w390dp-h1400dp-xhdpi")
class HomeShots {
    @get:Rule val rule = createComposeRule()

    private val data = HomeData(
        institution = "Greenfield College",
        subtitle = "Counsellor",
        greeting = "Good morning · Wed 3 Dec",
        unread = 12,
        readOnly = false,
        setup = 8 to 11,
        drafts = 2,
        callsDue = 18,
        overdue = 5,
        visits = listOf(
            HomeVisit("1", "Mehedi Rahman", "11:00", "AM", "With mother · BBA", false),
            HomeVisit("2", "Farzana Yeasmin", "9:30", "AM", "English · came with friend", true)
        ),
        calls = listOf(
            HomeCall("1", "Tanvir Hasan", "BBA · asked about the scholarship", "", true, "hot"),
            HomeCall("2", "Sumaiya Akter", "CSE · father will decide", "11:30 AM", false, "warm"),
            HomeCall("3", "Rafiq Islam", "EEE · Not called yet", "2:00 PM", false, null)
        ),
        canAdd = true,
        freshness = "Updated just now"
    )

    @Composable
    private fun Shell(tab: String, content: @Composable () -> Unit) {
        Column(Modifier.fillMaxSize()) {
            Box(Modifier.weight(1f).fillMaxWidth()) { content() }
            AtBottomBar(
                listOf(
                    NavTab("home", "Home", AtIcons.House),
                    NavTab("leads", "Leads", AtIcons.Users),
                    NavTab("more", "More", AtIcons.LayoutGrid, "12")
                ),
                tab,
                {}
            )
        }
    }

    private fun shot(name: String, dark: Boolean = false, content: @Composable () -> Unit) {
        rule.setContent { AppTheme(darkTheme = dark) { content() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/$name.png")
    }

    @Test fun home() = shot("home") { Shell("home") { HomeDashboard(data, {}, {}, {}, {}, {}, {}, {}) } }

    @Test fun homeDark() = shot("home-dark", dark = true) { Shell("home") { HomeDashboard(data, {}, {}, {}, {}, {}, {}, {}) } }

    @Test fun homeLoading() = shot("home-loading") {
        Shell("home") {
            HomeDashboard(
                data.copy(calls = null, visits = null, callsDue = null, overdue = null, loading = true, freshness = null),
                {},
                {},
                {},
                {},
                {},
                {},
                {}
            )
        }
    }

    @Test fun homeEmpty() = shot("home-empty") {
        Shell("home") {
            HomeDashboard(data.copy(calls = emptyList(), visits = emptyList(), setup = null, drafts = 0, callsDue = 0, overdue = 0), {
            }, {}, {}, {}, {}, {}, {})
        }
    }

    @Test fun more() = shot("more") {
        Shell("more") {
            MoreScreen(
                MoreData(
                    "Greenfield College", "Counsellor", 12, 2,
                    canSwitch = true, callSyncOn = true, canBank = true, canSeeChanges = true, canRestore = true,
                    personName = "Rafid Hasan", email = "rafid@example.com", twoStepOn = false, version = "1.4.0"
                ),
                {}
            )
        }
    }

    @Test fun settings() = shot("settings") { SettingsHubScreen(listOf("*"), true, {}, {}) }

    @Test fun moreDark() = shot("more-dark", dark = true) {
        Shell("more") {
            MoreScreen(
                MoreData(
                    "Greenfield College", "Counsellor", 12, 2,
                    canSwitch = true, callSyncOn = true, canBank = true, canSeeChanges = true, canRestore = true,
                    personName = "Rafid Hasan", email = "rafid@example.com", twoStepOn = false, version = "1.4.0"
                ),
                {}
            )
        }
    }

    @Test fun appearance() = shot("appearance") { AppearanceScreen("system", {}, {}) }

    @Test fun appearanceDark() = shot("appearance-dark", dark = true) { AppearanceScreen("dark", {}, {}) }
}
