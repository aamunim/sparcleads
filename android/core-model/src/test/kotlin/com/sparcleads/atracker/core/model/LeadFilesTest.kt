package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LeadFilesTest {
    @Test
    fun `pictures, PDFs and audio are taken, also when the phone does not know the type`() {
        assertEquals("image", FilePlan.kindOf("image/heic", "a"))
        assertEquals("pdf", FilePlan.kindOf("application/octet-stream", "Form.PDF"))
        assertEquals("audio", FilePlan.kindOf(null, "call.amr"))
        assertNull(FilePlan.kindOf("text/html", "page.html"))
        assertEquals("audio/amr", FilePlan.audioMime(null, "call.amr"))
    }

    @Test
    fun `a big photo is made smaller, a small one stays`() {
        assertEquals(2000 to 1500, FilePlan.fit(4000, 3000))
        assertEquals(800 to 600, FilePlan.fit(800, 600))
        assertEquals(2, FilePlan.sample(4000, 3000))
        assertEquals(1, FilePlan.sample(3999, 3000))
    }

    @Test
    fun `a paper with an exact size gets the whole photo in the middle`() {
        assertEquals(listOf(37, 0, 225, 300), FilePlan.place(3000, 4000, 300 to 300))
        assertEquals(listOf(0, 0, 300, 400), FilePlan.place(30, 40, 300 to 400))
    }

    @Test
    fun `a rule says what it takes`() {
        assertEquals("only_image", PaperRule(accept = "image").refuses("pdf"))
        assertEquals("only_pdf", PaperRule(accept = "pdf").refuses("audio"))
        assertNull(PaperRule(imgKb = 100).refuses("audio"))
        assertNull(PaperRule(width = 300).size)
    }

    @Test
    fun `a rule is saved only when it makes sense`() {
        assertNull(PaperRuleDraft().problem())
        assertEquals("pair", PaperRuleDraft(width = "300").problem())
        assertEquals("size", PaperRuleDraft(width = "300", height = "9000").problem())
        assertEquals("kb", PaperRuleDraft(imgKb = "1").problem())
        assertEquals("kb", PaperRuleDraft(pdfKb = "x").problem())
        // the picture's fields are hidden and forgotten when only a PDF is taken
        val pdf = PaperRuleDraft("pdf", width = "300", imgKb = "1", pdfKb = "500")
        assertNull(pdf.problem())
        assertEquals("null", pdf.row()["img_width"].toString())
        assertEquals("500", pdf.row()["pdf_max_kb"].toString())
    }

    @Test
    fun `every name in the ZIP is there once and stays in its folder`() {
        val items = listOf("a.jpg", "A.jpg", "../x.pdf").map { ZipItem("1", name = it, folder = "Papers") }
        assertEquals(listOf("Papers/a.jpg", "Papers/A (2).jpg", "Papers/x.pdf"), FilePlan.zipNames(items))
    }

    @Test
    fun `without a choice only admins see the files of others`() {
        val c = FilesConfig.from(JsonObject(emptyMap()))
        assertEquals("roles", c.who.mode)
        assertNull(c.problem())
        assertEquals("users", c.copy(who = WhoAccess("users")).problem())
        assertEquals(c, FilesConfig.from(c.toJson()))
    }

    @Test
    fun `a file that just arrived is not listed twice`() {
        fun w(id: String, lead: String, at: String) = WaitingFile(id, lead, "i/l/files", "a", "image/jpeg", "jpg", 1, null, at)
        val waiting =
            listOf(
                w("1", "l", "2026-12-24T01:00:00Z"),
                w("2", "l", "2026-12-24T02:00:00Z"),
                w("3", "l", "2026-12-24T03:00:00Z"),
                w("4", "x", "2026-12-24T04:00:00Z")
            )
        assertEquals(listOf("3", "1"), waitingFor(waiting, listOf(LeadFile("2", "a")), "l").map { it.id })
        assertEquals("i/l/files/1.jpg", waiting.first().path)
    }
}
