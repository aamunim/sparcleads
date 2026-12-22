package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.CardBadge
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.model.LeadCardDesign
import com.sparcleads.atracker.core.model.LookupItem
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.Stage
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import java.time.ZoneId
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Lead cards → Card design (D307) in Bangla, with made-up sample data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1500dp-xhdpi")
class LeadCardDesignShots {
    @get:Rule val rule = createComposeRule()

    private val lookups = Lookups(
        stages = listOf(Stage("s1", "counselling", "Counselling", "কাউন্সেলিং", color = "#0369A1")),
        sources = listOf(LookupItem("f", "Facebook ad", "ফেসবুক বিজ্ঞাপন"), LookupItem("r", "Referral", "রেফারেল")),
        courses = listOf(LookupItem("bba", "BBA"), LookupItem("cse", "CSE"))
    )
    private val fields = listOf(
        FieldDef("1", "ssc_gpa", "decimal", "SSC GPA", "SSC GPA", showOnCard = true),
        FieldDef("2", "hostel", "yes_no", "Needs hostel", "হোস্টেল লাগবে", showOnCard = true)
    )

    private fun shot(name: String, content: @Composable () -> Unit) {
        rule.setContent { AppTheme { content() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/$name.png")
    }

    @Test
    fun design() = shot("card-design") {
        LeadCardDesignBody(
            design = LeadCardDesign(
                facts = listOf("course", "guardian", "fee", "field:ssc_gpa"),
                badges = listOf(CardBadge("field:hostel", "true", "purple", "হোস্টেল"), CardBadge("stage_days", "7", "amber", "আটকে আছে")),
                actions = listOf("note", "next_call", "call")
            ),
            fields = fields,
            lookups = lookups,
            zone = ZoneId.of("Asia/Dhaka"),
            changed = true,
            loadError = null,
            error = null,
            saved = false,
            busy = false,
            onChange = {},
            onSave = {},
            onRetry = {},
            onBack = {}
        )
    }

    @Test
    fun badge() = shot("card-design-badge") {
        Column(Modifier.background(At.colors.surface).padding(16.dp)) { BadgeEditor(lookups, fields) {} }
    }
}
