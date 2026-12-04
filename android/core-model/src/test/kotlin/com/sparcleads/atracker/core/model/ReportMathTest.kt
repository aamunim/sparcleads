package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ReportMathTest {
    @Test
    fun deltaAndRate() {
        assertEquals(50, ReportMath.deltaPct(15.0, 10.0))
        assertEquals(-25, ReportMath.deltaPct(3.0, 4.0))
        assertNull(ReportMath.deltaPct(3.0, 0.0))
        assertEquals(40, ReportMath.rate(2, 5))
        assertNull(ReportMath.rate(0, 0))
    }

    @Test
    fun shortTaka() {
        assertEquals("৳950", ReportMath.shortTaka(950.0))
        assertEquals("৳12.5k", ReportMath.shortTaka(12_500.0))
        assertEquals("৳3L", ReportMath.shortTaka(300_000.0))
        assertEquals("-৳2k", ReportMath.shortTaka(-2_000.0))
    }

    @Test
    fun conversionAndParts() {
        assertEquals(25, ReportSummary(new = 8, cohortAdmitted = 2).conversion)
        assertEquals(0, ReportSummary().conversion)
        val cfg = ReportsCfg(parts = JsonObject(mapOf("team" to JsonPrimitive(false))))
        assertFalse(cfg.part("team"))
        assertTrue(cfg.part("sources"))
    }
}
