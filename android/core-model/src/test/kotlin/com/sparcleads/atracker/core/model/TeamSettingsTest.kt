package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TeamSettingsTest {
    @Test
    fun doubleCallReadsDefaultsAndKeepsUnknownKeys() {
        val empty = DoubleCallConfig.from(JsonObject(emptyMap()))
        assertTrue(empty.enabled)
        assertEquals(30, empty.minutes)
        assertTrue(empty.countNotes)
        assertFalse(empty.countAttempts)
        val o = JsonObject(mapOf("minutes" to JsonPrimitive(60), "own" to JsonPrimitive(true), "future" to JsonPrimitive("x")))
        val cfg = DoubleCallConfig.from(o)
        assertEquals(60, cfg.minutes)
        assertTrue(cfg.own)
        val out = cfg.copy(minutes = 99999).toJson()
        assertEquals(1440, out["minutes"]!!.jsonPrimitive.int)
        assertEquals("x", out["future"]!!.jsonPrimitive.content)
        assertTrue(out["log_anyway"]!!.jsonPrimitive.boolean)
    }

    @Test
    fun callLockFallsBackOnUnknownWords() {
        val cfg = CallLockConfig.from(JsonObject(mapOf("mode" to JsonPrimitive("loud"), "override" to JsonPrimitive("all"))))
        assertEquals("block", cfg.mode)
        assertEquals("admin", cfg.override)
        assertEquals(3, cfg.copy(minutes = 1).toJson()["minutes"]!!.jsonPrimitive.int)
        assertEquals("warn", CallLockConfig.from(cfg.copy(mode = "warn").toJson()).mode)
    }

    @Test
    fun notificationsKeepQuietHoursFlagAndCountOff() {
        val o = JsonObject(
            mapOf(
                "kinds" to JsonObject(mapOf("lead_assigned" to JsonPrimitive(false))),
                "assigned_in_quiet_hours" to JsonPrimitive(true)
            )
        )
        val cfg = NotificationsConfig.from(o)
        assertFalse(cfg.isOn("lead_assigned"))
        assertTrue(cfg.isOn("anything_else"))
        val kinds = listOf(
            NotificationKind("lead_assigned", "leads", true, 1, "Lead assigned", "লিড দেওয়া হয়েছে"),
            NotificationKind("security", "system", false, 2, "Security", "নিরাপত্তা"),
            NotificationKind("feedback_new", "feedback", true, 3, "New feedback", "নতুন মতামত")
        )
        assertEquals(1, cfg.offCount(kinds))
        assertEquals("system", NotificationsConfig.groupOf(kinds[2]))
        val out = cfg.with("lead_assigned", true).with("feedback_new", false).toJson()
        assertTrue(out["assigned_in_quiet_hours"]!!.jsonPrimitive.boolean)
        assertTrue(out["kinds"]!!.jsonObject["lead_assigned"]!!.jsonPrimitive.boolean)
        assertFalse(out["kinds"]!!.jsonObject["feedback_new"]!!.jsonPrimitive.boolean)
    }

    @Test
    fun webAccessNeedsAPickAndWritesWho() {
        val d = WebAccessConfig.from(JsonObject(emptyMap()))
        assertEquals("roles", d.mode)
        assertEquals(listOf("team_leader"), d.roles)
        assertFalse(d.problem)
        assertTrue(d.copy(mode = "users").problem)
        assertFalse(d.copy(mode = "users", enabled = false).problem)
        val out = d.copy(mode = "users").toggleUser("u1").toJson()
        assertEquals("users", out["who"]!!.jsonObject["mode"]!!.jsonPrimitive.content)
        assertEquals("u1", WebAccessConfig.from(out).userIds.single())
        assertTrue(WebAccessConfig.from(out).toggleRole("team_leader").roles.isEmpty())
    }
}
