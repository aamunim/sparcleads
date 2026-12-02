package com.sparcleads.atracker.feature.leads

import com.sparcleads.atracker.core.model.Holiday
import com.sparcleads.atracker.core.model.OfficeCalendar
import java.time.Instant
import java.time.ZoneId
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Test

class OfficeDaysTest {
    private val dhaka = ZoneId.of("Asia/Dhaka")

    @After
    fun reset() {
        OfficeDays.calendar = OfficeCalendar()
    }

    @Test
    fun chipsSkipFridayAndHolidays() {
        // Thursday 3 Dec 2026, noon in Dhaka: "tomorrow" is Friday, a day off, so Saturday
        val thursday = Instant.parse("2026-12-03T06:00:00Z")
        assertEquals(Instant.parse("2026-12-05T04:00:00Z"), LeadTime.at(thursday, dhaka, 1, 10))
        OfficeDays.calendar = OfficeCalendar(holidays = listOf(Holiday("h", "Victory Day", "2026-12-05", "2026-12-06")))
        assertEquals(Instant.parse("2026-12-07T04:00:00Z"), LeadTime.at(thursday, dhaka, 1, 10))
        // today is never moved
        assertEquals(Instant.parse("2026-12-03T12:00:00Z"), LeadTime.at(thursday, dhaka, 0, 18))
    }
}
