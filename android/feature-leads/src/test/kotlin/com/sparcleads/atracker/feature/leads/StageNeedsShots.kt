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
import com.sparcleads.atracker.core.model.AdmissionPaper
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.model.StageRequirement
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtSpace
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** What a stage asks before a lead enters it (D303). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h500dp-xhdpi")
class StageNeedsShots {
    @get:Rule val rule = createComposeRule()

    @Test
    fun needs() {
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.background(At.colors.background).padding(AtSpace.screen),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    StageNeeds(
                        listOf(StageRequirement("visit"), StageRequirement("paper", paperId = "p1")),
                        listOf(AdmissionPaper("p1", "Birth certificate", "জন্ম নিবন্ধন"), AdmissionPaper("p2", "Photo", "ছবি")),
                        listOf(FieldDef("f1", "blood_group", "text", "Blood group", "রক্তের গ্রুপ")),
                        onChange = {}
                    )
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/stage-needs.png")
    }
}
