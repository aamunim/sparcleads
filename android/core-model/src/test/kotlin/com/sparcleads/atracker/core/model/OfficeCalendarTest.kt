package com.sparcleads.atracker.core.model

import java.time.LocalDate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class OfficeCalendarTest {
    private val cal = OfficeCalendar(
        holidays = listOf(
            Holiday("1", "Eid", "2027-03-30", "2027-04-01"),
            Holiday("2", "Old", "2027-04-03", "2027-04-03", isActive = false),
            Holiday("3", "Half", "2027-04-04", "2027-04-04", kind = "half_day", opens = "09:00", closes = "13:00")
        )
    )

    @Test
    fun fridayOffMovesThursdaysTomorrowToSaturday() {
        // Thursday 2027-03-25 → "tomorrow" is Friday 26 → Saturday 27
        assertEquals(LocalDate.of(2027, 3, 27), cal.nextOpen(LocalDate.of(2027, 3, 26)))
    }

    @Test
    fun aHolidayRangeSkipsAllItsDays() {
        assertEquals(LocalDate.of(2027, 4, 3), cal.nextOpen(LocalDate.of(2027, 3, 30)))
        assertEquals("Eid", cal.holidayOn(LocalDate.of(2027, 3, 31))?.name)
    }

    @Test
    fun inactiveAndHalfDaysStayOpen() {
        assertEquals(LocalDate.of(2027, 4, 3), cal.nextOpen(LocalDate.of(2027, 4, 3)))
        assertEquals(LocalDate.of(2027, 4, 4), cal.nextOpen(LocalDate.of(2027, 4, 4)))
    }

    @Test
    fun settingsChecks() {
        assertNull(cal.problem())
        assertEquals("days", cal.copy(workingDays = emptyList()).problem())
        assertEquals("format", cal.copy(opens = "9am").problem())
        assertEquals("order", cal.copy(opens = "18:00", closes = "09:00").problem())
    }
}
