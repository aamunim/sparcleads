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
}
