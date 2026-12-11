package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FormLayoutsTest {
    private val defs = listOf(
        FieldDef("1", "ssc_gpa", "decimal", "SSC GPA", "SSC GPA", sort = 1),
        FieldDef("2", "hostel", "yes_no", "Needs hostel", "হোস্টেল লাগবে", sort = 2),
        FieldDef("3", "birth_date", "date", "Date of birth", "জন্মতারিখ", sort = 3)
    )

    @Test fun roundTrip() {
        val rules = FormRules(mapOf("email" to FieldMode.HIDDEN, "hostel" to FieldMode.REQUIRED))
        val back = FormRules.from(rules.toLayout(listOf("name", "email", "hostel", "ssc_gpa")))
        assertEquals(FieldMode.HIDDEN, back.mode("email"))
        assertEquals(FieldMode.REQUIRED, back.mode("hostel"))
        assertEquals(FieldMode.SHOW, back.mode("ssc_gpa"))
        assertEquals(listOf("name", "email", "hostel", "ssc_gpa"), back.order)
    }

    @Test fun defaults() {
        val none = FormRules()
        assertTrue(none.required("course"))
        assertEquals(FieldMode.SHOW, none.mode("email"))
        assertEquals(defs.map { it.key }, none.apply(defs).map { it.key })
    }

    @Test fun customOrderHiddenAndRequired() {
        val rules = FormRules(
            mapOf("hostel" to FieldMode.REQUIRED, "birth_date" to FieldMode.HIDDEN, "ssc_gpa" to FieldMode.SHOW),
            listOf("hostel", "birth_date", "ssc_gpa")
        )
        val shown = rules.apply(defs)
        assertEquals(listOf("hostel", "ssc_gpa"), shown.map { it.key })
        assertTrue(shown[0].required)
        assertEquals(JsonPrimitive(true), shown[0].config["required"])
    }

    @Test fun missingBuiltins() {
        val rules = FormRules(mapOf("email" to FieldMode.REQUIRED, "guardian" to FieldMode.REQUIRED, "area" to FieldMode.SHOW))
        assertEquals(listOf("email", "guardian"), rules.missing(LeadForm()))
        assertEquals(emptyList<String>(), rules.missing(LeadForm(email = "a@b.co", guardianPhone = "01300000123")))
    }

    @Test fun protection() {
        val p = FormProtection.from(null)
        assertNull(p.problem())
        assertEquals(FormProtection.Problem.JUNK_BELOW_DOUBTFUL, p.copy(junkFrom = 20).problem())
        assertEquals(p, FormProtection.from(p.toJson()))
    }
}
