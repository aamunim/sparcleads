package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PendingCallTest {
    @Test fun readyOnlyAfterLeavingAndBeforeExpiry() {
        val start = 1_000_000L
        assertFalse(PendingCall("l1", "01300000001", start, left = false).ready(start + 60_000))
        assertTrue(PendingCall("l1", "01300000001", start, left = true).ready(start + 60_000))
        assertFalse(PendingCall("l1", "01300000001", start, left = true).ready(start + PendingCall.MAX_AGE_MS + 1))
    }

    @Test fun secondsAway() {
        assertEquals(135, PendingCall("l1", null, 0L, true).secondsAway(135_400))
        assertEquals(0, PendingCall("l1", null, 5_000L, true).secondsAway(1_000))
    }

    @Test fun numbersMatchAcrossPrefixes() {
        assertTrue(PendingCall.sameNumber("+8801300000001", "01300000001"))
        assertTrue(PendingCall.sameNumber("880 1300-000001", "1300000001"))
        assertFalse(PendingCall.sameNumber("01300000001", "01300000002"))
        assertFalse(PendingCall.sameNumber(null, "01300000001"))
    }

    @Test fun sourceIsTheLeadPageUnlessSaid() {
        assertEquals(PendingCall.SOURCE_LEAD, PendingCall("l1", null, 0L, true).source)
        assertEquals(PendingCall.SOURCE_LIST, PendingCall("l1", null, 0L, true, PendingCall.SOURCE_LIST).source)
    }
}
