package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class UploadsTest {
    private val rules = Json { ignoreUnknownKeys = true }.decodeFromString<UploadRules>(
        """{"can_edit":true,"defaults":{"img_max_side":1600,"img_max_kb":500,"pdf_max_kb":2048,"auto_tick":false},
           "papers":[{"id":"p1","name":"Photo","accept":"image","img_width":300,"img_height":300,"img_max_kb":60,
                      "passport":true,"passport_bg":"#CFE6FA","passport_face_pct":55},
                     {"id":"p2","name":"SSC certificate"}]}"""
    )

    @Test
    fun paperRuleWinsOverDefaults() {
        val photo = rules.ruleFor("p1")
        assertEquals(300, photo.width)
        assertEquals(60, photo.imgMaxKb)
        assertEquals(2048, photo.pdfMaxKb)
        assertTrue(photo.passport)
        val other = rules.ruleFor(null)
        assertEquals("any", other.accept)
        assertNull(other.width)
        assertEquals(500, other.imgMaxKb)
        assertFalse(rules.ruleFor("p2").passport)
    }

    @Test
    fun paperRuleChecks() {
        val p = rules.papers[1]
        assertFalse(p.custom)
        assertTrue(p.ok)
        assertFalse(p.copy(imgWidth = 300).ok)
        assertFalse(p.copy(passport = true).ok)
        assertTrue(p.copy(imgWidth = 300, imgHeight = 400, passport = true).ok)
        assertFalse(p.copy(imgMaxKb = 5).ok)
        assertFalse(UploadDefaults(imgMaxSide = 100).ok)
    }
}
