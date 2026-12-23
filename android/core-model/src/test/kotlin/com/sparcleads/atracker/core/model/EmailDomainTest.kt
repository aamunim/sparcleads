package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The answer of `email-domain` (D367). */
class EmailDomainTest {
    private fun read(s: String) = Json { ignoreUnknownKeys = true }.decodeFromString(EmailDomain.serializer(), s)

    @Test
    fun `SPF and DKIM make a domain ready, DMARC does not matter`() {
        val d = read(
            """{"domain": "example.org", "mailbox": false, "checks": [{"key": "spf", "state": "ok", "host": "send.example.org"},
                {"key": "dkim", "state": "ok", "host": "x"}, {"key": "dmarc", "state": "missing", "host": "_dmarc.example.org"}]}"""
        )
        assertTrue(d.ready)
        assertFalse(d.copy(checks = d.checks.map { if (it.key == "dkim") it.copy(state = "unknown") else it }).ready)
    }

    @Test
    fun `an error or a mailbox address is never ready`() {
        assertEquals("dns", read("""{"error": "dns"}""").error)
        assertFalse(read("""{"error": "dns"}""").ready)
        assertFalse(read("""{"domain": "gmail.com", "mailbox": true, "checks": []}""").ready)
    }
}
