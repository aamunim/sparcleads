package com.sparcleads.atracker.feature.notifications

import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Test

class NoticeFormatTest {
    private val now = Instant.parse("2026-12-01T10:00:00Z")

    @Test
    fun relativeTimes() {
        assertEquals(NoticeTime.Now, NoticeFormat.time("2026-12-01T09:59:30Z", now))
        assertEquals(NoticeTime.Minutes(5), NoticeFormat.time("2026-12-01T09:55:00Z", now))
        assertEquals(NoticeTime.Hours(3), NoticeFormat.time("2026-12-01T07:00:00Z", now))
        assertEquals(NoticeTime.Date("29 Nov"), NoticeFormat.time("2026-11-29T07:00:00Z", now))
    }

    @Test
    fun readsPostgresTimestamps() {
        assertEquals(NoticeTime.Minutes(5), NoticeFormat.time("2026-12-01 09:54:30.123+00", now))
        assertEquals(NoticeTime.Minutes(5), NoticeFormat.time("2026-12-01T15:55:00+06:00", now))
    }

    @Test
    fun titlesLoseTheirLeadingEmoji() {
        assertEquals("Lead given to you", NoticeFormat.title("👥 Lead given to you"))
        assertEquals("Test One: Call Rafi", NoticeFormat.title("Test One: Call Rafi"))
        assertEquals("আপনাকে লিড দেওয়া হয়েছে", NoticeFormat.title("⏰ আপনাকে লিড দেওয়া হয়েছে"))
    }
}
