package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SupervisorTest {
    private val json = Json { ignoreUnknownKeys = true }

    @Test
    fun homeAndFindingsParse() {
        val h = json.decodeFromString(
            SupHome.serializer(),
            """{"on": true, "manager": true, "admin": false, "mine": {"urgent": 2, "today": 1, "improve": 0},
               "team": {"urgent": 1, "today": 0, "improve": 3},
               "findings": [{"id": "f1", "rule": "hot_idle", "severity": "today", "lead_count": 1, "lead_id": "l1",
                             "leads": [{"id": "l1", "name": "Rahim"}], "info": {"name": "Rahim", "days": 7}, "mine": true}],
               "tasks": [{"kind": "follow_up", "lead_id": "l2", "name": "Karim", "late": true, "answer_hour": 18}],
               "ai": {"on": true, "chat": true, "ask": false}}"""
        )
        assertEquals(3, h.mine.total)
        assertEquals(4, h.team?.total)
        assertEquals("7", h.findings.first().num("days"))
        assertEquals("Rahim", h.findings.first().text("name"))
        assertTrue(h.tasks.first().late)
        assertEquals(18, h.tasks.first().answerHour)
    }

    @Test
    fun stepsStayInRange() {
        assertEquals(48.0, SupText.step("followup_late.hours", 48.0, 1), 0.0)
        assertEquals(1.9, SupText.step("workload.ratio", 1.8, 1), 0.001)
        assertEquals(1.2, SupText.step("workload.ratio", 1.2, -1), 0.001)
        assertEquals(65.0, SupText.step("new_lead.minutes", 60.0, 1), 0.0)
        assertEquals("1.8", SupText.number(1.8))
        assertEquals("30", SupText.number(30.0))
        assertEquals("12 pm", SupText.hour(12))
        assertEquals(
            "supervisor?tab=team",
            NoticeRoute.destination(json.parseToJsonElement("""{"route": "/supervisor", "tab": "team"}""").jsonObject)
        )
    }
}
