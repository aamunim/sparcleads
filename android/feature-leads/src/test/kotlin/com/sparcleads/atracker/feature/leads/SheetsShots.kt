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
import com.sparcleads.atracker.core.model.FbOption
import com.sparcleads.atracker.core.model.SheetLink
import com.sparcleads.atracker.core.model.SheetLinks
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import java.time.ZoneId
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Google Sheets: the list, the columns of a sheet, and the columns to write (D326). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1200dp-xhdpi")
class SheetsShots {
    @get:Rule val rule = createComposeRule()

    @Test
    fun sheets() {
        val d = SheetLinks(
            email = "robot@example.iam",
            links = listOf(
                SheetLink("1", "in", "Admission form", on = true, lastRunAt = "2026-12-22T05:00:00Z", leads7d = 9, waiting = 2),
                SheetLink("2", "out", "Weekly list", on = true, lastRunAt = "2026-12-22T05:00:00Z", lastCount = 120),
                SheetLink("3", "in", "Seminar", error = "Share the sheet with robot@example.iam as an editor."),
                SheetLink("4")
            )
        )
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.fillMaxWidth().background(At.colors.background).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    SheetList(d, ZoneId.of("Asia/Dhaka"), onOpen = {})
                    SheetFields(listOf("Timestamp", "Mobile"), listOf("skip", "phone"), onPick = { _, _ -> })
                    SheetColumns(
                        listOf(
                            "name",
                            "phone",
                            "email",
                            "stage",
                            "assigned_to",
                            "next_follow_up"
                        ),
                        listOf("name", "stage"),
                        onToggle = {
                        }
                    )
                    SheetWhich(
                        d.copy(views = listOf(FbOption("v1", "Hot, not called for 7 days"), FbOption("v2", "Overdue"))),
                        view = "v1",
                        stage = null,
                        source = null,
                        onView = {},
                        onStage = {},
                        onSource = {}
                    )
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/sheets.png")
    }
}
