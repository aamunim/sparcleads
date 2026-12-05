package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SmsLengthTest {
    @Test
    fun sameRuleAsTheServer() {
        assertEquals(0, SmsLength.parts(""))
        assertEquals(1, SmsLength.parts("hello"))
        assertEquals(2, SmsLength.parts("a".repeat(161)))
        assertEquals(2, SmsLength.parts("a".repeat(159) + "["))
        assertEquals(1, SmsLength.parts("ক".repeat(70)))
        assertEquals(2, SmsLength.parts("ক".repeat(71)))
        assertEquals(3, SmsLength.parts("ক".repeat(135)))
        assertTrue(SmsLength.unicode("হ্যালো"))
    }
}
