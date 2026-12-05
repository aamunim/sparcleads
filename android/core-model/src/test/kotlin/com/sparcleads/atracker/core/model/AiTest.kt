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

    @Test
    fun chanceParsesAndLevels() {
        val ch = Json { ignoreUnknownKeys = true }.decodeFromString(
            LeadChance.serializer(),
            """{"status": "done", "queued": false, "chance": 64, "level": "hot", "prev_chance": 50,
               "objections": [{"kind": "fee", "detail": "Too high"}], "actions": [{"action": "Send fee details", "why": "Fee doubt"}],
               "script": [{"situation": "Fee", "lines": ["We have instalments"]}],
               "answers": [{"provider": "claude", "chance": 64, "level": "hot", "summary": "Keen"},
                           {"provider": "gemini", "chance": 40, "level": "warm"}], "ready": true}"""
        )
        assertEquals(14, ch.change)
        assertEquals("fee", ch.objections.first().kind)
        assertEquals(2, ch.answers.size)
        assertEquals("hot", ChanceLevels.of(60))
        assertEquals("warm", ChanceLevels.of(30))
        assertEquals("cold", ChanceLevels.of(29))
        assertEquals("", ChanceLevels.cost(100, 0.0))
        assertEquals("~$3.00", ChanceLevels.cost(100, 0.03))
        assertTrue(LeadSort.AI_CHANCE.ai)
        assertFalse(LeadSort.SCORE.ai)
    }

    @Test
    fun creditParses() {
        val cr = Json { ignoreUnknownKeys = true }.decodeFromString(
            AiCredit.serializer(),
            """{"ready": true, "can_redo": true, "status": "done", "queued": false, "decisive": "The fee talk",
               "confidence": "high", "provider": "claude", "manual": false,
               "answers": [{"provider": "claude", "shares": [{"user_id": "u1", "name": "Kamal", "share": 70, "reason": "Fee"}]},
                           {"provider": "gemini", "shares": [{"user_id": "u2", "name": "Dipu", "share": 100}]}]}"""
        )
        assertTrue(cr.canRedo)
        assertEquals(70, cr.answers.first().shares.first().share)
        assertEquals("●●●", CreditText.confidenceIcon(cr.confidence))
        val o = Json { ignoreUnknownKeys = true }.decodeFromString(
            CreditOverview.serializer(),
            """{"ready": true, "not_queued": 12, "month": {"runs": 3, "cost": 0.05}, "budget_ok": true}"""
        )
        assertEquals(12, o.notQueued)
    }
}
