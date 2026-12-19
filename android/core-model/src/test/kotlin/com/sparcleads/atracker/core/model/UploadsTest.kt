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

    @Test
    fun exactSizeCropsTheMiddle() {
        val r = rules.ruleFor("p1") // 300×300
        val wide = UploadPlan.plan(4000, 3000, r)
        assertEquals(ImagePlan(500, 0, 3000, 3000, 300, 300), wide)
        val tall = UploadPlan.plan(3000, 4000, r)
        assertEquals(ImagePlan(0, 500, 3000, 3000, 300, 300), tall)
    }

    @Test
    fun otherPicturesShrinkTheLongestSideOnly() {
        val r = rules.ruleFor(null) // 1600 longest side
        assertEquals(ImagePlan(0, 0, 4000, 3000, 1600, 1200), UploadPlan.plan(4000, 3000, r))
        assertEquals(ImagePlan(0, 0, 800, 600, 800, 600), UploadPlan.plan(800, 600, r))
        assertEquals(4, UploadPlan.sampleSize(4000, 3000, 900, 700))
        assertEquals(1, UploadPlan.sampleSize(800, 600, 800, 600))
    }

    @Test
    fun kindsAndAccept() {
        assertEquals(FileKind.Pdf, UploadPlan.kindOf("application/pdf"))
        assertEquals(FileKind.Image, UploadPlan.kindOf(null, "photo.JPG"))
        assertEquals(FileKind.Other, UploadPlan.kindOf("text/plain", "a.txt"))
        assertEquals("only_image", UploadPlan.acceptError(rules.ruleFor("p1"), FileKind.Pdf))
        assertNull(UploadPlan.acceptError(rules.ruleFor(null), FileKind.Pdf))
        assertEquals("bad_type", UploadPlan.acceptError(rules.ruleFor(null), FileKind.Other))
        assertEquals("340 KB", UploadPlan.sizeText(340 * 1024L))
        assertEquals("1.5 MB", UploadPlan.sizeText(1536 * 1024L))
    }

    @Test
    fun leadFilesParse() {
        val f = Json { ignoreUnknownKeys = true }.decodeFromString<LeadFiles>(
            """{"can_edit":true,"folder":"i/l","files":[{"id":"f1","name":"Photo.jpg","mime":"image/jpeg",
               "size_bytes":58000,"width":300,"height":300,"path":"i/l/a.jpg","paper":"Photo"}]}"""
        )
        assertEquals("i/l", f.folder)
        assertFalse(f.files[0].isPdf)
    }

    @Test
    fun fileServiceStates() {
        assertEquals("no_key", FileService("ilovepdf").state)
        assertEquals("testing", FileService("ilovepdf", keyHint = "••••abcd", testState = "pending").state)
        assertEquals("refused", FileService("removebg", keyHint = "••••abcd", testState = "failed", lastProblem = "key_refused").state)
        assertEquals("ok", FileService("removebg", keyHint = "••••abcd", testState = "ok").state)
        assertTrue(FileService.looksRight("ilovepdf", "project_public_0123456789abcdef0123456789"))
        assertFalse(FileService.looksRight("ilovepdf", "secret_key_0123456789abcdef"))
        assertTrue(FileService.looksRight("removebg", "AbCdEfGh12345678WxYz9876"))
        assertEquals("removebg", FileServices().of("removebg").service)
    }

    @Test
    fun pdfCompressReachesTheRule() {
        val r = Json { ignoreUnknownKeys = true }.decodeFromString<UploadRules>("""{"pdf_compress":true}""")
        assertTrue(r.ruleFor(null).pdfCompress)
        assertFalse(rules.ruleFor(null).pdfCompress)
        val f = LeadFile("f", "a.pdf", "application/pdf", path = "i/l/a.pdf", processState = "working")
        assertTrue(f.shrinking)
    }
}
