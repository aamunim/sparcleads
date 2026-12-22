package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.ListItem
import com.sparcleads.atracker.core.model.StageLeads
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtSpace
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** One course's pipeline, and where leads go when a stage is switched off (D305). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h700dp-xhdpi")
class PipelineCoursesShots {
    @get:Rule val rule = createComposeRule()

    private fun stage(id: String, name: String, bn: String, courses: List<String>? = null, system: Boolean = false) =
        ListItem(id = id, name = name, nameBn = bn, kind = "open", color = "#3557D4", courseIds = courses, isSystem = system)

    @Test
    fun courses() {
        val stages = listOf(
            stage("n", "New", "নতুন", system = true),
            stage("c", "Counselling", "কাউন্সেলিং"),
            stage("t", "Admission test", "ভর্তি পরীক্ষা", listOf("x"))
        )
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.background(At.colors.background).padding(AtSpace.screen),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    val courses = listOf(ListItem("b", "BBA"), ListItem("x", "CSE"))
                    CourseChips(courses, "b", onPick = {})
                    CourseStages(stages, "b", listOf(StageLeads("c", "b", 12)), onUse = { _, _, _ -> })
                    StageMoveBody(StageMove(stages[1], 12, "b"), stages.take(1), "n", onPick = {})
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/pipeline-courses.png")
    }
}
