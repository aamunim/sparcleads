package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.CampaignStat
import com.sparcleads.atracker.core.model.ListItem
import com.sparcleads.atracker.core.model.SettingsList
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.RowGroup
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Lists → Campaigns (D240): source, cost, days, leads, admitted and cost per admission. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h900dp-xhdpi")
class CampaignShots {
    @get:Rule val rule = createComposeRule()

    private val sources = listOf(ListItem("fb", "Facebook", "ফেসবুক"), ListItem("fair", "Education fair", "শিক্ষা মেলা"))
    private val items = listOf(
        ListItem("c1", "জানুয়ারি ভর্তি বিজ্ঞাপন", sourceId = "fb", cost = 25000.0, startDate = "2026-12-01", endDate = "2026-12-31"),
        ListItem("c2", "ঢাকা শিক্ষা মেলা", sourceId = "fair", cost = 40000.0, startDate = "2026-12-12", endDate = "2026-12-14"),
        ListItem("c3", "স্কুল সেমিনার", cost = 3000.0),
        ListItem("c4", "পুরোনো ক্যাম্পেইন", isActive = false)
    )
    private val stats = mapOf(
        "c1" to CampaignStat("c1", leads = 182, open = 120, admitted = 14),
        "c2" to CampaignStat("c2", leads = 96, open = 80, admitted = 0),
        "c3" to CampaignStat("c3", leads = 12, open = 9, admitted = 3)
    )

    @Composable
    private fun Body() {
        Column(Modifier.fillMaxSize().background(At.colors.background)) {
            AtTopBar("ক্যাম্পেইন", onBack = {})
            RowGroup(
                Modifier.padding(horizontal = AtSpace.screen),
                rows = items.map<ListItem, @Composable () -> Unit> { item ->
                    { ItemRow(item, SettingsList.CAMPAIGNS, onClick = {}, sources = sources, stat = stats[item.id]) }
                }
            )
        }
    }

    @Test
    fun campaigns() {
        rule.setContent { AppTheme { Body() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/settings-campaigns.png")
    }
}
