package com.sparcleads.atracker.feature.leads

import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.PaperRule
import com.sparcleads.atracker.core.model.UploadDefaults
import com.sparcleads.atracker.core.model.UploadRules
import com.sparcleads.atracker.core.ui.AppTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Upload rules (D251) in Bangla. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1800dp-xhdpi")
class UploadRulesShots {
    @get:Rule val rule = createComposeRule()

    private val photo = PaperRule("p1", "Passport size photos", "পাসপোর্ট সাইজ ছবি", "image", 300, 300, 60, null, true)
    private val rules = UploadRules(
        canEdit = true,
        defaults = UploadDefaults(),
        papers = listOf(
            PaperRule("p0", "SSC certificate", "এসএসসি সনদ"),
            photo,
            PaperRule("p2", "Birth certificate or NID", "জন্ম নিবন্ধন বা এনআইডি", "pdf", pdfMaxKb = 1024)
        )
    )

    @Test
    fun rulesList() {
        rule.setContent {
            AppTheme { UploadRulesBody(rules, UploadDefaults(imgMaxKb = 400), null, null, false, false, {}, {}, {}, {}, {}) }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/upload-rules.png")
    }

    @Test
    fun paperRule() {
        rule.setContent {
            AppTheme { PaperRuleBody(photo, true, null, false, {}, {}, {}) }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/upload-paper-rule.png")
    }
}
