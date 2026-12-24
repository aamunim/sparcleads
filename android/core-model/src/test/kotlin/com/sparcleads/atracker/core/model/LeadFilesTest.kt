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
}
