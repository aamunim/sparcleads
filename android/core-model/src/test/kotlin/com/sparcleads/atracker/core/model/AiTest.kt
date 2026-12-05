package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AiTest {
    @Test
    fun keyShapes() {
        assertTrue(AiKeys.looksRight("claude", "sk-ant-api03-" + "a".repeat(40)))
        assertTrue(AiKeys.looksRight("gemini", " AIza" + "B".repeat(35) + " "))
        assertFalse(AiKeys.looksRight("claude", "AIza" + "B".repeat(35)))
        assertFalse(AiKeys.looksRight("gemini", "sk-ant-short"))
        assertFalse(AiKeys.looksRight("openai", "sk-" + "a".repeat(40)))
    }

    @Test
    fun adminParses() {
        val a = Json { ignoreUnknownKeys = true }.decodeFromString(
            AiAdmin.serializer(),
            """{"module_on": true, "worker": true, "settings": {"monthly_budget": 50},
               "claude": {"state": "ready", "key_set": true, "key_hint": "sk-ant-…wxyz", "test_state": "ok",
                          "models": [], "model": null, "month": {"runs": 12, "tokens_in": 900, "tokens_out": 300, "cost": 0.0123}, "today": 2},
               "gemini": {"state": "no_key", "key_set": false, "test_state": "pending", "models": ["gemini-2.5-flash"], "model": "gemini-2.5-flash",
                          "month": {"runs": 0, "tokens_in": 0, "tokens_out": 0, "cost": 0}, "today": 0},
               "month_spent": 0.0123, "budget": 50, "budget_ok": true}"""
        )
        assertEquals("ready", a.claude.state)
        assertEquals(12L, a.claude.month.runs)
        assertFalse(a.claude.testing)
        assertTrue(a.gemini.testing)
        assertEquals(listOf("gemini-2.5-flash"), a.gemini.models)
        assertEquals(50.0, a.budget, 0.0)
    }
}
