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
import com.sparcleads.atracker.core.model.LevelCourse
import com.sparcleads.atracker.core.model.YearLevel
import com.sparcleads.atracker.core.model.YearLevels
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Academic years: the levels, the classes of one, and the level of a new year (D328). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h800dp-xhdpi")
class YearLevelShots {
    @get:Rule val rule = createComposeRule()

    @Test
    fun levels() {
        val school = YearLevel("a", "School", "2027", own = true)
        val d = YearLevels(
            levels = listOf(school, YearLevel("b", "College", "2026–27")),
            courses = listOf(
                LevelCourse("1", "Class 6", "a"),
                LevelCourse("2", "Class 7", "a"),
                LevelCourse("3", "HSC Science", "b"),
                LevelCourse("4", "Spoken English")
            )
        )
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.fillMaxWidth().background(At.colors.background).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    YearLevelList(d, onOpen = {})
                    LevelClasses(d, school, setOf("1", "2"), onToggle = {})
                    YearLevelPick(d, "a", onPick = {})
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/level-years.png")
    }
}
