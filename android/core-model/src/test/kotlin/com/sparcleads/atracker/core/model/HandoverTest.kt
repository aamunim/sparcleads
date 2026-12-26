package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class HandoverTest {
    private fun dest(json: String) = NoticeRoute.destination(Json.parseToJsonElement(json).jsonObject)

    @Test
    fun noticesOpenTheRightPlace() {
        assertEquals("handover/h1", dest("""{"lead_id": "l1", "handover_id": "h1"}"""))
        assertEquals("handovers", dest("""{"lead_ids": ["a", "b"], "handover_ids": ["x", "y"]}"""))
        assertEquals("handovers", dest("""{"open": "handovers"}"""))
        assertEquals("lead/l1", dest("""{"lead_id": "l1"}"""))
        assertEquals("discounts", dest("""{"lead_id": "l1", "route": "/discounts"}"""))
        assertEquals("approvals", dest("""{"lead_id": "l1", "route": "/approvals"}"""))
        assertEquals("referrals", dest("""{"route": "/referrals"}"""))
        assertEquals("referrer/r1?thank=l1", dest("""{"route": "/referrer", "referrer_id": "r1", "thank": "l1"}"""))
        assertNull(dest("""{}"""))
        assertEquals("handover/h2", NoticeRoute.fromPayload("""{"handover_id": "h2"}"""))
        assertNull(NoticeRoute.fromPayload("not json"))
    }

    /** Every shape of data the server puts in a notice (D394). */
    @Test
    fun everyNoticeHasAPlace() {
        assertEquals("list", dest("""{"route": "/leads"}"""))
        assertEquals("list", dest("""{"lead_ids": ["a", "b"]}"""))
        assertEquals("lead/a", dest("""{"lead_ids": ["a"]}"""))
        assertEquals("visits", dest("""{"route": "/visits"}"""))
        assertEquals("plan", dest("""{"route": "/plan"}"""))
        assertEquals("callsync", dest("""{"route": "/call-sync"}"""))
        assertEquals("forminbox", dest("""{"route": "/forms/held"}"""))
        assertEquals("assignment", dest("""{"open": "assignment"}"""))
        assertEquals("automation", dest("""{"rule_id": "r"}"""))
        assertEquals("dataclosing", dest("""{"export_id": "e"}"""))
        assertEquals("security", dest("""{"session_id": "s"}"""))
        assertEquals("members", dest("""{"user_id": "u"}"""))
    }

    @Test
    fun tasksAreTidied() {
        val out = NoticeRoute.tidyTasks(listOf(TaskDraft("  Call today "), TaskDraft("   "), TaskDraft("x".repeat(250))))
        assertEquals(listOf("Call today", "x".repeat(200)), out.map { it.title })
    }

    @Test
    fun handoverRowsDecode() {
        val h = Json { ignoreUnknownKeys = true }.decodeFromString(
            Handover.serializer(),
            """{"id": "h", "lead_id": "l", "lead_name": "Rahim", "tasks_total": 2, "tasks_done": 1, "urgent": true,
               "tasks": [{"id": "t", "position": 1, "title": "Call", "due_at": null}], "batch_id": "b"}"""
        )
        assertEquals(1, h.tasks.size)
        assertEquals(true, h.urgent)
    }
}
