package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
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
}
