package com.sparcleads.atracker.core.model

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

/** Calculated own fields (D383); the website has the same cases in `formula.test.ts`. */
class FormulaFieldsTest {
    private fun cfg(s: String) = Json.parseToJsonElement(s).jsonObject
    private fun def(key: String, type: String, config: String = "{}") = FieldDef(key, key, type, key, key, config = cfg(config))
    private fun calc(key: String, expression: String, gives: String = "number") =
        def(key, "formula", """{"expression":"$expression","result_type":"$gives"}""")

    private val defs = listOf(
        def("gpa", "decimal"),
        def("marks", "integer"),
        def("group", "dropdown", """{"options":[{"key":"sci","label_en":"Science","label_bn":"বিজ্ঞান"}]}"""),
        def("subjects", "multi_select"),
        calc("merit", "gpa * 10 + marks"),
        calc("level", "if(merit >= 100 and group = 'Science', 'Top', 'Usual')", "text"),
        calc("days", "days_between(created_at, today())"),
        calc("loop", "loop + 1"),
        calc("mixed", "name + 1")
    )

    @Test fun fill() {
        // 20:00 UTC is already the next day in Dhaka
        val got = FormulaFields.fill(
            defs,
            cfg("""{"gpa":4.5,"marks":62,"group":"sci","merit":1}"""),
            FormulaFields.Facts("Rafi", "2026-12-01T20:00:00+00:00", null),
            ZoneId.of("Asia/Dhaka"),
            Instant.parse("2026-12-24T03:00:00Z")
        )
        assertEquals(JsonPrimitive(107.0), got["merit"])
        assertEquals(JsonPrimitive("Top"), got["level"])
        assertEquals(JsonPrimitive(22.0), got["days"])
        assertEquals(JsonNull, got["loop"])
        assertEquals(JsonNull, got["mixed"])
        assertEquals(JsonPrimitive(4.5), got["gpa"])
    }

    @Test fun problems() {
        fun code(expression: String, self: String? = null) = FormulaFields.problem(expression, defs, self)?.code
        assertEquals("empty", code(" "))
        assertNull(code("gpa * 10"))
        assertEquals("syntax", code("(gpa + 1"))
        assertEquals(FormulaFields.Problem("field", "height"), FormulaFields.problem("height + 1", defs))
        // several choices cannot be read
        assertEquals("field", code("subjects = 'x'"))
        assertEquals(FormulaFields.Problem("function", "sqrt"), FormulaFields.problem("sqrt(4)", defs))
        assertEquals("kind", code("gpa + group"))
        assertEquals("kind", code("null"))
        assertEquals("loop", code("merit + 1", "merit"))
        // through another formula
        assertEquals("loop", code("if(level = 'Top', 1, 2)", "merit"))
    }

    @Test fun whatIsSaved() {
        val d = FieldDraft(
            key = "total",
            type = "formula",
            labelEn = "Total",
            labelBn = "মোট",
            expression = " gpa * 1000 + score ",
            money = true,
            required = true,
            searchable = true,
            showOnCard = true
        )
        assertNull(d.problem(defs))
        assertEquals("formula", d.copy(expression = "gpa +").problem(defs))
        assertEquals(
            cfg("""{"expression":"gpa * 1000 + score","result_type":"money","deps":["gpa","score"]}"""),
            d.config(defs)
        )
        assertEquals(JsonPrimitive(false), d.flags()["searchable"])
        assertEquals(JsonPrimitive(true), d.flags()["show_on_card"])
        // money is for numbers only
        assertEquals(JsonPrimitive("text"), d.copy(expression = "upper(name)").config(defs)["result_type"])
        assertFalse("required" in d.copy(type = "photo").config(defs))
        assertEquals(JsonPrimitive(false), d.copy(type = "photo").flags()["show_on_card"])
    }

    @Test fun shown() {
        fun show(gives: String, v: JsonPrimitive) = CustomFields.display(calc("x", "1", gives), v, false, "Yes", "No")
        assertEquals("3.33", show("number", JsonPrimitive(10.0 / 3)))
        assertEquals("12500000", show("number", JsonPrimitive(12500000.0)))
        assertEquals("0", show("number", JsonPrimitive(0.0)))
        assertEquals("৳12500", show("money", JsonPrimitive(12500.0)))
        assertEquals("No", show("yes_no", JsonPrimitive(false)))
        assertEquals("Top", show("text", JsonPrimitive("Top")))
        assertNull(show("number", JsonNull))
    }

    @Test fun sample() {
        val (values, gives) = FormulaFields.sample("if(group = 'Science', gpa * 10, 0)", defs, LocalDate.of(2026, 12, 24))
        assertEquals(mapOf("gpa" to "5", "group" to "Science"), values)
        assertEquals("50", gives)
    }

    @Test fun kinds() {
        assertEquals(listOf("file", "photo", "formula"), CustomFields.kindsFor("student") - CustomFields.APP_TYPES.toSet())
        assertEquals(CustomFields.APP_TYPES, CustomFields.kindsFor("payment"))
    }
}
