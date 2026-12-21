package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OptOutCsvTest {
    @Test
    fun buildsRowsWithHeader() {
        val csv = OptOutCsv.build(
            listOf(
                OptOutExportRow("phone", "sms", "opted_out", "sms_keyword", "2026-12-09T10:00:00Z", "+8801300000112", "আরিফ হোসেন"),
                OptOutExportRow("phone", "sms", "opted_out_all", "staff_verbal", "2026-12-07T10:00:00Z", "013•••••147", "Rahim, Uddin")
            )
        )
        val lines = csv.removePrefix("\uFEFF").trimEnd().split("\r\n")
        assertEquals("Number or email,Kind,Channel,Status,How,Date,Lead", lines[0])
        assertEquals("+8801300000112,phone,sms,opted_out,sms_keyword,2026-12-09,আরিফ হোসেন", lines[1])
        assertEquals("013•••••147,phone,all,opted_out_all,staff_verbal,2026-12-07,\"Rahim, Uddin\"", lines[2])
        assertTrue(csv.startsWith("\uFEFF"))
    }

    @Test
    fun formulasAreDefused() {
        assertEquals("'=HYPERLINK(1)", OptOutCsv.cell("=HYPERLINK(1)"))
        assertEquals("'@x", OptOutCsv.cell("@x"))
        assertEquals("+8801300000112", OptOutCsv.cell("+8801300000112"))
        assertEquals("\"a \"\"b\"\"\"", OptOutCsv.cell("a \"b\""))
    }

    @Test
    fun fileName() {
        assertEquals("opted-out-2026-12-21.csv", OptOutCsv.fileName("2026-12-21", null))
        assertEquals("opted-out-sms-2026-12-21.csv", OptOutCsv.fileName("2026-12-21", "sms"))
    }

    @Test
    fun storeUpdateCard() {
        val policy = VersionPolicy(minPushVersionCode = 120)
        assertTrue(StoreUpdate.needed(100, policy))
        assertFalse(StoreUpdate.needed(120, policy))
        assertFalse(StoreUpdate.needed(100, null))
        assertTrue(StoreUpdate.showOnHome(100, policy, laterFor = null))
        assertFalse(StoreUpdate.showOnHome(100, policy, laterFor = 120))
        // the platform raised the minimum again: the card comes back
        assertTrue(StoreUpdate.showOnHome(100, policy.copy(minPushVersionCode = 130), laterFor = 120))
    }
}
