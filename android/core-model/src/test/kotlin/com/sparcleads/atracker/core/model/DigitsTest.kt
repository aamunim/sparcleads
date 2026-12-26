package com.sparcleads.atracker.core.model

import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Test

class DigitsTest {
    @Test
    fun banglaDigitsBecomeAnAmount() {
        assertEquals("5000.50", "\u09eb\u09e6\u09e6\u09e6.\u09eb\u09e6".latinDigits())
        assertEquals("2027-01-05", "2027-01-05".latinDigits())
    }

    /** The times of quiet hours go to the server; a phone in Bangla must not write them in Bangla digits (D394). */
    @Test
    fun timesForTheServerStayInLatinDigits() {
        val before = Locale.getDefault()
        try {
            Locale.setDefault(Locale.forLanguageTag("bn-BD-u-nu-beng"))
            assertEquals("21:30", QuietHours.clock(21 * 60 + 30))
            assertEquals(21 * 60 + 30, QuietHours.parse(QuietHours.clock(21 * 60 + 30)))
            assertEquals("2.5", SupText.number(2.5))
        } finally {
            Locale.setDefault(before)
        }
    }
}
