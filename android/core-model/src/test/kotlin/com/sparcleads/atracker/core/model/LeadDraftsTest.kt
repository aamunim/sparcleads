package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LeadDraftsTest {
    private val day = 24L * 60 * 60 * 1000

    @Test
    fun onlyANumberOrANameIsWorthKeeping() {
        assertFalse(LeadDrafts.keepable(LeadForm(notes = "hello")))
        assertTrue(LeadDrafts.keepable(LeadForm(phone = "017")))
        assertTrue(LeadDrafts.keepable(LeadForm(name = "Rahim")))
        assertEquals(emptyList<LeadDraft>(), LeadDrafts.upsert(emptyList(), "a", LeadForm(), 1000))
    }

    @Test
    fun upsertKeepsTheCreationTimeAndTheNewestTwenty() {
        var list = LeadDrafts.upsert(emptyList(), "a", LeadForm(phone = "017"), 1000)
        list = LeadDrafts.upsert(list, "a", LeadForm(phone = "01711", name = "Rahim"), 5000)
        assertEquals(1000L, list.single().createdAt)
        assertEquals("01711 · Rahim", LeadDrafts.label(list.single()))
        for (i in 1..25) list = LeadDrafts.upsert(list, "d$i", LeadForm(name = "n$i"), 5000L + i)
        assertEquals(20, list.size)
        assertEquals("d25", list.first().id)
        // clearing the form removes the draft
        assertEquals(19, LeadDrafts.upsert(list, "d25", LeadForm(), 6000).size)
    }

    @Test
    fun draftsOlderThanThirtyDaysGo() {
        val list = listOf(LeadDraft("old", 0, 0, LeadForm(name = "x")), LeadDraft("new", 29 * day, 29 * day, LeadForm(name = "y")))
        assertEquals(listOf("new"), LeadDrafts.prune(list, 31 * day).map { it.id })
    }
}
