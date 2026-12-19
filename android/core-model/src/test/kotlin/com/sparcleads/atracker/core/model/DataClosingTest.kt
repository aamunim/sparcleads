package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class DataClosingTest {
    private val json = Json { ignoreUnknownKeys = true }

    @Test
    fun readsTheServerShape() {
        val v = json.decodeFromString<InstitutionLifecycle>(
            """{"name":"Test Two","name_bn":"টেস্ট টু","status":"active","paid_until":null,"closing_at":null,
            "deletion_after":null,"pending_days":7,"can_export":true,"can_close":true,"can_close_now":true,"confirmed":false,
            "keep_days":7,"exports_today":1,"jobs":[{"id":"j1","status":"ready","progress":100,"format":"csv",
            "files":[{"path":"i/j1/leads.csv","table":"leads","rows":3,"bytes":1200}],"rows":5,"error":null,
            "created_at":"2026-12-19T10:00:00+00:00","ready_at":"2026-12-19T10:05:00+00:00",
            "expires_at":"2026-12-26T10:05:00+00:00","downloads":0,"by":"Omar"}]}"""
        )
        assertEquals("leads.csv", v.jobs[0].files[0].name)
        assertEquals(1200L, v.jobs[0].bytes)
        assertNull(v.running)
        assertTrue(v.canStartExport)
    }

    @Test
    fun exportLimits() {
        val base = InstitutionLifecycle(name = "Test Two", status = "active", canExport = true)
        val job = ExportJob(id = "j", status = "running", createdAt = "2026-12-19T10:00:00Z")
        assertFalse(base.copy(jobs = listOf(job)).canStartExport)
        assertFalse(base.copy(exportsToday = 3).canStartExport)
        assertFalse(base.copy(canExport = false).canStartExport)
    }

    @Test
    fun nameConfirm() {
        val v = InstitutionLifecycle(name = "Test Two", nameBn = "টেস্ট টু", status = "active")
        assertTrue(v.nameMatches("  test two "))
        assertTrue(v.nameMatches("টেস্ট টু"))
        assertFalse(v.nameMatches("Test"))
        assertFalse(v.nameMatches(" "))
    }

    @Test
    fun sizes() {
        assertEquals("96 B", InstitutionLifecycle.size(96))
        assertEquals("820 KB", InstitutionLifecycle.size(820_400))
        assertEquals("12.4 MB", InstitutionLifecycle.size(12_400_000))
    }
}
