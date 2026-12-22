package com.sparcleads.atracker.core.model

import java.time.Instant
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class EventOfflineTest {
    private val now = Instant.parse("2027-01-15T06:00:00Z")
    private val fair = EventDetail("e1", "Fair", "2027-01-15T04:00:00+00:00", "2027-01-15T11:00:00+00:00")

    private fun waiting(phone: String, at: String) = WaitingCapture(
        "c-$phone",
        "e1",
        "Fair",
        at,
        buildJsonObject {
            put("phone", phone)
            put("name", "Rina")
        }
    )

    @Test
    fun liveFollowsTheServersRule() {
        assertTrue(EventOffline.live(fair, now))
        assertTrue(EventOffline.live(fair, Instant.parse("2027-01-15T03:00:00Z")))
        assertFalse(EventOffline.live(fair, Instant.parse("2027-01-15T02:59:00Z")))
        assertTrue(EventOffline.live(fair, Instant.parse("2027-01-16T10:59:00Z")))
        assertFalse(EventOffline.live(fair, Instant.parse("2027-01-16T11:01:00Z")))
        assertFalse(EventOffline.live(fair.copy(status = "closed"), now))
        assertFalse(EventOffline.live(fair.copy(startAt = "?"), now))
    }

    @Test
    fun oldEventsLeaveThePhone() {
        val old = SavedEvent(fair.copy(id = "old", endAt = "2027-01-10T11:00:00Z"))
        val box = EventOffline.putEvent(EventBox(events = listOf(old, SavedEvent(fair))), SavedEvent(fair.copy(name = "New name")), now)
        assertEquals(listOf("New name"), box.events.map { it.event.name })
        assertTrue(EventOffline.putEvent(box, SavedEvent(fair.copy(status = "closed")), now).events.isEmpty())
    }

    @Test
    fun theSameNumberWithinFiveMinutesIsAskedAbout() {
        val list = listOf(waiting("01300000511", "2027-01-15T05:57:00Z"), waiting("01300000512", "2027-01-15T05:50:00Z"))
        assertNotNull(EventOffline.recent(list, "e1", "+8801300000511", now))
        assertNull(EventOffline.recent(list, "e1", "01300000512", now))
        assertNull(EventOffline.recent(list, "e2", "01300000511", now))
    }

    @Test
    fun theServerGetsTheIdAndTheTime() {
        val w = waiting("01300000511", "2027-01-15T05:57:00Z")
        assertEquals("Rina", w.name)
        assertEquals(
            """{"phone":"01300000511","name":"Rina","client_id":"c-01300000511","captured_at":"2027-01-15T05:57:00Z"}""",
            w.payload().toString()
        )
    }
}
