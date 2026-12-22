package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SelfServiceTest {
    @Test
    fun linkBaseComesFromTheWebHost() {
        val base = SelfLink.base("https://app.example.org/i/test-one/results/")
        assertEquals("https://app.example.org/a/", base)
        assertEquals("https://app.example.org/a/tok", SelfLink.url(base!!, "tok"))
        assertEquals(null, SelfLink.base(null))
        assertEquals("Android", SelfLink.device("Mozilla/5.0 (Linux; Android 14)"))
    }

    @Test
    fun statusParses() {
        val s = Json { ignoreUnknownKeys = true }.decodeFromString(
            SelfLinkStatus.serializer(),
            """{"on": true, "can_send": true, "active": true, "opens": 2,
               "sessions": [{"at": "2026-12-05T10:00:00Z", "phone": "013•••••401", "active": true}]}"""
        )
        assertTrue(s.active)
        assertEquals("013•••••401", s.sessions.single().phone)
    }

    @Test
    fun `the settings keep keys the app does not show`() {
        val c = SelfServiceConfig.from(JsonObject(mapOf("otp_per_day" to JsonPrimitive(50), "form_on" to JsonPrimitive(false))))
        assertEquals(false, c.form)
        assertEquals(true, c.continueOn)
        val out = c.copy(expiryDays = 200).toJson()
        assertEquals(JsonPrimitive(50), out["otp_per_day"])
        assertEquals(JsonPrimitive(90), out["expiry_days"])
    }
}
