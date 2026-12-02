package com.sparcleads.atracker.feature.leads

import com.sparcleads.atracker.core.model.NextCallGroup
import java.time.Instant
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LeadTimeTest {
    private val dhaka = ZoneId.of("Asia/Dhaka")
    private val now = Instant.parse("2026-12-02T06:00:00Z") // 12:00 in Dhaka

    @Test
    fun readsBothTimestampForms() {
        assertEquals(Instant.parse("2026-12-01T10:00:00Z"), LeadTime.parse("2026-12-01 10:00:00+00"))
        assertEquals(Instant.parse("2026-12-01T10:00:00Z"), LeadTime.parse("2026-12-01T16:00:00+06:00"))
        assertNull(LeadTime.parse("not a time"))
    }

    @Test
    fun groupsFollowLocalDays() {
        assertEquals(NextCallGroup.OVERDUE, LeadTime.group("2026-12-02T05:00:00Z", now, dhaka))
        assertEquals(NextCallGroup.TODAY, LeadTime.group("2026-12-02T17:00:00Z", now, dhaka)) // 23:00 Dhaka
        assertEquals(NextCallGroup.TOMORROW, LeadTime.group("2026-12-02T18:30:00Z", now, dhaka)) // 00:30 next day
        assertEquals(NextCallGroup.NOT_SET, LeadTime.group(null, now, dhaka))
    }

    @Test
    fun daysAreShownInTheInstitutionZone() {
        assertEquals("3 Dec", LeadTime.day("2026-12-02T18:30:00Z", dhaka))
    }

    @Test
    fun presetsAreLocalTimes() {
        val chips = LeadTime.stageDateChips(now, dhaka)
        assertEquals(Instant.parse("2026-12-03T05:00:00Z"), chips.first().second) // tomorrow 11:00 Dhaka
        val next = LeadTime.nextCallChips(now, dhaka)
        assertEquals(LeadTime.Preset.THIS_EVENING, next[1].first) // it is noon, so "this evening" is offered
        assertEquals(Instant.parse("2026-12-02T12:00:00Z"), next[1].second)
        val late = LeadTime.nextCallChips(Instant.parse("2026-12-02T12:00:00Z"), dhaka) // 18:00 Dhaka
        assertEquals(LeadTime.Preset.TOMORROW, late[1].first)
        assertEquals(Instant.parse("2027-03-02T04:00:00Z"), LeadTime.tryAgain(now, dhaka, 3))
    }

    @Test
    fun defaultNextCallAfterACall() {
        // noon in Dhaka: "in 2 hours" is offered
        assertEquals(Instant.parse("2026-12-02T08:00:00Z"), LeadTime.defaultAfterCall("no_answer", now, dhaka))
        // 19:00 in Dhaka: 21:00 is too late, so tomorrow 10:00
        val evening = Instant.parse("2026-12-02T13:00:00Z")
        assertEquals(Instant.parse("2026-12-03T04:00:00Z"), LeadTime.defaultAfterCall("busy", evening, dhaka))
        assertEquals(Instant.parse("2026-12-05T04:00:00Z"), LeadTime.defaultAfterCall("connected", now, dhaka))
        assertNull(LeadTime.defaultAfterCall("wrong_number", now, dhaka))
        assertEquals(3, LeadTime.afterCallChips(evening, dhaka).size)
    }

    @Test
    fun handoverDueChips() {
        // 12:00 in Dhaka: today is 6 PM, tomorrow 11 AM
        assertEquals(Instant.parse("2026-12-02T12:00:00Z"), LeadTime.handoverToday(now, dhaka))
        assertEquals(Instant.parse("2026-12-03T05:00:00Z"), LeadTime.handoverTomorrow(now, dhaka))
        // 17:10 in Dhaka: 6 PM is under an hour away, so 18:10 rounded up to 18:30
        assertEquals(Instant.parse("2026-12-02T12:30:00Z"), LeadTime.handoverToday(Instant.parse("2026-12-02T11:10:00Z"), dhaka))
        // 17:40: 18:40 rounds up to 19:00
        assertEquals(Instant.parse("2026-12-02T13:00:00Z"), LeadTime.handoverToday(Instant.parse("2026-12-02T11:40:00Z"), dhaka))
    }
}
