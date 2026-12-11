package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CustomFieldsTest {
    private fun def(key: String, type: String, required: Boolean = false) = FieldDef(
        key,
        key,
        type,
        key,
        key,
        config = if (required) JsonObject(mapOf("required" to JsonPrimitive(true))) else JsonObject(emptyMap())
    )

    @Test fun keys() {
        assertEquals("ssc_gpa", CustomFields.keyFrom("SSC GPA", emptySet()))
        assertEquals("ssc_gpa_2", CustomFields.keyFrom("SSC GPA", setOf("ssc_gpa")))
        assertEquals("field_2026", CustomFields.keyFrom("2026", emptySet()))
        assertEquals("phone_2", CustomFields.keyFrom("Phone", emptySet()))
    }

    @Test fun problems() {
        assertEquals("required", CustomFields.problem(def("a", "text", required = true), " "))
        assertNull(CustomFields.problem(def("a", "text"), ""))
        assertEquals("number", CustomFields.problem(def("a", "decimal"), "4,8"))
        assertNull(CustomFields.problem(def("a", "decimal"), "৪.৮৩"))
        assertEquals("phone", CustomFields.problem(def("a", "phone"), "12345"))
        assertEquals("rating", CustomFields.problem(def("a", "rating"), "7"))
    }

    @Test fun mergeKeepsOtherKeys() {
        val fields = listOf(def("gpa", "decimal"), def("hostel", "yes_no"), def("subjects", "multi_select"))
        val base = JsonObject(mapOf("old_roll" to JsonPrimitive("12"), "gpa" to JsonPrimitive(4.5)))
        val out = CustomFields.merge(fields, mapOf("gpa" to "", "hostel" to "true", "subjects" to "physics,math"), base)
        assertEquals(JsonPrimitive("12"), out["old_roll"])
        assertNull(out["gpa"])
        assertEquals(JsonPrimitive(true), out["hostel"])
        assertEquals(JsonArray(listOf(JsonPrimitive("physics"), JsonPrimitive("math"))), out["subjects"])
    }

    @Test fun rawRoundTrip() {
        val raw = CustomFields.toRaw(
            JsonObject(
                mapOf(
                    "y" to JsonPrimitive(2026),
                    "s" to JsonArray(listOf(JsonPrimitive("a"), JsonPrimitive("b")))
                )
            )
        )
        assertEquals(mapOf("y" to "2026", "s" to "a,b"), raw)
        assertEquals("4.83", CustomFields.plainNumber("4.830"))
        assertEquals("4", CustomFields.plainNumber("4.0"))
    }
}
