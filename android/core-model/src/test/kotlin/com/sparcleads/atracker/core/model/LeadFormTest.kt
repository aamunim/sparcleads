package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LeadFormTest {
    @Test
    fun anEmptyFormNeedsNameContactAndCourse() {
        assertEquals(
            listOf(LeadForm.Problem.NAME_MISSING, LeadForm.Problem.CONTACT_MISSING, LeadForm.Problem.COURSE_MISSING),
            LeadForm().problems(coursesExist = true)
        )
    }

    @Test
    fun noCoursesSetUpMeansNoCourseNeeded() {
        assertTrue(LeadForm(name = "Rahim", phone = "01711000001").problems(coursesExist = false).isEmpty())
    }

    @Test
    fun aWhatsappUsernameIsEnoughWithoutAPhone() {
        val f = LeadForm(name = "Rahim", whatsappOnPhone = false, whatsappUsername = "@Rahim.bd", courseIds = setOf("c"))
        assertTrue(f.problems(coursesExist = true).isEmpty())
        assertEquals("rahim.bd", f.toRow(forEdit = false)["whatsapp_username"])
    }

    @Test
    fun badNumbersAreNamed() {
        val f = LeadForm(name = "R", phone = "0171", altPhone = "12", guardianPhone = "০১৭১১০০০০০১", email = "x@y")
        assertEquals(
            listOf(LeadForm.Problem.PHONE_INVALID, LeadForm.Problem.ALT_PHONE_INVALID, LeadForm.Problem.EMAIL_INVALID),
            f.problems(coursesExist = false)
        )
    }

    @Test
    fun foreignWhatsappNumbersAreAccepted() {
        assertTrue(LeadForm.validWhatsapp("+44 7700 900123"))
        assertTrue(LeadForm.validWhatsapp("০১৭১১০০০০০১"))
        assertTrue(!LeadForm.validWhatsapp("12345"))
    }

    @Test
    fun aNewLeadSendsOnlyFilledFields() {
        val row = LeadForm(name = " Rahim ", phone = "01711000001", area = " ").toRow(forEdit = false)
        assertEquals("Rahim", row["name"])
        assertEquals("01711000001", row["whatsapp_number"])
        assertTrue("area" !in row)
        assertTrue("rating" !in row)
    }

    @Test
    fun anEditSendsClearedFieldsAsNull() {
        val row = LeadForm(name = "Rahim", phone = "01711000001").toRow(forEdit = true)
        assertTrue("area" in row)
        assertNull(row["area"])
    }

    @Test
    fun saveAndNextKeepsSourceCoursesAndClearsTheRest() {
        val next = LeadForm(name = "A", phone = "01711000001", sourceId = "s", courseIds = setOf("c"), notes = "n").next()
        assertEquals(LeadForm(sourceId = "s", courseIds = setOf("c")), next)
    }

    @Test
    fun nextCallGroups() {
        assertEquals(NextCallGroup.NOT_SET, NextCall.group(null, 100, false))
        assertEquals(NextCallGroup.OVERDUE, NextCall.group(99, 100, true))
        assertEquals(NextCallGroup.TODAY, NextCall.group(100, 100, false))
        assertEquals(NextCallGroup.TOMORROW, NextCall.group(101, 100, false))
        assertEquals(NextCallGroup.THIS_WEEK, NextCall.group(107, 100, false))
        assertEquals(NextCallGroup.LATER, NextCall.group(108, 100, false))
    }

    @Test
    fun aListPageDecodes() {
        val page = Json { ignoreUnknownKeys = true }.decodeFromString<LeadPage>(
            """{"rows": [{"id": "1", "name": "Rahim", "phone": null, "whatsapp_username": "rahim", "stage_id": "s",
               "course_ids": [], "created_at": "2026-12-02T10:00:00Z", "starred": true, "match": "name", "extra": 1}],
               "total": 1, "offset": 0, "limit": 30}"""
        )
        assertEquals("@rahim", page.rows.single().contact)
        assertTrue(page.rows.single().starred)
    }
}
