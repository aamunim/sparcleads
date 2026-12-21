package com.sparcleads.atracker

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.InstitutionLevel
import com.sparcleads.atracker.core.model.LevelDraft
import com.sparcleads.atracker.core.model.PackField
import com.sparcleads.atracker.core.model.PackInfo
import com.sparcleads.atracker.core.model.PackModule
import com.sparcleads.atracker.core.model.PackPreview
import com.sparcleads.atracker.core.model.PackRule
import com.sparcleads.atracker.core.model.PackStage
import com.sparcleads.atracker.core.model.PackTemplate
import com.sparcleads.atracker.core.model.TypesState
import com.sparcleads.atracker.core.ui.AppTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Type & levels (D225) in Bangla, with made-up sample data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1100dp-xhdpi")
class TypesShots {
    @get:Rule val rule = createComposeRule()

    private val packs = listOf(
        PackInfo("school", "0.1.0", "Primary / high school", "প্রাথমিক / হাই স্কুল"),
        PackInfo("school", "0.2.0", "Primary / high school", "প্রাথমিক / হাই স্কুল"),
        PackInfo("college", "0.1.0", "College (HSC / degree)", "কলেজ (এইচএসসি / ডিগ্রি)")
    )

    private val preview = PackPreview(
        "school",
        "0.1.0",
        "Primary / high school",
        "প্রাথমিক / হাই স্কুল",
        modules = listOf(
            PackModule("lottery", "Lottery", "লটারি", added = true),
            PackModule("admission_tests", "Admission tests and interviews", "ভর্তি পরীক্ষা ও সাক্ষাৎকার", added = true),
            PackModule("merit_offers", "Merit list and offers", "মেধা তালিকা ও অফার", added = true),
            PackModule("lead_bank", "Lead Bank", "লিড ব্যাংক", added = false)
        ),
        stages = listOf(
            PackStage("new", "New", "নতুন", exists = true),
            PackStage("contacted", "Contacted", "যোগাযোগ হয়েছে", exists = true),
            PackStage("form_bought", "Form bought", "ফর্ম কিনেছে"),
            PackStage("form_submitted", "Form submitted", "ফর্ম জমা দিয়েছে"),
            PackStage("test_lottery", "Test / lottery", "পরীক্ষা / লটারি"),
            PackStage("selected", "Selected", "নির্বাচিত"),
            PackStage("admitted", "Admitted", "ভর্তি", kind = "won", exists = true),
            PackStage("not_now", "Not now", "এখন না", kind = "lost", exists = true)
        ),
        stagesAdded = 4,
        fields = listOf(
            PackField("current_class", "text", "Current class", "বর্তমান শ্রেণি"),
            PackField("previous_school", "text", "Previous school", "আগের স্কুল", exists = true),
            PackField("needs_transport", "yes_no", "Needs school transport", "স্কুল বাস লাগবে")
        ),
        templates = listOf(
            PackTemplate("লটারির ফল"),
            PackTemplate("ফর্ম জমার শেষ সময়", exists = true)
        ),
        rules = listOf(
            PackRule("welcome_sms", "Welcome SMS", "নতুন লিডকে স্বাগত এসএমএস"),
            PackRule("no_show_call", "Call no-shows", "না এলে কল করুন"),
            PackRule("form_fee_stage", "Form fee moves stage", "ফর্ম ফি দিলে ধাপ বদল"),
            PackRule("papers_reminder", "Papers reminder", "কাগজপত্রের রিমাইন্ডার", exists = true)
        )
    )

    private fun shot(name: String, dark: Boolean = false, content: @Composable () -> Unit) {
        rule.setContent { AppTheme(darkTheme = dark) { content() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/$name.png")
    }

    @Test fun pick() = shot("types-pick") {
        TypesPickScreen(emptySet(), listOf("high_school", "college"), true, {}, {}, {})
    }

    // right after creating an institution (D291): the same cards with "Skip for now" at the end
    @Test fun firstRun() = shot("types-pick-first-run") {
        TypesPickScreen(emptySet(), listOf("high_school"), true, {}, {}, {}, onSkip = {})
    }

    @Test fun names() = shot("types-names") {
        LevelNamesScreen(
            drafts = mutableListOf(
                LevelDraft("high_school", "high_school", "মাধ্যমিক শাখা", "school"),
                LevelDraft("college", "college", "উচ্চ মাধ্যমিক", null)
            ),
            typeNames = mapOf("high_school" to "হাই স্কুল", "college" to "কলেজ (এইচএসসি / ডিগ্রি)"),
            packs = packs,
            error = null,
            busy = false,
            summary = { preview },
            onPreview = {},
            onSave = {},
            onBack = {}
        )
    }

    @Config(qualifiers = "bn-w390dp-h2100dp-xhdpi")
    @Test
    fun preview() = shot("types-preview") {
        PackPreviewScreen(preview, null, forDraft = true, levelName = "মাধ্যমিক শাখা", busy = false, onConfirm = {}, onBack = {})
    }

    private val state = TypesState(
        levels = listOf(
            InstitutionLevel("high_school", "মাধ্যমিক শাখা", "high_school", "school", "0.1.0"),
            InstitutionLevel("college", "উচ্চ মাধ্যমিক", "college")
        ),
        packs = packs
    )

    @Test fun list() = shot("types-list") {
        TypesListScreen(state, null, null, {}, {}, { _, _ -> }, {}, {}, {})
    }

    @Test fun listDark() = shot("types-list-dark", dark = true) {
        TypesListScreen(state, null, null, {}, {}, { _, _ -> }, {}, {}, {})
    }
}
