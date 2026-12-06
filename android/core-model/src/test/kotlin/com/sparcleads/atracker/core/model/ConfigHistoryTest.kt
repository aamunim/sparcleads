package com.sparcleads.atracker.core.model

import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ConfigHistoryTest {
    private val json = Json { ignoreUnknownKeys = true }

    @Test
    fun previewParses() {
        val d = json.decodeFromString(
            MapSerializer(String.serializer(), PackPartDiff.serializer()),
            """{"stages": {"added": [], "changed": [{"key": "contacted", "fields": ["name"]}], "same": 9},
               "tags": {"added": ["VIP"], "changed": [], "same": 0}}"""
        )
        assertEquals(1, d["stages"]!!.count)
        assertEquals("name", d["stages"]!!.changed.single().fields.single())
        assertEquals(1, d["tags"]!!.count)
    }

    @Test
    fun shortValuesAndKinds() {
        assertEquals("ai", ConfigText.objectName("settings:ai"))
        assertEquals("pack_apply", ConfigText.objectName("pack_apply"))
        assertEquals("—", ConfigText.short(null))
        assertEquals("14", ConfigText.short(JsonPrimitive(14)))
        assertEquals(10, ConfigText.short(JsonPrimitive("a".repeat(50)), 10).length)
        assertTrue(ConfigText.isPartDiff(listOf(buildJsonObject { put("part", "stages") })))
        assertFalse(ConfigText.isPartDiff(listOf(buildJsonObject { put("field", "x") })))
        assertFalse(ConfigText.isPartDiff(emptyList()))
    }
}
