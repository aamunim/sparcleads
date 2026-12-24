package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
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

    // D293: a required branch or department counts only when the structure asks for it
    @Test fun missingPlace() {
        val rules = FormRules(mapOf("branch" to FieldMode.REQUIRED, "department" to FieldMode.REQUIRED))
        assertEquals(emptyList<String>(), rules.missing(LeadForm()))
        assertEquals(emptyList<String>(), rules.missing(LeadForm(), Structure()))
        val two = Structure(
            settings = StructureSettings(useDepartments = true),
            branches = listOf(StructBranch("m", "Mirpur"), StructBranch("u", "Uttara")),
            departments = listOf(Department("d1", "m", name = "Bangla version"))
        )
        assertEquals(listOf("branch", "department"), rules.missing(LeadForm(), two))
        assertEquals(emptyList<String>(), rules.missing(LeadForm(branchId = "m", departmentId = "d1"), two))
    }

    @Test fun conditionsAndSections() {
        val rules = FormRules(
            mapOf("hostel" to FieldMode.SHOW, "ssc_gpa" to FieldMode.REQUIRED, "birth_date" to FieldMode.SHOW),
            conditions = mapOf(
                "ssc_gpa" to FieldCondition("hostel", listOf("true")),
                "birth_date" to FieldCondition("rating", listOf("hot", "warm"))
            ),
            sections = mapOf("ssc_gpa" to FormSection("পড়াশোনা", "Study", collapsed = true)),
            clearHidden = true
        )
        val keys = listOf("name", "phone", "rating", "hostel", "ssc_gpa", "birth_date")
        val back = FormRules.from(rules.toLayout(keys))
        assertEquals(keys, back.order)
        assertEquals(rules.conditions, back.conditions)
        assertEquals(rules.sections, back.sections)
        assertTrue(back.clearHidden)

        // hostel not yes and rating cold: both conditional fields stay hidden
        assertEquals(listOf("hostel"), back.visible(defs, mapOf("hostel" to "false"), mapOf("rating" to listOf("cold"))).map { it.key })
        assertEquals(
            listOf("hostel", "ssc_gpa", "birth_date"),
            back.visible(defs, mapOf("hostel" to "true"), mapOf("rating" to listOf("hot"))).map {
                it.key
            }
        )
        // several choices count when one of them is picked
        assertTrue(FieldCondition("x", listOf("b")).holds(mapOf("x" to "a,b")))
        // the chosen courses, not an own field that happens to be called "course" (D361)
        val science = FieldCondition("course", listOf("sci"))
        assertTrue(science.holds(emptyMap(), mapOf("course" to listOf("com", "sci"))))
        assertFalse(science.holds(mapOf("course" to "sci"), mapOf("course" to listOf("com"))))
        assertFalse(science.holds(emptyMap()))

        // the source and the branch of the lead too (D384)
        val fair = FieldCondition("source", listOf("fair"))
        assertTrue(fair.holds(emptyMap(), LeadForm(sourceId = "fair").picked))
        assertFalse(fair.holds(emptyMap(), LeadForm().picked))
        assertTrue(FieldCondition("branch", listOf("m")).holds(emptyMap(), LeadForm(branchId = "m").picked))
        // a payment's slip number for the bank only; a hidden answer goes when the form clears them
        val pay = FormRules(conditions = mapOf("ssc_gpa" to FieldCondition("method", listOf("Bank"))), clearHidden = true)
        val none = JsonObject(emptyMap())
        val slip = mapOf("ssc_gpa" to "4.5")
        assertEquals(setOf("ssc_gpa"), pay.recordValues(defs, slip, none, mapOf("method" to listOf("Bank"))).keys)
        assertEquals(emptySet<String>(), pay.recordValues(defs, slip, none, mapOf("method" to listOf("Cash"))).keys)

        val groups = back.grouped(back.visible(defs, mapOf("hostel" to "true"), mapOf("rating" to listOf("warm"))))
        assertEquals(listOf(null, "পড়াশোনা"), groups.map { it.first?.titleBn })
        assertEquals(listOf(listOf("hostel"), listOf("ssc_gpa", "birth_date")), groups.map { g -> g.second.map { it.key } })

        // answers a condition hides are cleared only when the layout says so
        val raw = mapOf("hostel" to "false", "ssc_gpa" to "4.5")
        assertEquals(mapOf("hostel" to "false"), back.cleared(raw))
        assertEquals(raw, back.copy(clearHidden = false).cleared(raw))
    }

    @Test fun severalConditions() {
        val both = FieldCondition("hostel", listOf("true"), listOf(FieldCondition("rating", listOf("hot"))))
        val either = both.copy(any = true)
        val hot = mapOf("rating" to listOf("hot"))
        val cold = mapOf("rating" to listOf("cold"))
        val yes = mapOf("hostel" to "true")
        assertEquals(listOf(true, false, false), listOf(both.holds(yes, hot), both.holds(yes, cold), both.holds(emptyMap(), hot)))
        assertEquals(
            listOf(true, true, false),
            listOf(either.holds(yes, cold), either.holds(emptyMap(), hot), either.holds(emptyMap(), cold))
        )
        // there and back; one alone is written as before
        listOf(both, either).forEach { assertEquals(it, FieldCondition.from(it.toJson())) }
        assertEquals(setOf("key", "values"), FieldCondition("a", listOf("x")).toJson().keys)
        // a field that goes away leaves the rest
        assertEquals(FieldCondition("rating", listOf("hot")), either.without("hostel"))
        assertNull(FieldCondition("rating", listOf("hot")).without("rating"))
    }

    @Test fun hiddenFieldDropsItsCondition() {
        val rules = FormRules(
            mapOf("ssc_gpa" to FieldMode.HIDDEN),
            conditions = mapOf("ssc_gpa" to FieldCondition("hostel", listOf("true")))
        )
        assertNull(FormRules.from(rules.toLayout(listOf("name", "hostel", "ssc_gpa"))).conditions["ssc_gpa"])
    }

    @Test fun protection() {
        val p = FormProtection.from(null)
        assertNull(p.problem())
        assertEquals(FormProtection.Problem.JUNK_BELOW_DOUBTFUL, p.copy(junkFrom = 20).problem())
        assertEquals(p, FormProtection.from(p.toJson()))
    }
}
