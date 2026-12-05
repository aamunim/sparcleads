package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SupervisorAiTest {
    private val json = Json { ignoreUnknownKeys = true }

    @Test
    fun reportsParse() {
        val r = json.decodeFromString(
            SupReports.serializer(),
            """{"ready": true, "weekly": null,
               "daily": {"period": "2026-12-05", "created_at": "2026-12-05T15:00:00Z",
                         "data": {"headline": "ভালো দিন", "good": ["৪০ কল"], "watch": [], "people": [{"name": "Kamal", "note": "বেশি কথা"}], "next": ["সকালে নতুন লিড"]}},
               "tip": {"period": "2026-12-05", "data": {"tip": "আগে নতুন লিড", "why": "তারা দ্রুত ঠান্ডা হয়"}}}"""
        )
        assertTrue(r.ready)
        assertNull(r.weekly)
        assertEquals("ভালো দিন", r.daily?.data?.headline)
        assertEquals("Kamal", r.daily?.data?.people?.first()?.name)
        assertEquals("আগে নতুন লিড", r.tip?.data?.tip)
    }

    @Test
    fun asksAndCoachParse() {
        val a = json.decodeFromString(
            SupAsks.serializer(),
            """{"ready": true, "asks": [
                 {"id": "a1", "question": "কেন কম?", "status": "done", "answer": {"answer": "ফি", "points": ["x"]}, "provider": "claude"},
                 {"id": "a2", "question": "কে?", "status": "working", "answer": null}]}"""
        )
        assertEquals("ফি", a.asks[0].answer?.answer)
        assertFalse(a.asks[0].waiting)
        assertTrue(a.asks[1].waiting)
        val c = json.decodeFromString(
            SupCoachState.serializer(),
            """{"status": "done", "name": "Dipu", "data": {"headline": "h", "strengths": ["s"], "improve": [{"what": "w", "how": "h"}], "say": "x"}}"""
        )
        assertEquals("w", c.data?.improve?.first()?.what)
    }

    @Test
    fun forecastTracksTarget() {
        val f = json.decodeFromString(
            SupForecast.serializer(),
            """{"month": "2026-12-01", "days_total": 31, "days_gone": 5, "days_left": 27,
               "courses": [{"course_id": "c1", "name": "BBA", "target": 40, "admitted": 10, "pace": 2, "needed_per_day": 1.11, "pipeline": 30, "expected": 64},
                           {"course_id": "c2", "name": "CSE", "target": 50, "admitted": 1, "expected": 6.4},
                           {"course_id": "c3", "name": "EEE", "target": null, "admitted": 3, "expected": 19}]}"""
        )
        assertEquals(true, f.courses[0].onTrack)
        assertEquals(false, f.courses[1].onTrack)
        assertNull(f.courses[2].onTrack)
    }

    @Test
    fun playbookDropsEmptyAndKeepsOrder() {
        val p = SupAiText.cleanPlaybook(
            mapOf(
                "job" to " চাকরির পাশাপাশি পড়া যায় ",
                "fee" to "কিস্তিতে দেওয়া যায়",
                "time" to "  ",
                "x" to "no"
            )
        )
        assertEquals(listOf("fee", "job"), p.map { it.kind })
        assertEquals("চাকরির পাশাপাশি পড়া যায়", p[1].answer)
        assertEquals(1500, SupAiText.cleanPlaybook(mapOf("fee" to "a".repeat(2000))).first().answer.length)
    }
}
