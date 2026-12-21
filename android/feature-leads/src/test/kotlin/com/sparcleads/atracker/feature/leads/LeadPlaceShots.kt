package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.AdmissionCourse
import com.sparcleads.atracker.core.model.AdmissionForm
import com.sparcleads.atracker.core.model.Department
import com.sparcleads.atracker.core.model.LeadForm
import com.sparcleads.atracker.core.model.StructBranch
import com.sparcleads.atracker.core.model.Structure
import com.sparcleads.atracker.core.model.StructureSettings
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.AtCard
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Add lead: the branch and department chips (D289); Mark admitted: branch, department and class chips (D290, D293). Bangla, made-up data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h600dp-xhdpi")
class LeadPlaceShots {
    @get:Rule val rule = createComposeRule()

    @Test
    fun picks() {
        val s = Structure(
            settings = StructureSettings(useDepartments = true),
            branches = listOf(StructBranch("m", "মিরপুর"), StructBranch("u", "উত্তরা")),
            departments = listOf(
                Department("d1", "m", name = "বাংলা ভার্সন"),
                Department("d2", "m", name = "ইংরেজি ভার্সন"),
                Department("d3", "u", name = "বাংলা ভার্সন")
            )
        )
        rule.setContent {
            AppTheme {
                Column(Modifier.padding(16.dp)) {
                    AtCard {
                        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            LeadPlacePicks(s, LeadForm(branchId = "m", departmentId = "d1")) {}
                        }
                    }
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/lead-place-picks.png")
    }

    @Test
    fun admitPicks() {
        val f = AdmissionForm(
            branchId = "m",
            branches = listOf(StructBranch("m", "মিরপুর"), StructBranch("u", "উত্তরা")),
            courses = listOf(
                AdmissionCourse("c6", "Class Six", "ষষ্ঠ শ্রেণি", branchId = "m", departmentId = "d1", interested = true),
                AdmissionCourse("c6e", "Class Six", "ষষ্ঠ শ্রেণি", branchId = "m", departmentId = "d2"),
                AdmissionCourse("c7", "Class Seven", "সপ্তম শ্রেণি", branchId = "m", departmentId = "d1"),
                AdmissionCourse("c8", "Class Six", "ষষ্ঠ শ্রেণি", branchId = "u", departmentId = "d3")
            ),
            departments = listOf(
                Department("d1", "m", name = "বাংলা ভার্সন"),
                Department("d2", "m", name = "ইংরেজি ভার্সন"),
                Department("d3", "u", name = "বাংলা ভার্সন")
            )
        )
        rule.setContent {
            AppTheme {
                Column(Modifier.padding(16.dp)) {
                    AtCard {
                        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            AdmitClassPicks(f, AdmitPick("m", null, "c6")) {}
                        }
                    }
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/admit-class-picks.png")
    }
}
