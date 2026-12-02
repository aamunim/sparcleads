package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CallCaptureTest {
    private val rahim = CallCapture.sha256("01711000001")

    @Test
    fun directionsFollowTheCallLogTypes() {
        assertEquals("outgoing", CallCapture.direction(2))
        assertEquals("incoming", CallCapture.direction(7))
        assertEquals("missed", CallCapture.direction(4))
        assertEquals("rejected", CallCapture.direction(5))
        assertNull(CallCapture.direction(6)) // blocked calls are skipped
    }

    @Test
    fun onlyBangladeshMobilesAreHashed() {
        assertEquals(rahim, CallCapture.hash("+880 1711-000001"))
        assertNull(CallCapture.hash("029123456"))
        assertNull(CallCapture.hash(null))
        assertEquals(64, rahim.length)
    }

    @Test
    fun captureKeepsNewLeadableCallsOnce() {
        val calls = listOf(
            PhoneCall("1", "01711000001", 2, 95, 2_000),
            PhoneCall("2", "029123456", 2, 10, 3_000), // landline: never kept
            PhoneCall("3", "01711000001", 6, 0, 4_000), // blocked: skipped
            PhoneCall("0", "01711000001", 1, 30, 500) // older than the mark
        )
        val (queue, newest) = CallCapture.capture(calls, sinceMillis = 1_000, queue = emptyList())
        assertEquals(listOf("1"), queue.map { it.id })
        assertEquals(rahim, queue.single().hash)
        assertEquals("1970-01-01T00:00:02Z", queue.single().calledAt)
        assertEquals(4_000, newest)
        // read again: nothing new
        assertEquals(queue, CallCapture.capture(calls, sinceMillis = 1_000, queue = queue).first)
    }

    @Test
    fun theQueueKeepsTheNewest() {
        val old = (1..CallCapture.QUEUE_LIMIT).map { QueuedCall("o$it", rahim, "outgoing", 0, "x") }
        val (queue, _) = CallCapture.capture(listOf(PhoneCall("new", "01711000001", 2, 5, 10)), 0, old)
        assertEquals(CallCapture.QUEUE_LIMIT, queue.size)
        assertEquals("new", queue.last().id)
        assertEquals("o2", queue.first().id)
    }
}
