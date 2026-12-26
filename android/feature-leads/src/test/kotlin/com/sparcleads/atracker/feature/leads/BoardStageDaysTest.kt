package com.sparcleads.atracker.feature.leads

import com.sparcleads.atracker.core.model.LeadFilters
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.Stage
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

    @Test fun closedColumnsComeLastAndCanBeTurnedOff() {
        fun st(id: String, kind: String, sort: Int, courses: List<String>? = null) =
            Stage(id, id, id, kind = kind, sortOrder = sort, courseIds = courses)
        val all = Lookups(
            stages = listOf(
                st("lost", "lost", 3),
                st("new", "open", 1),
                st("won", "won", 4),
                st("gone", "cancelled", 5),
                st("bba", "open", 2, listOf("c1"))
            )
        )
        assertEquals(listOf("new", "bba", "won", "lost"), boardStages(all, null, closed = true).map { it.id })
        assertEquals(listOf("new", "bba"), boardStages(all, null, closed = false).map { it.id })
        assertEquals(listOf("new", "won", "lost"), boardStages(all, "c2", closed = true).map { it.id })
    }

    @Test fun theStuckCountAsksTheServer() {
        val f = LeadFilters(stuckDays = STUCK_DAYS)
        assertEquals(JsonPrimitive(14), f.toJson()["stuck_days"])
        assertEquals(0, f.count)
        assertNull(LeadFilters().toJson()["stuck_days"])
    }
}
