package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

class AnnouncementTest {
    @Test
    fun textFallsBackToEnglish() {
        val a = Announcement(titleEn = "Update", titleBn = "", bodyEn = "Now", bodyBn = "এখন")
        assertEquals("Update", a.title(bangla = true))
        assertEquals("এখন", a.body(bangla = true))
    }

    @Test
    fun buttonsGoToTheAppOrTheWeb() {
        assertEquals("plan", Announcement(buttonUrl = "/plan").appRoute)
        assertNull(Announcement(buttonUrl = "/plan").webUrl)
        assertEquals("https://example.org/x", Announcement(buttonUrl = "https://example.org/x").webUrl)
        assertNull(Announcement(buttonUrl = "javascript:x").webUrl)
    }

    @Test
    fun criticalStays() {
        assertFalse(Announcement(severity = "critical").canDismiss)
    }
}
