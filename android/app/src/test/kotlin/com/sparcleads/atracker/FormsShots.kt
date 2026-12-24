package com.sparcleads.atracker

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.BlockList
import com.sparcleads.atracker.core.model.BlockedContact
import com.sparcleads.atracker.core.model.BlockedWord
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.model.FieldDraft
import com.sparcleads.atracker.core.model.FieldOption
import com.sparcleads.atracker.core.ui.AppTheme
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Own fields and Block list (D229) in Bangla, with made-up sample data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1300dp-xhdpi")
class FormsShots {
    @get:Rule val rule = createComposeRule()

    private fun shot(name: String, content: @Composable () -> Unit) {
        rule.setContent { AppTheme { content() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/$name.png")
    }

    private val blood = Json.parseToJsonElement(
        """{"options":[{"key":"a_pos","label_en":"A+","label_bn":"A+"},{"key":"b_pos","label_en":"B+","label_bn":"B+"},
        {"key":"o_pos","label_en":"O+","label_bn":"O+"}],"required":true}"""
    ).jsonObject

    private val fields = listOf(
        FieldDef("1", "ssc_gpa", "decimal", "SSC GPA", "SSC GPA", showOnCard = true, searchable = true, sort = 1, used = 214),
        FieldDef("2", "ssc_year", "integer", "SSC year", "SSC পাসের বছর", sort = 2, used = 180),
        FieldDef("3", "blood_group", "dropdown", "Blood group", "রক্তের গ্রুপ", config = blood, sort = 3, used = 0),
        FieldDef("4", "hostel", "yes_no", "Needs hostel", "হোস্টেল লাগবে", showOnCard = true, sort = 4, used = 96),
        FieldDef("5", "birth_date", "date", "Date of birth", "জন্মতারিখ", sort = 5, used = 12),
        FieldDef("6", "old_roll", "text", "Old roll", "পুরোনো রোল নম্বর", archived = true, used = 34)
    )

    @Test fun list() = shot("ff-fields") {
        FieldsBody(fields, null, onAdd = {}, onOpen = {}, onMove = { _, _ -> }, onRetry = {}, onBack = {})
    }

    @Test fun guardianFields() = shot("ff-fields-guardian") {
        FieldsBody(
            listOf(
                FieldDef("g1", "income", "integer", "Monthly income", "মাসিক আয়", sort = 1),
                FieldDef("g2", "edu", "text", "Education", "শিক্ষাগত যোগ্যতা", sort = 2)
            ),
            null,
            entity = "guardian",
            onAdd = {},
            onOpen = {},
            onMove = { _, _ -> },
            onRetry = {},
            onBack = {}
        )
    }

    @Config(qualifiers = "bn-w390dp-h1900dp-xhdpi")
    @Test
    fun edit() = shot("ff-field-edit") {
        FieldEditBody(
            FieldDraft.from(fields[2]),
            fields[2],
            busy = false,
            error = null,
            onChange = {},
            onSave = {},
            onArchive = {},
            onDelete = {},
            onBack = {}
        )
    }

    @Config(qualifiers = "bn-w390dp-h1700dp-xhdpi")
    @Test
    fun new() = shot("ff-field-new") {
        FieldEditBody(
            FieldDraft(
                type = "multi_select",
                labelBn = "আগ্রহের বিষয়",
                labelEn = "Subjects",
                options = listOf(FieldOption("physics", "Physics", "পদার্থবিজ্ঞান"), FieldOption("math", "", "গণিত"))
            ),
            null,
            busy = false,
            error = null,
            onChange = {},
            onSave = {},
            onArchive = {},
            onDelete = {},
            onBack = {}
        )
    }

    private fun making(name: String, draft: FieldDraft) = shot(name) {
        FieldEditBody(
            draft,
            null,
            fields = fields,
            busy = false,
            error = null,
            onChange = {},
            onSave = {},
            onArchive = {},
            onDelete = {},
            onBack = {}
        )
    }

    @Config(qualifiers = "bn-w390dp-h2300dp-xhdpi")
    @Test
    fun formula() = making(
        "ff-field-formula",
        FieldDraft(
            type = "formula",
            labelBn = "আবেদন ফি",
            labelEn = "Form fee",
            expression = "if(ssc_gpa >= 4 and hostel, 500, 800)",
            money = true,
            showOnCard = true
        )
    )

    @Config(qualifiers = "bn-w390dp-h2300dp-xhdpi")
    @Test
    fun formulaWrong() = making(
        "ff-field-formula-wrong",
        FieldDraft(type = "formula", labelBn = "মেধা স্কোর", labelEn = "Merit", expression = "ssc_gpa * 10 + test_marks")
    )

    @Config(qualifiers = "bn-w390dp-h1500dp-xhdpi")
    @Test
    fun photo() = making("ff-field-photo", FieldDraft(type = "photo", labelBn = "শিক্ষার্থীর ছবি", labelEn = "Student's photo"))

    @Test fun blocks() = shot("ff-blocks") {
        BlockListBody(
            BlockList(
                contacts = listOf(
                    BlockedContact("phone", "01300000911", "ভুয়া ফর্ম", null, "2026-12-10T08:00:00Z", "রাফিদ হাসান"),
                    BlockedContact("phone", "01300000777", null, "2027-01-09T08:00:00Z", "2026-12-10T08:00:00Z", "নুসরাত জাহান"),
                    BlockedContact("email", "spam@example.com", null, null, "2026-12-02T08:00:00Z", "নুসরাত জাহান")
                ),
                words = listOf(BlockedWord("lottery", "2026-12-01T08:00:00Z"))
            ),
            error = null,
            note = null,
            tab = "contacts",
            query = "",
            onTab = {},
            onQuery = {},
            onAdd = {},
            onRemove = { _, _ -> },
            onRetry = {},
            onBack = {}
        )
    }
}
