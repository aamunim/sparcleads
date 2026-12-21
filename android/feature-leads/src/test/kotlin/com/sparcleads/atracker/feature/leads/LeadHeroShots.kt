package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The lead page's new header, tabs and call bar (D283). Names and numbers are made up. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h900dp-xhdpi")
class LeadHeroShots {
    @get:Rule val rule = createComposeRule()

    private val open = HeroInfo(
        name = "তানভীর হাসান",
        number = "01300004521",
        meta = "একাদশ বিজ্ঞান · ফেসবুক",
        rating = "hot",
        score = 82,
        stageName = "কাউন্সেলিং",
        stageColor = Color(0xFF0369A1),
        step = 2,
        steps = 5,
        chips = listOf("হোস্টেল চান")
    )

    private fun shot(name: String, info: HeroInfo, tab: LeadTab, dark: Boolean = false) {
        rule.setContent {
            AppTheme(darkTheme = dark) {
                Column(Modifier.fillMaxWidth().background(At.colors.background)) {
                    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        LeadHero(info, onCopy = {}, onStage = {}, onScore = {})
                        LeadTabBar(tab, calls = 4, onPick = {})
                    }
                    LeadCallBar(canCall = true, enabled = true, onCall = {}, onWhatsAppLog = {}, onLogCall = {})
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/$name.png")
    }

    @Test fun hero() = shot("lead-hero", open, LeadTab.ALL)

    @Test fun heroDark() = shot("lead-hero-dark", open, LeadTab.CALLS, dark = true)

    @Test fun heroAdmitted() = shot(
        "lead-hero-admitted",
        open.copy(name = "নুসরাত জাহান", rating = null, score = null, stageName = "ভর্তি হয়েছে", step = null, chips = emptyList()),
        LeadTab.ADMISSION
    )
}
