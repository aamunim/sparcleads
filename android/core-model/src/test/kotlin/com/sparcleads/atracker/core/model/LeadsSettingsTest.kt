package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LeadsSettingsTest {
    @Test
    fun boardReadsWritesAndNeedsSomeone() {
        val b = BoardConfig.from(
            Json.parseToJsonElement(
                """{"enabled": true, "closed_columns": false, "who": {"mode": "roles", "roles": ["team_leader"], "user_ids": []}}"""
            ).jsonObject
        )
        assertEquals(listOf("team_leader"), b.roles)
        assertEquals(false, b.closedColumns)
        assertNull(b.problem())
        assertEquals("roles", b.toggleRole("team_leader").problem())
        assertEquals("users", b.copy(mode = "users").problem())
        assertEquals(b, BoardConfig.from(b.toJson()))
        assertEquals(BoardConfig(), BoardConfig.from(Json.parseToJsonElement("{}").jsonObject))
    }

    @Test
    fun visitKeepsNoCallAsNull() {
        val v = VisitConfig.from(Json.parseToJsonElement("""{"enabled": false, "missed_follow_up_days": null}""").jsonObject)
        assertEquals(false, v.enabled)
        assertNull(v.missedDays)
        assertEquals(JsonNull, v.toJson()["missed_follow_up_days"])
        assertEquals(1, VisitConfig.from(Json.parseToJsonElement("{}").jsonObject).missedDays)
        assertEquals(v, VisitConfig.from(v.toJson()))
    }

    @Test
    fun cardsStaleWarning() {
        val now = java.time.Instant.parse("2026-12-18T10:00:00Z")
        val tenDaysAgo = now.minus(java.time.Duration.ofDays(10))
        assertEquals(10, staleDaysFor(tenDaysAgo, now, 7, open = true))
        assertNull(staleDaysFor(tenDaysAgo, now, 15, open = true))
        assertNull(staleDaysFor(tenDaysAgo, now, 0, open = true))
        assertNull(staleDaysFor(tenDaysAgo, now, 7, open = false))
        assertNull(staleDaysFor(null, now, 7, open = true))
        val c = LeadCardsConfig.from(Json.parseToJsonElement("""{"stale_days": 4, "papers_from": "all"}""").jsonObject)
        assertEquals(7, c.staleDays)
        assertEquals(LeadCardsConfig.ALL, c.papersFrom)
        assertEquals(c, LeadCardsConfig.from(c.toJson()))
    }

    @Test
    fun filtersAreCleanedAndReordered() {
        val f = LeadFiltersConfig.from(
            Json.parseToJsonElement(
                """{"fields": [{"key": "stage", "enabled": false}, {"key": "nope", "enabled": true}, {"key": "stage", "enabled": true}]}"""
            ).jsonObject
        )
        assertEquals(23, f.fields.size)
        assertEquals(FilterField("stage", false), f.fields[0])
        assertEquals("next_call", f.fields[1].key)
        assertEquals(false, f.fields.first { it.key == "campaign" }.enabled)
        val moved = f.move("next_call", -1)
        assertEquals(listOf("next_call", "stage"), moved.fields.take(2).map { it.key })
        assertEquals(moved, moved.move("next_call", -1))
        val allOff = LeadFiltersConfig(f.fields.map { it.copy(enabled = false) })
        assertEquals(true, allOff.noneOn)
        assertEquals(false, allOff.toggle("rating").noneOn)
        assertEquals(f, LeadFiltersConfig.from(f.toJson()))
    }
}
