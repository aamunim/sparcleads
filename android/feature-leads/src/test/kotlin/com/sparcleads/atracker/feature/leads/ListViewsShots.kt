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
import com.sparcleads.atracker.core.model.LeadFilters
import com.sparcleads.atracker.core.model.SavedFilter
import com.sparcleads.atracker.core.model.ViewRole
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtSpace
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Saved views: the chips, a row of the filter sheet and who a view is for (D306). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h600dp-xhdpi")
class ListViewsShots {
    @get:Rule val rule = createComposeRule()

    @Test
    fun views() {
        val late = LeadFilters(nextCall = "overdue")
        val roles = listOf(ViewRole("counsellor", "Counsellor", "কাউন্সেলর"), ViewRole("accounts", "Accounts", "হিসাব"))
        val mine = SavedFilter("a", "আমার দেরি হওয়া কল", late.toJson(), sort = "name", canEdit = true)
        val shared = SavedFilter("b", "নতুন লিড", isShared = true, roleKeys = listOf("counsellor"), canEdit = true)
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.background(At.colors.background).padding(vertical = AtSpace.screen),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    ViewChips(listOf(mine, shared), late, "name", onPick = {})
                    ViewLine(mine, roles, onApply = {}, onEdit = {}, onDelete = {})
                    ViewLine(shared, roles, onApply = {}, onEdit = {}, onDelete = {})
                    Column(Modifier.padding(horizontal = AtSpace.screen)) {
                        ViewAudience(true, listOf("counsellor"), roles, onShared = {}, onRoles = {})
                    }
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/list-views.png")
    }
}
