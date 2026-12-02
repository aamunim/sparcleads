package com.sparcleads.atracker.shared

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

class FormulaVectorsTest {
    private val root = Json.parseToJsonElement(
        checkNotNull(javaClass.getResource("/formula_vectors.json")).readText()
    ).jsonObject

    private val types = root.getValue("fields").jsonObject.mapValues { (_, v) ->
        Formula.Type.valueOf(v.jsonArray[0].jsonPrimitive.content)
    }

    private val values: Map<String, Any?> = root.getValue("fields").jsonObject.mapValues { (k, v) ->
        val raw = v.jsonArray[1]
        if (raw is JsonNull) {
            null
        } else {
            when (types.getValue(k)) {
                Formula.Type.NUMBER -> raw.jsonPrimitive.doubleOrNull
                Formula.Type.BOOL -> raw.jsonPrimitive.booleanOrNull
                Formula.Type.DATE -> Formula.day(raw.jsonPrimitive.content)
                else -> raw.jsonPrimitive.content
            }
        }
    }

    private val today = Formula.day(root.getValue("today").jsonPrimitive.content)

    @Test
    fun everyCase() {
        for (case in root.getValue("cases").jsonArray) {
            val o = case.jsonObject
            val expr = o.getValue("expr").jsonPrimitive.content
            val error = o["error"]?.jsonPrimitive?.content
            try {
                val node = Formula.parse(expr)
                Formula.check(node, types)
                if (error != null) fail("expected error for $expr")
                val got = Formula.eval(node, values, today)
                val want = o.getValue("expect")
                when {
                    want is JsonNull -> assertEquals(null, got, expr)
                    want is JsonPrimitive && want.isString -> assertEquals(want.content, got, expr)
                    want is JsonPrimitive && want.booleanOrNull != null -> assertEquals(want.booleanOrNull, got, expr)
                    else -> assertEquals(want.jsonPrimitive.doubleOrNull!!, got as Double, 1e-9, expr)
                }
            } catch (e: Formula.FormulaError) {
                if (error == null) throw AssertionError("unexpected error for $expr: ${e.message}")
                assertTrue(e.message!!.startsWith(error), "$expr: '${e.message}' should start with '$error'")
            }
        }
    }

    @Test
    fun cycles() {
        for (case in root.getValue("cycles").jsonArray) {
            val o = case.jsonObject
            val deps = o.getValue("deps").jsonObject.mapValues { (_, v) -> v.jsonArray.map { it.jsonPrimitive.content }.toSet() }
            val want = (o.getValue("cycle") as? JsonArray)?.map { it.jsonPrimitive.content }
            assertEquals(want, Formula.findCycle(deps))
        }
    }

    @Test
    fun dependenciesAreTheFieldsRead() {
        assertEquals(setOf("gpa", "test_marks"), Formula.dependencies(Formula.parse("gpa * 10 + test_marks")))
    }
}
