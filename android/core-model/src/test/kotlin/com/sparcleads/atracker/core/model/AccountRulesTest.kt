package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AccountRulesTest {
    private val avoid = listOf("Rafid Hasan", "01300000123", "rafid@example.com", "Greenfield College")

    @Test
    fun passwordRules() {
        assertTrue(AccountRules.passwordChecks("Nodi-Pahar-2026", avoid).ok)
        assertFalse(AccountRules.passwordChecks("short1", avoid).long)
        assertFalse(AccountRules.passwordChecks("rafid2026!", avoid).notPersonal)
        assertFalse(AccountRules.passwordChecks("greenfield99", avoid).notPersonal)
        assertFalse(AccountRules.passwordChecks("12345678", avoid).notEasy)
        assertFalse(AccountRules.passwordChecks("aaaaaaaaaa", avoid).notEasy)
        assertEquals(0, AccountRules.passwordChecks("", avoid).score)
    }

    @Test
    fun deleteNeedsTheWord() {
        assertTrue(AccountRules.deleteConfirmed(" delete "))
        assertTrue(AccountRules.deleteConfirmed("DELETE"))
        assertFalse(AccountRules.deleteConfirmed("DELET"))
    }

    @Test
    fun initials() {
        assertEquals("RH", AccountRules.initials("Rafid Hasan"))
        assertEquals("RA", AccountRules.initials("rafid"))
        assertEquals("RA", AccountRules.initials(null, "rafid@example.com"))
        assertEquals("?", AccountRules.initials(" ", null))
    }

    @Test
    fun decodesServerAnswers() {
        val json = Json { ignoreUnknownKeys = true }
        val s = json.decodeFromString<SecurityStatus>(
            """{"required_from": null, "satisfied": true, "aal": "aal1", "recovery_codes_left": 0, "policy": {}}"""
        )
        assertEquals(null, s.requiredFrom)
        val rows = json.decodeFromString<List<UserSession>>(
            """[{"session_id": "5e55", "user_id": "u", "device_key": "d", "label": "Samsung A15", "platform": "android",
                "app_version": "1.4.0", "ip_prefix": "103.1.2", "created_at": "2026-10-03T08:00:00+00:00",
                "last_seen_at": "2026-12-10T09:00:00+00:00", "mfa_at": null, "revoked_at": null}]"""
        )
        assertEquals("Samsung A15", rows.single().label)
        val d = json.decodeFromString<DeleteResult>("""{"deleted": false, "wrong_password": true}""")
        assertTrue(d.wrongPassword)
    }
}
