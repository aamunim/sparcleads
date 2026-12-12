package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RulesSettingsTest {
    private fun obj(s: String) = Json.parseToJsonElement(s).jsonObject

    @Test
    fun scoreKeepsWhatTheScreenDoesNotShow() {
        val c = ScoreConfig.from(obj("""{"enabled": true, "base": 30, "rules": {"visited": 25, "fee_talk": 15}, "future": 1}"""))
        val next = c.with("visited", 150).toJson()
        assertEquals(100, (next["rules"] as JsonObject)["visited"].toString().toInt())
        assertEquals("15", (next["rules"] as JsonObject)["fee_talk"].toString())
        assertEquals(JsonPrimitive(1), next["future"])
        assertEquals(0, c.point("hot"))
    }

    @Test
    fun speedStepsCanBeOff() {
        val s = SpeedConfig.from(obj("""{"minutes": 2, "team_lead_hours": null}"""))
        assertEquals(5, s.minutes)
        assertNull(s.teamLeadHours)
        assertEquals(24, s.adminHours)
        assertFalse(s.workingHoursOnly)
        assertEquals(JsonNull, s.toJson()["team_lead_hours"])
    }

    @Test
    fun noContactDropsZeroDays() {
        val n = NoContactConfig.from(obj("""{"stages": {"new": 2, "interested": 0}}"""))
        assertEquals(mapOf("new" to 2), n.stages)
        assertEquals(emptyMap<String, Int>(), n.with("new", 0).stages)
        assertEquals(365, n.with("new", 999).days("new"))
    }

    @Test
    fun quietHoursStepRoundTheClock() {
        assertEquals(22 * 60 + 30, QuietHours.step(22 * 60, up = true))
        assertEquals(0, QuietHours.step(23 * 60 + 30, up = true))
        assertEquals(23 * 60 + 30, QuietHours.step(0, up = false))
        assertEquals(8 * 60, QuietHours.step(8 * 60 + 10, up = false))
        assertEquals("07:05", QuietHours.clock(7 * 60 + 5))
        assertEquals(7 * 60 + 5, QuietHours.parse("07:05"))
        assertNull(QuietHours.parse("7:5"))
        assertTrue(QuietHours(60, 60).off)
    }

    @Test
    fun slaKeepsTheOtherNotificationSettings() {
        val s = SlaSettings.from(mapOf("notifications" to (obj("""{"kinds": {"visit": false}}""") to 3)))
        val next = s.withAssignedInQuiet(true)
        assertTrue(next.assignedInQuiet)
        assertEquals(obj("""{"visit": false}"""), next.notifications["kinds"])
        assertEquals(3, next.notificationsVersion)
        assertEquals(0, next.speedVersion)
    }
}
