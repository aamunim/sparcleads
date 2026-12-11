package com.sparcleads.atracker

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.Branch
import com.sparcleads.atracker.core.model.BrandingForm
import com.sparcleads.atracker.core.model.InstitutionProfile
import com.sparcleads.atracker.core.model.ModuleRow
import com.sparcleads.atracker.core.model.SecurityForm
import com.sparcleads.atracker.core.model.TermValue
import com.sparcleads.atracker.core.ui.AppTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Institution (D228) in Bangla, with made-up sample data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1100dp-xhdpi")
class InstitutionShots {
    @get:Rule val rule = createComposeRule()

    private fun shot(name: String, dark: Boolean = false, content: @Composable () -> Unit) {
        rule.setContent { AppTheme(darkTheme = dark) { content() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/$name.png")
    }

    private val branches = listOf(
        Branch("b1", "Dhanmondi", "DHN", true, 412, 3),
        Branch("b2", "Uttara", "UTR", true, 268, 2),
        Branch("b3", "Mirpur", null, false, 37, 0)
    )

    @Config(qualifiers = "bn-w390dp-h1700dp-xhdpi")
    @Test
    fun profile() = shot("inst-profile") {
        InstitutionProfileBody(
            InstitutionProfile(
                name = "Greenfield College",
                nameBn = "গ্রিনফিল্ড কলেজ",
                shortName = "Greenfield",
                phone = "01300000123",
                email = "office@example.com",
                address = "বাড়ি ১২, রোড ৫, ধানমন্ডি",
                district = "Dhaka",
                website = "https://example.com",
                canEdit = true,
                canBrand = true
            ),
            changed = true, loadError = null, busy = false, error = null, saved = false,
            onChange = {}, onRetry = {}, onSave = {}, onBranding = {}, onBack = {}
        )
    }

    @Test fun branchList() = shot("inst-branches") {
        BranchesBody(branches, null, moduleOn = false, canTurnOn = true, onAdd = {}, onEdit = {}, onTurnOn = {}, onRetry = {}, onBack = {})
    }

    @Test fun branchSheet() = shot("inst-branch-sheet") {
        BranchSheet(branches.first(), busy = false, error = null, onSave = { _, _ -> }, onActive = {}, onDismiss = {})
    }

    @Config(qualifiers = "bn-w390dp-h1800dp-xhdpi")
    @Test
    fun branding() = shot("inst-branding") {
        BrandingBody(
            BrandingForm(shortName = "Greenfield", loginTitle = "", loginNote = "ভর্তি অফিস", color = "#0F766E"),
            name = "Greenfield College", logo = null, changed = true, loadError = null, busy = false, uploading = false,
            error = null, saved = false, onChange = {}, onPickLogo = {}, onRemoveLogo = {}, onRetry = {}, onSave = {}, onBack = {}
        )
    }

    @Config(qualifiers = "bn-w390dp-h1500dp-xhdpi")
    @Test
    fun terms() = shot("inst-terms") {
        val t = mapOf(
            "term.lead" to TermValue("Lead", "Leads", "লিড"),
            "term.applicant" to TermValue("Applicant", "Applicants", "আবেদনকারী"),
            "term.student" to TermValue("Student", "Students", "শিক্ষার্থী"),
            "term.guardian" to TermValue("Guardian", "Guardians", "অভিভাবক"),
            "term.counsellor" to TermValue("Admission officer", "Admission officers", "ভর্তি কর্মকর্তা", overridden = true),
            "term.course" to TermValue("Program", "Programs", "প্রোগ্রাম", overridden = true),
            "term.batch" to TermValue("Batch", "Batches", "ব্যাচ"),
            "term.section" to TermValue("Section", "Sections", "সেকশন"),
            "term.branch" to TermValue("Campus", "Campuses", "ক্যাম্পাস", overridden = true),
            "term.roll" to TermValue("Roll", "Rolls", "রোল"),
            "term.stage" to TermValue("Stage", "Stages", "ধাপ"),
            "term.not_now" to TermValue("Not now", null, "এখন না"),
            "term.admission" to TermValue("Admission", "Admissions", "ভর্তি")
        )
        TermsBody(t, null, "", onQuery = {}, onOpen = {}, onResetAll = {}, onRetry = {}, onBack = {})
    }

    @Config(qualifiers = "bn-w390dp-h1600dp-xhdpi")
    @Test
    fun modules() = shot("inst-modules") {
        val rows = listOf(
            ModuleRow("leads", "Leads", "লিড", core = true, on = true),
            ModuleRow("calls", "Calls", "কল", core = true, on = true),
            ModuleRow("fees", "Fees", "ফি", on = true),
            ModuleRow("branches", "Branches", "শাখা", on = false),
            ModuleRow("sms", "SMS", "SMS", on = true),
            ModuleRow("whatsapp", "WhatsApp", "WhatsApp", on = false),
            ModuleRow("ai", "AI", "AI", on = true),
            ModuleRow("supervisor", "Supervisor", "সুপারভাইজার", on = false, dependsOn = listOf("ai")),
            ModuleRow("online_payment", "Online payment", "অনলাইন পেমেন্ট", on = false, planAllowed = false, dependsOn = listOf("fees"))
        )
        ModulesBody(rows, null, null, null, onToggle = { _, _ -> }, onRetry = {}, onBack = {})
    }

    @Config(qualifiers = "bn-w390dp-h2000dp-xhdpi")
    @Test
    fun security() = shot("inst-security") {
        SecurityPolicyBody(
            SecurityForm(mode = "required_some_roles"),
            roles = listOf("owner" to "মালিক", "admin" to "অ্যাডমিন", "counsellor" to "কাউন্সেলর", "accounts" to "হিসাব"),
            changed = false, loadError = null, busy = false, error = null, saved = false,
            onChange = {}, onRetry = {}, onSave = {}, onBack = {}
        )
    }
}
