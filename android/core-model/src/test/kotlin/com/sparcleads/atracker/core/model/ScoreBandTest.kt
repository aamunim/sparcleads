package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ScoreBandTest {
    @Test
    fun bands() {
        assertNull(ScoreBand.of(null))
        assertEquals(ScoreBand.LIKELY, ScoreBand.of(70))
        assertEquals(ScoreBand.MAYBE, ScoreBand.of(69))
        assertEquals(ScoreBand.MAYBE, ScoreBand.of(40))
        assertEquals(ScoreBand.UNLIKELY, ScoreBand.of(39))
    }

    @Test
    fun reasonsDecode() {
        val r = Json.decodeFromString<List<ScoreReason>>("""[{"key": "visited", "points": 25}, {"key": "cold", "points": -10}]""")
        assertEquals(-10, r[1].points)
    }
}
