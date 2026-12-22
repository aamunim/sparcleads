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
import com.sparcleads.atracker.core.model.FbForm
import com.sparcleads.atracker.core.model.FbPage
import com.sparcleads.atracker.core.model.FbPageChoice
import com.sparcleads.atracker.core.model.FbQuestion
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import java.time.ZoneId
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Facebook leads: a Page with its forms, one that stopped, and a form's questions (D325). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1200dp-xhdpi")
class FacebookLeadsShots {
    @get:Rule val rule = createComposeRule()

    @Test
    fun facebookLeads() {
        val form = FbForm(
            "1",
            "Admission 2027",
            questions = listOf(FbQuestion("full_name", "Full name"), FbQuestion("ssc_gpa", "SSC GPA?")),
            leads7d = 12
        )
        val page = FbPage(
            "9",
            "Test One College",
            subscribed = true,
            lastLeadAt = "2026-12-22T05:00:00Z",
            forms = listOf(form, FbForm("2", "Old form", on = false))
        )
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.fillMaxWidth().background(At.colors.background).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    FbPageCard(page, ZoneId.of("Asia/Dhaka"), onForm = {})
                    FbPageCard(
                        page.copy(
                            name = "Second Page",
                            error = "Session has expired",
                            failed = 3,
                            forms = emptyList()
                        ),
                        ZoneId.of("Asia/Dhaka"),
                        onForm = {
                        }
                    )
                    FbPageChoices(listOf(FbPageChoice("1", "Third Page"), FbPageChoice("2", "Fourth Page", taken = true)), onPick = {})
                    FbFormBody(form, onField = { _, _ -> })
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/facebook-leads.png")
    }
}
