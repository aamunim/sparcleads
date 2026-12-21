package com.sparcleads.atracker.feature.leads

import java.time.ZoneId
import java.time.ZonedDateTime
import org.junit.Assert.assertEquals
import org.junit.Test

class QuickNextCallTest {
    private val zone = ZoneId.of("Asia/Dhaka")

    @Test fun morningOffersThisEvening() {
        val t = QuickNextCall.times(ZonedDateTime.of(2026, 12, 21, 11, 0, 0, 0, zone))
        assertEquals(
            listOf(QuickNextCall.Pick.EVENING, QuickNextCall.Pick.TOMORROW, QuickNextCall.Pick.TWO_DAYS, QuickNextCall.Pick.WEEK),
            t.map { it.first }
        )
        assertEquals(ZonedDateTime.of(2026, 12, 21, 18, 0, 0, 0, zone), t[0].second)
        assertEquals(ZonedDateTime.of(2026, 12, 22, 10, 0, 0, 0, zone), t[1].second)
        assertEquals(ZonedDateTime.of(2026, 12, 23, 10, 0, 0, 0, zone), t[2].second)
        assertEquals(ZonedDateTime.of(2026, 12, 28, 10, 0, 0, 0, zone), t[3].second)
    }

    @Test fun lateDayDropsThisEvening() {
        val t = QuickNextCall.times(ZonedDateTime.of(2026, 12, 21, 17, 30, 0, 0, zone))
        assertEquals(QuickNextCall.Pick.TOMORROW, t.first().first)
        assertEquals(3, t.size)
    }
}
