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
}
