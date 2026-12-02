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
}
