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
    fun upsertKeepsTheCreationTimeAndTheNewestFifty() {
        var list = LeadDrafts.upsert(emptyList(), "a", LeadForm(phone = "017"), 1000)
        list = LeadDrafts.upsert(list, "a", LeadForm(phone = "01711", name = "Rahim"), 5000)
        assertEquals(1000L, list.single().createdAt)
        assertEquals("01711 · Rahim", LeadDrafts.label(list.single()))
        for (i in 1..55) list = LeadDrafts.upsert(list, "d$i", LeadForm(name = "n$i"), 5000L + i)
        assertEquals(50, list.size)
        assertEquals("d55", list.first().id)
        // clearing the form removes the draft
        assertEquals(49, LeadDrafts.upsert(list, "d55", LeadForm(), 6000).size)
    }

    @Test
    fun draftsOlderThanThirtyDaysGo() {
        val list = listOf(LeadDraft("old", 0, 0, LeadForm(name = "x")), LeadDraft("new", 29 * day, 29 * day, LeadForm(name = "y")))
        assertEquals(listOf("new"), LeadDrafts.prune(list, 31 * day).map { it.id })
    }

    @Test
    fun pickedNumbersBecomeDraftsOncePerNumber() {
        val old = LeadDraft("a", 1000, 1000, LeadForm(phone = "01300001234"))
        val picked = listOf(
            LeadDraft(
                "p1",
                0,
                0,
                LeadForm(phone = "+8801300001234", name = "Abdul Hannan", phoneIntro = "Principal"),
                LeadDraft.ORIGIN_CALL_LOG
            ),
            LeadDraft("p2", 0, 0, LeadForm(phone = "01300007781"), LeadDraft.ORIGIN_CALL_LOG, callType = 3, callAt = 900, calls = 2)
        )
        val list = LeadDrafts.addNumbers(listOf(old), picked, 2000)
        assertEquals(2, list.size)
        val a = list.first { it.id == "a" }
        assertEquals("Abdul Hannan", a.form.name)
        assertEquals("Principal", a.form.phoneIntro)
        assertEquals(1000L, a.createdAt)
        val p2 = list.first { it.id == "p2" }
        assertEquals(LeadDraft.ORIGIN_CALL_LOG, p2.origin)
        assertEquals(2000L, p2.createdAt)
        assertEquals(2, p2.calls)
    }

    @Test
    fun anIntroWithoutItsNumberIsNotSent() {
        val row = LeadForm(name = "A", phone = "01300001234", phoneIntro = " Principal ", guardianPhoneIntro = "Brother").toRow(false)
        assertEquals("Principal", row["phone_intro"])
        assertFalse(row.containsKey("guardian_phone_intro"))
        assertTrue(
            LeadForm(
                name = "A",
                phone = "01300001234",
                phoneIntro = "x".repeat(201)
            ).problems(false).contains(LeadForm.Problem.INTRO_TOO_LONG)
        )
    }
}
