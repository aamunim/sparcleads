package com.sparcleads.atracker.shared

import kotlin.test.Test
import kotlin.test.assertEquals

class TermsTest {
    private val lead = TermText("Lead", "Leads", "লিড")

    @Test
    fun overrideInMyLanguageWins() {
        assertEquals("Prospect", Terms.resolve(lead, TermText("Prospect", null, null), "en"))
        assertEquals("আগ্রহী", Terms.resolve(lead, TermText(null, null, "আগ্রহী"), "bn"))
    }

    @Test
    fun anEnglishOverrideNeverShowsInTheBanglaUi() {
        assertEquals("লিড", Terms.resolve(lead, TermText("Prospect", null, null), "bn"))
    }

    @Test
    fun pluralsAndFallbacks() {
        assertEquals("Leads", Terms.resolve(lead, null, "en", plural = true))
        assertEquals("Prospects", Terms.resolve(lead, TermText("Prospect", "Prospects", null), "en", plural = true))
        // no Bangla built-in: the override in the other language, then built-in English
        assertEquals("Prospect", Terms.resolve(TermText("Lead", null, null), TermText("Prospect", null, null), "bn"))
        assertEquals("Lead", Terms.resolve(TermText("Lead", null, null), null, "bn"))
    }
}
