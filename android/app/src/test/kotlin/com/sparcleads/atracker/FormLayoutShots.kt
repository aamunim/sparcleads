package com.sparcleads.atracker

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.ConsentText
import com.sparcleads.atracker.core.model.FieldCondition
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.model.FieldMode
import com.sparcleads.atracker.core.model.FormRules
import com.sparcleads.atracker.core.model.FormSection
import com.sparcleads.atracker.core.model.FormSettings
import com.sparcleads.atracker.core.model.FormSummary
import com.sparcleads.atracker.core.model.FormTestResult
import com.sparcleads.atracker.core.model.LookupItem
import com.sparcleads.atracker.core.ui.AppTheme
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Forms (D230) in Bangla, with made-up sample data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1300dp-xhdpi")
class FormLayoutShots {
    @get:Rule val rule = createComposeRule()

    private fun shot(name: String, content: @Composable () -> Unit) {
        rule.setContent { AppTheme { content() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/$name.png")
    }

    private val defs = listOf(
        FieldDef("1", "ssc_gpa", "decimal", "SSC GPA", "SSC GPA", sort = 1),
        FieldDef(
            "2",
            "blood_group",
            "dropdown",
            "Blood group",
            "রক্তের গ্রুপ",
            sort = 2,
            config = Json.parseToJsonElement("""{"options":[{"key":"a","label_en":"A+","label_bn":"A+"}],"required":true}""").jsonObject
        ),
        FieldDef("3", "hostel", "yes_no", "Needs hostel", "হোস্টেল লাগবে", sort = 3),
        FieldDef("4", "birth_date", "date", "Date of birth", "জন্মতারিখ", sort = 4)
    )

    private val leadLayout = FormRules(
        mapOf(
            "name" to FieldMode.REQUIRED,
            "phone" to FieldMode.REQUIRED,
            "workplace" to FieldMode.HIDDEN,
            "referred_by" to FieldMode.HIDDEN,
            "email" to FieldMode.REQUIRED,
            "birth_date" to FieldMode.HIDDEN
        )
    ).toLayout(FormRules.LEAD_BUILTINS + listOf("ssc_gpa", "blood_group", "hostel", "birth_date"))

    private val leadSettings = FormSettings(
        "add_lead",
        version = 4,
        layout = leadLayout,
        systemFields = listOf("name", "phone"),
        builtinFields = FormRules.LEAD_BUILTINS
    )

    private val publicSettings = FormSettings(
        "public_apply",
        version = 2,
        layout = FormRules(mapOf("ssc_gpa" to FieldMode.REQUIRED, "hostel" to FieldMode.SHOW)).toLayout(
            FormRules.PUBLIC_BUILTINS + listOf("ssc_gpa", "hostel")
        ),
        protection = Json.parseToJsonElement(
            """{"doubtful_from":30,"junk_from":70,"doubtful_action":"hold","junk_action":"drop"}"""
        ).jsonObject,
        systemFields = listOf("name", "phone"),
        builtinFields = FormRules.PUBLIC_BUILTINS,
        slug = "udayan"
    )

    @Test fun list() = shot("fl-forms") {
        FormsBody(
            listOf(
                FormSummary("add_lead", 4, hidden = 3, required = 4),
                FormSummary("edit_lead"),
                FormSummary("admission", 1, hidden = 1, required = 2),
                FormSummary("guardian", 2, hidden = 1, required = 1),
                FormSummary("payment"),
                FormSummary("public_apply", 2, hidden = 1, protection = publicSettings.protection),
                FormSummary("public_refer", protection = publicSettings.protection)
            ),
            null,
            onOpen = {},
            onRetry = {},
            onBack = {}
        )
    }

    @Config(qualifiers = "bn-w390dp-h1800dp-xhdpi")
    @Test
    fun guardianForm() = shot("fl-guardian") {
        val s = FormSettings(
            "guardian",
            version = 2,
            layout = FormRules(mapOf("occupation" to FieldMode.REQUIRED, "whatsapp" to FieldMode.HIDDEN))
                .toLayout(listOf("relation", "name", "phone", "whatsapp", "occupation", "nid")),
            builtinFields = listOf("relation", "name", "phone", "whatsapp", "occupation", "nid")
        )
        val g = listOf(
            FieldDef("g1", "income", "integer", "Monthly income", "মাসিক আয়", sort = 1),
            FieldDef(
                "g2",
                "job_kind",
                "dropdown",
                "Job kind",
                "চাকরির ধরন",
                sort = 2,
                config = Json.parseToJsonElement(
                    """{"options":[{"key":"govt","label_en":"Government","label_bn":"সরকারি"},""" +
                        """{"key":"pvt","label_en":"Private","label_bn":"বেসরকারি"}]}"""
                ).jsonObject
            ),
            FieldDef("g3", "office", "text", "Office", "অফিসের নাম", sort = 3)
        )
        // a section and a condition on the guardian's own fields (D259)
        val draft = formDraftOf(s, g).let {
            it.copy(
                modes = it.modes + ("income" to FieldMode.REQUIRED) + ("office" to FieldMode.REQUIRED),
                conditions = mapOf("office" to FieldCondition("job_kind", listOf("govt"))),
                sections = mapOf("job_kind" to FormSection("চাকরি", "Job"))
            )
        }
        FormEditBody(
            "guardian", s, g, draft,
            changed = false, busy = false, saved = false, error = null, test = null,
            onChange = {}, onReset = {}, onTest = {}, onPublish = {}, onRetry = {}, onBack = {}
        )
    }

    @Test fun paymentForm() = shot("fl-payment") {
        val s = FormSettings(
            "payment",
            version = 1,
            layout = FormRules(mapOf("note" to FieldMode.REQUIRED)).toLayout(listOf("amount", "method", "paid_at", "note")),
            systemFields = listOf("amount", "method"),
            builtinFields = listOf("amount", "method", "paid_at", "note"),
            showOnly = listOf("paid_at")
        )
        FormEditBody(
            "payment", s, emptyList(), formDraftOf(s, emptyList()),
            changed = true, busy = false, saved = false, error = null, test = null,
            onChange = {}, onReset = {}, onTest = {}, onPublish = {}, onRetry = {}, onBack = {}
        )
    }

    @Config(qualifiers = "bn-w390dp-h2300dp-xhdpi")
    @Test
    fun leadForm() = shot("fl-lead") {
        FormEditBody(
            "add_lead", leadSettings, defs,
            formDraftOf(leadSettings, defs).let {
                it.copy(modes = it.modes + ("area" to FieldMode.REQUIRED))
            },
            changed = true, busy = false, saved = false, error = null, test = null,
            onChange = {}, onReset = {}, onTest = {}, onPublish = {}, onRetry = {}, onBack = {}
        )
    }

    @Config(qualifiers = "bn-w390dp-h2600dp-xhdpi")
    @Test
    fun sections() = shot("fl-sections") {
        val draft = formDraftOf(leadSettings, defs).let {
            it.copy(
                modes = it.modes + ("birth_date" to FieldMode.SHOW),
                conditions = mapOf(
                    "ssc_gpa" to FieldCondition("hostel", listOf("true")),
                    "birth_date" to FieldCondition("course", listOf("sci", "com")),
                    "blood_group" to FieldCondition("source", listOf("fair"))
                ),
                sections = mapOf("blood_group" to FormSection("স্বাস্থ্য ও থাকা", "Health and stay", collapsed = true)),
                clearHidden = true
            )
        }
        FormEditBody(
            "add_lead", leadSettings, defs, draft,
            changed = true, busy = false, saved = false, error = null, test = null,
            onChange = {}, onReset = {}, onTest = {}, onPublish = {}, onRetry = {}, onBack = {},
            choices = mapOf(
                "course" to listOf(LookupItem("sci", "Science", "বিজ্ঞান"), LookupItem("com", "Commerce", "ব্যবসায় শিক্ষা")),
                "source" to listOf(LookupItem("fair", "Fair", "মেলা"))
            )
        )
    }

    @Test fun conditionSheet() = shot("fl-condition") {
        ConditionSheet(
            field = defs[0],
            current = FieldCondition("blood_group", listOf("a"), listOf(FieldCondition("source", listOf("fair")))),
            controllers = listOf(
                Controller("rating", "রেটিং", listOf("hot" to "গরম", "warm" to "উষ্ণ", "cold" to "ঠান্ডা")),
                Controller("source", "সোর্স", listOf("fair" to "মেলা", "fb" to "Facebook")),
                Controller("branch", "শাখা", listOf("m" to "মিরপুর", "u" to "উত্তরা")),
                Controller("blood_group", "রক্তের গ্রুপ", listOf("a" to "A+", "b" to "B+", "o" to "O+")),
                Controller("hostel", "হোস্টেল লাগবে", listOf("true" to "হ্যাঁ", "false" to "না"))
            ),
            bangla = true,
            onSave = {},
            onDismiss = {}
        )
    }

    @Config(qualifiers = "bn-w390dp-h2400dp-xhdpi")
    @Test
    fun protect() = shot("fl-protect") {
        FormEditBody(
            "public_apply", publicSettings, defs, formDraftOf(publicSettings, defs),
            changed = false, busy = false, saved = true, error = null,
            test = FormTestResult(70, listOf("bad_name", "link_in_note"), "junk", "drop"),
            onChange = {}, onReset = {}, onTest = {}, onPublish = {}, onRetry = {}, onBack = {},
            startTab = "protect"
        )
    }

    @Config(qualifiers = "bn-w390dp-h1500dp-xhdpi")
    @Test
    fun publicFields() = shot("fl-public") {
        FormEditBody(
            "public_apply", publicSettings, defs, formDraftOf(publicSettings, defs),
            changed = true, busy = false, saved = false, error = null, test = null,
            onChange = {}, onReset = {}, onTest = {}, onPublish = {}, onRetry = {}, onBack = {}
        )
    }

    @Config(qualifiers = "bn-w390dp-h1700dp-xhdpi")
    @Test
    fun applyTexts() = shot("fl-texts-consent") {
        FormEditBody(
            "public_apply", publicSettings, defs, formDraftOf(publicSettings, defs),
            changed = false, busy = false, saved = false, error = null, test = null,
            onChange = {}, onReset = {}, onTest = {}, onPublish = {}, onRetry = {}, onBack = {},
            startTab = "texts",
            consent = {
                ConsentTextBody(
                    ConsentText(
                        "c1",
                        "public_apply",
                        2,
                        "I agree to get SMS and WhatsApp messages about admission.",
                        "ভর্তি নিয়ে SMS ও WhatsApp মেসেজ পেতে আমি রাজি।",
                        listOf("sms", "whatsapp")
                    ),
                    busy = false,
                    saved = false,
                    error = null,
                    onPublish = { _, _, _ -> }
                )
            }
        )
    }
}
