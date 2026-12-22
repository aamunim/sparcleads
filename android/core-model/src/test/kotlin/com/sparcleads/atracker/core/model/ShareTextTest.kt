package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import org.junit.Assert.assertEquals
import org.junit.Test

class ShareTextTest {
    @Test
    fun percentsAddUpTo100() {
        assertEquals(listOf(34, 33, 33), ShareText.percents(listOf(1 / 3.0, 1 / 3.0, 1 / 3.0)))
        assertEquals(listOf(61, 39), ShareText.percents(listOf(0.6061, 0.3939)))
        assertEquals(emptyList<Int>(), ShareText.percents(emptyList()))
    }

    @Test
    fun text() {
        assertEquals("70%", ShareText.pct(0.7))
        assertEquals("+3", ShareText.diff(5, 2))
        assertEquals("−2", ShareText.diff(1, 3))
    }

    @Test
    fun noticesOpenTheScorecard() {
        assertEquals("scorecard", NoticeRoute.destination(buildJsonObject { put("route", JsonPrimitive("/scorecard")) }))
    }

    @Test
    fun aFileHasARowForEachPersonOfEachStudent() {
        val zone = java.time.ZoneId.of("Asia/Dhaka")
        val list = listOf(
            ContribStudentRow(
                leadId = "a",
                name = "Rahim",
                studentRef = "26-001",
                course = "Science",
                courseBn = "বিজ্ঞান",
                admittedAt = "2026-12-21T20:30:00+00:00",
                method = "auto",
                shares = listOf(Share(userId = "u1", name = "Kamal", share = 0.6667), Share(userId = "u2", name = "Dipa", share = 0.3333))
            ),
            ContribStudentRow(leadId = "b", name = "Karim", admittedAt = "2026-12-20T05:00:00+00:00")
        )
        val rows = ShareText.exportRows(list, zone, false, mapOf("auto" to "Worked out"), "No work recorded")
        assertEquals(listOf("Rahim", "26-001", "Science", "2026-12-22", "Worked out", "Kamal", 66.7), rows[0])
        assertEquals(33.3, rows[1].last())
        assertEquals(listOf("Karim", null, null, "2026-12-20", "No work recorded", null, null), rows[2])
        assertEquals(3, rows.size)
        assertEquals("বিজ্ঞান", ShareText.exportRows(list, zone, true, emptyMap(), "")[0][2])
    }
}
