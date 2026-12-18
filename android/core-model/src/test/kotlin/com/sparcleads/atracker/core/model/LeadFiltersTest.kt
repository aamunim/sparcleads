package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LeadFiltersTest {
    @Test
    fun roundTripAndCount() {
        val f = LeadFilters(
            nextCall = "today",
            ratings = listOf("hot", "none"),
            stageIds = listOf("s1"),
            assignedTo = listOf("none"),
            lastContacted = "no_7d",
            contactBy = "wa_only"
        )
        assertEquals(6, f.count)
        assertEquals(f, LeadFilters.from(f.toJson()))
        assertEquals(5, f.without("rating").count)
        assertTrue(LeadFilters().isEmpty)
    }

    @Test
    fun unknownValuesAreDropped() {
        val f = LeadFilters.from(
            Json.parseToJsonElement(
                """{"next_call": "someday", "ratings": ["hot", "boiling"], "added": {"from": "2026-01-01", "to": "2026-01-31"}, "sort": "name"}"""
            ).jsonObject
        )
        assertEquals(LeadFilters(ratings = listOf("hot")), f)
    }

    @Test
    fun toggleAddsAndRemoves() {
        assertEquals(listOf("a", "b"), LeadFilters.toggle(listOf("a"), "b"))
        assertEquals(listOf("a"), LeadFilters.toggle(listOf("a", "b"), "b"))
    }
}
