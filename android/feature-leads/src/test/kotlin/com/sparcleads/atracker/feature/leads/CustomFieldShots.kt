package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.ui.AppTheme
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Custom lead fields (D229) on the lead page and in the edit form, in Bangla, with made-up values. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1400dp-xhdpi")
class CustomFieldShots {
    @get:Rule val rule = createComposeRule()

    private fun cfg(s: String): JsonObject = Json.parseToJsonElement(s).jsonObject

    private val fields = listOf(
        FieldDef("1", "ssc_gpa", "decimal", "SSC GPA", "SSC GPA", helpBn = "০ থেকে ৫", showOnCard = true),
        FieldDef("2", "ssc_year", "integer", "SSC year", "SSC পাসের বছর"),
        FieldDef(
            "3",
            "blood_group",
            "dropdown",
            "Blood group",
            "রক্তের গ্রুপ",
            config = cfg(
                """{"options":[{"key":"a_pos","label_en":"A+","label_bn":"A+"},{"key":"b_pos","label_en":"B+","label_bn":"B+"},
                {"key":"o_pos","label_en":"O+","label_bn":"O+"}]}"""
            )
        ),
        FieldDef("4", "hostel", "yes_no", "Needs hostel", "হোস্টেল লাগবে", showOnCard = true),
        FieldDef(
            "5",
            "subjects",
            "multi_select",
            "Subjects",
            "আগ্রহের বিষয়",
            config = cfg(
                """{"options":[{"key":"physics","label_en":"Physics","label_bn":"পদার্থবিজ্ঞান"},
                {"key":"math","label_en":"Math","label_bn":"গণিত"},{"key":"chem","label_en":"Chemistry","label_bn":"রসায়ন"}]}"""
            )
        ),
        FieldDef("6", "birth_date", "date", "Date of birth", "জন্মতারিখ"),
        FieldDef("7", "father_job", "text", "Father's work", "বাবার পেশা", config = cfg("""{"required":true}"""))
    )

    @Test fun card() {
        val custom = cfg("""{"ssc_gpa":4.83,"ssc_year":2026,"blood_group":"b_pos","hostel":true,"subjects":["physics","math"]}""")
        rule.setContent {
            AppTheme {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    CustomFieldsCard(fields, custom, canEdit = true, onFill = {})
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/cf-card.png")
    }

    @Test fun inputs() {
        val values = mapOf(
            "ssc_gpa" to "4.83",
            "ssc_year" to "2026",
            "blood_group" to "b_pos",
            "hostel" to "true",
            "subjects" to "physics,math"
        )
        rule.setContent {
            AppTheme {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    CustomFieldInputs(fields, values, mapOf("father_job" to "required")) { _, _ -> }
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/cf-inputs.png")
    }
}
