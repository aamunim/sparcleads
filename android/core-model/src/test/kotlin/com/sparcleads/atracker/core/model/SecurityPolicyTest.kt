package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SecurityPolicyTest {
    @Test fun appLockDefaultsWhenMissing() {
        val p = AppLockPolicy.from(null)
        assertEquals("optional", p.mode)
        assertEquals(15, p.maxTimeoutMin)
    }

    @Test fun waitNeverLongerThanPolicy() {
        val p = AppLockPolicy("required", 5)
        assertEquals(5, p.timeout(30))
        assertEquals(1, p.timeout(1))
        assertEquals(listOf(0, 1, 5), p.choices)
    }

    @Test fun locksOnlyAfterTheWait() {
        assertFalse(AppLockPolicy.shouldLock(null, 1_000_000, 0))
        assertTrue(AppLockPolicy.shouldLock(1_000_000, 1_000_001, 0))
        assertFalse(AppLockPolicy.shouldLock(0, 4 * 60_000L, 5))
        assertTrue(AppLockPolicy.shouldLock(0, 5 * 60_000L, 5))
    }

    @Test fun easyPinsAreRefused() {
        assertFalse(AppLockPolicy.pinOk("1111"))
        assertFalse(AppLockPolicy.pinOk("1234"))
        assertFalse(AppLockPolicy.pinOk("987654"))
        assertFalse(AppLockPolicy.pinOk("12a4"))
        assertFalse(AppLockPolicy.pinOk("123"))
        assertTrue(AppLockPolicy.pinOk("2580"))
    }

    @Test fun formKeepsTheNewParts() {
        val base = Json.parseToJsonElement("""{"integrity": {"on_fail": "block"}}""").jsonObject
        val form =
            SecurityForm(
                bySms = true,
                smsSignIn = true,
                byEmail = false,
                appLockMode = "required",
                appLockMaxMin = 5,
                noReuseLast = 3,
                expiryDays = 90
            )
        val saved = form.into(base)
        assertEquals(form, SecurityForm.from(saved))
        assertTrue(saved["integrity"] is JsonObject)
        assertEquals("required", AppLockPolicy.from(saved).mode)
    }
}
