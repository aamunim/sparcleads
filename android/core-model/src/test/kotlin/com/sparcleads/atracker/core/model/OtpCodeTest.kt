package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OtpCodeTest {
    @Test
    fun banglaDigitsAndPastedTextBecomeSixDigits() {
        assertEquals("123456", OtpCode.clean("১২৩ ৪৫৬"))
        assertEquals("123456", OtpCode.clean("Code: 123456789"))
    }

    @Test
    fun mobiles() {
        assertTrue(OtpCode.isMobile("+880 1300-000001"))
        assertTrue(OtpCode.isMobile("০১৩০০০০০০০১"))
        assertFalse(OtpCode.isMobile("0130000000"))
        assertFalse(OtpCode.isMobile("02300000001"))
    }
}
