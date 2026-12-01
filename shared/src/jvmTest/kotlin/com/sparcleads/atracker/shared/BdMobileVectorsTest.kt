package com.sparcleads.atracker.shared

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

class BdMobileVectorsTest {
    private val root = Json.parseToJsonElement(
        checkNotNull(javaClass.getResource("/bd_mobile_vectors.json")).readText()
    ).jsonObject

    @Test
    fun everyVectorMatches() {
        val vectors = root.getValue("vectors").jsonArray
        check(vectors.size >= 20)
        for (v in vectors) {
            val o = v.jsonObject
            val input = o.getValue("in").let { if (it is JsonNull) null else it.jsonPrimitive.content }
            val expected = o.getValue("all").jsonArray.map { it.jsonPrimitive.content }
            assertEquals(expected, BdMobile.all(input), "bd_mobiles($input)")
            assertEquals(expected.firstOrNull(), BdMobile.normalize(input), "bd_mobile($input)")
        }
    }

    @Test
    fun fakeRange() {
        for (v in root.getValue("fake").jsonArray) {
            val o = v.jsonObject
            val input = o.getValue("in").jsonPrimitive.content
            assertEquals(o.getValue("fake").jsonPrimitive.boolean, BdMobile.isFake(input), input)
        }
    }
}
