package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.ListViews
import com.sparcleads.atracker.core.model.SavedFilter
import com.sparcleads.atracker.core.model.StudentCardDesign
import com.sparcleads.atracker.core.model.StudentPicks
import com.sparcleads.atracker.core.model.StudentRow
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.RowGroup
import java.time.ZoneId
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The Students list's views and card design (D309) in Bangla, with made-up sample data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1100dp-xhdpi")
class StudentCardShots {
    @get:Rule val rule = createComposeRule()
    private val zone = ZoneId.of("Asia/Dhaka")

    private fun shot(name: String, content: @Composable () -> Unit) {
        rule.setContent { AppTheme { content() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/$name.png")
    }

    private val students = listOf(
        StudentRow(
            "1", "তানভীর হাসান", "01300000301", "2027-014", "2026-12-20T05:00:00Z", "BBA", batch = "সকাল", section = "A",
            assignedName = "রাকিব হাসান", guardian = "আব্দুল করিম", papersMissing = 2, feeDue = 5000.0
        ),
        StudentRow(
            "2",
            "নুসরাত জাহান",
            "01300000302",
            "2027-015",
            "2026-12-21T05:00:00Z",
            "CSE",
            batch = "বিকেল",
            confirmedAt = "2026-12-21T06:00:00Z"
        )
    )

    @Test
    fun list() = shot("students-views") {
        Column(Modifier.background(At.colors.background).padding(16.dp), Arrangement.spacedBy(12.dp)) {
            val mine = SavedFilter("a", "BBA ফি বাকি", StudentPicks("fee_due", "bba").toJson(), canEdit = true)
            val shared = SavedFilter("b", "কাগজ বাকি", StudentPicks("papers_missing").toJson(), isShared = true)
            StudentViewChips(ListViews(listOf(shared, mine)), StudentPicks("fee_due", "bba"), {}, {}, {})
            RowGroup(rows = students.map<StudentRow, @Composable () -> Unit> { s -> { StudentLine(s, StudentCardDesign(), zone, {}, {}) } })
            val picked = StudentCardDesign(listOf("course", "guardian", "assigned_to"), actions = listOf("whatsapp", "call"))
            RowGroup(rows = students.map<StudentRow, @Composable () -> Unit> { s -> { StudentLine(s, picked, zone, {}, {}) } })
        }
    }

    @Test
    fun design() = shot("student-card-design") {
        StudentCardDesignBody(
            design = StudentCardDesign(listOf("course", "batch", "guardian"), listOf("fee_due", "papers"), listOf("call")),
            zone = zone, changed = true, loadError = null, error = null, saved = false, busy = false,
            onChange = {}, onSave = {}, onRetry = {}, onBack = {}
        )
    }
}
