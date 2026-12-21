package com.sparcleads.atracker.feature.leads

import com.sparcleads.atracker.core.model.LeadFilters
import java.time.Instant
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

// D297: days in the stage on the board, and the board's own "stuck" query.
class BoardStageDaysTest {
    private val now = Instant.parse("2026-12-21T05:00:00Z")

    @Test fun wholeDaysSinceTheLastMove() {
        assertEquals(3, daysInStage("2026-12-18T04:00:00Z", now))
        assertEquals(0, daysInStage("2026-12-21T01:00:00Z", now))
        assertNull(daysInStage(null, now))
    }

    @Test fun theStuckCountAsksTheServer() {
        val f = LeadFilters(stuckDays = STUCK_DAYS)
        assertEquals(JsonPrimitive(14), f.toJson()["stuck_days"])
        assertEquals(0, f.count)
        assertNull(LeadFilters().toJson()["stuck_days"])
    }
}
