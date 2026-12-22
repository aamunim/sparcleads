package com.sparcleads.atracker.core.model

import java.time.ZoneId
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class EventsTest {
    private val dhaka = ZoneId.of("Asia/Dhaka")

    @Test
    fun localTimesRoundTrip() {
        assertEquals("2026-12-05 10:00", EventLink.toLocal("2026-12-05T04:00:00+00:00", dhaka))
        assertEquals("2026-12-05T10:00+06:00", EventLink.fromLocal("2026-12-05 10:00", dhaka))
        assertEquals(null, EventLink.fromLocal("tomorrow", dhaka))
        assertEquals("https://x.org/e/ABCDEFGH", EventLink.url("https://x.org/i/one/results/", "ABCDEFGH"))
    }

    @Test
    fun draftAndReportParse() {
        val j = EventDraft(name = " Fair ", cost = "3000", staff = listOf("u1")).toJson()
        assertEquals("Fair", j["name"]!!.jsonPrimitive.content)
        assertEquals(3000.0, j["cost"]!!.jsonPrimitive.content.toDouble(), 0.0)
        val r = Json { ignoreUnknownKeys = true }.decodeFromString(
            EventReport.serializer(),
            """{"total": 3, "new": 2, "by_rating": {"hot": 1, "none": 2}, "cost": 3000, "cost_per_lead": 1000}"""
        )
        assertEquals(1, r.byRating["hot"])
        assertTrue(r.costPerAdmission == null)
    }

    @Test
    fun whatHappensAfterTheEventIsSent() {
        val new = EventDraft(name = "Fair").toJson()["follow"]!!.jsonObject
        assertEquals("10:00", new["call_at"]!!.jsonPrimitive.content)
        assertEquals(JsonNull, new["sms"])
        val old = EventDraft.from(EventDetail("1", "Fair", "", "", follow = null))
        assertEquals(false, old.follow.on)
        assertEquals(JsonNull, old.toJson()["follow"]!!.jsonObject["call_at"])
    }
}
