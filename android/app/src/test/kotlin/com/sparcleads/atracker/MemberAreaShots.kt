package com.sparcleads.atracker

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.Department
import com.sparcleads.atracker.core.model.MemberArea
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

/** Members → a member → Area (D289) in Bangla, with made-up sample data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h700dp-xhdpi")
class MemberAreaShots {
    @get:Rule val rule = createComposeRule()

    @Test
    fun area() {
        val s = Structure(
            settings = StructureSettings(useDepartments = true),
            branches = listOf(StructBranch("m", "মিরপুর"), StructBranch("u", "উত্তরা"), StructBranch("d", "ধানমন্ডি")),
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
                        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                            MemberAreaPicks(s, true, MemberArea(listOf("m", "u"), listOf("d1")), {}, {})
                        }
                    }
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/member-area.png")
    }
}
