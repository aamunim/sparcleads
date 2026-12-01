package com.sparcleads.atracker.feature.auth

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class InviteLinksTest {
    private val token = "a".repeat(43)

    @Test
    fun readsWebAndAppLinks() {
        assertEquals(token, InviteLinks.tokenFrom("https://app.example.com/join/$token"))
        assertEquals(token, InviteLinks.tokenFrom("https://app.example.com/join/$token/?utm=x"))
        assertEquals(token, InviteLinks.tokenFrom("admissiontracker://join/$token"))
    }

    @Test
    fun ignoresOtherLinks() {
        assertNull(InviteLinks.tokenFrom("https://app.example.com/i/green/apply"))
        assertNull(InviteLinks.tokenFrom("https://app.example.com/join/short"))
        assertNull(InviteLinks.tokenFrom(null))
    }

    @Test
    fun normalisesTypedCodes() {
        assertEquals("K7QM2XPA", InviteLinks.normaliseCode("k7qm-2xpa"))
        assertEquals("K7QM2XPA", InviteLinks.normaliseCode(" K7QM 2XPA "))
        assertNull(InviteLinks.normaliseCode("K7QM"))
    }
}
