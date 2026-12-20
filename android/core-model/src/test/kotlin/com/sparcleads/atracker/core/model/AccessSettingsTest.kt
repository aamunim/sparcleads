package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class AccessSettingsTest {
    private fun obj(s: String) = Json.parseToJsonElement(s).jsonObject

    @Test fun studentsTabReadsAndWrites() {
        val c = StudentsTabConfig.from(obj("""{"enabled": false, "who": {"mode": "roles", "roles": ["team_leader"]}}"""))
        assertEquals(false, c.enabled)
        assertEquals(listOf("team_leader"), c.who.roles)
        assertEquals(c, StudentsTabConfig.from(c.toJson()))
    }

    @Test fun defaultsWhenEmpty() {
        assertEquals(StudentsTabConfig(), StudentsTabConfig.from(obj("{}")))
        assertEquals(ContactsAccessConfig(), ContactsAccessConfig.from(obj("""{"who": {"mode": "nobody"}}""")))
    }

    @Test fun someRolesOrPeopleNeedAPick() {
        val c = ContactsAccessConfig(WhoAccess(mode = "users"))
        assertEquals("users", c.problem())
        assertNull(c.copy(who = c.who.toggleUser("u1")).problem())
        // a turned-off Students tab needs no pick
        assertNull(StudentsTabConfig(enabled = false, who = WhoAccess(mode = "roles")).problem())
    }

    @Test fun quietWindowReadsMinutes() {
        assertEquals(QuietHours(21 * 60, 9 * 60), QuietWindow("21:00", "09:00").hours())
        assertNull(QuietWindow("08:00", "08:00").hours())
        assertNull(QuietWindow(null, "08:00").hours())
    }
}
