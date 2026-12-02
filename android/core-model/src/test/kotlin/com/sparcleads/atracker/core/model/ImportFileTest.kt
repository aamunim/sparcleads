package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ImportFileTest {
    @Test
    fun readsQuotedCellsBomAndCrlf() {
        val rows = Csv.parse(
            "Name,Phone,Notes\r\n\"Rahim, Jr\",01711000001,\"Said \"\"call later\"\"\"\r\n\r\nকরিম,1711000002,\"two\nlines\"\n"
        )
        assertEquals(listOf("Name", "Phone", "Notes"), rows[0])
        assertEquals(listOf("Rahim, Jr", "01711000001", "Said \"call later\""), rows[1])
        assertEquals(listOf("করিম", "1711000002", "two\nlines"), rows[2])
        assertEquals(3, rows.size)
    }

    @Test
    fun readsSemicolons() {
        assertEquals(listOf("a", "b"), Csv.parse("a;b\n1;2")[0])
    }

    @Test
    fun writesSafeCells() {
        val text = Csv.write(listOf("Name", "Phone"), listOf(listOf("=HYPERLINK(1)", "01711000001"), listOf("A, B", null)))
        assertTrue(text.startsWith("\uFEFFName,Phone\r\n"))
        assertTrue(text.contains("'=HYPERLINK(1),\"01711000001\""))
        assertTrue(text.contains("\"A, B\","))
        // and it reads back
        assertEquals(listOf("A, B", ""), Csv.parse(text)[2])
    }

    @Test
    fun guessesColumns() {
        val m = ImportField.guess(listOf("Student Name", "Mobile", "Guardian Phone", "অভিভাবক", "কোর্স", "WhatsApp", "Remarks"))
        assertEquals(0, m[ImportField.NAME])
        assertEquals(1, m[ImportField.PHONE])
        assertEquals(2, m[ImportField.GUARDIAN_PHONE])
        assertEquals(3, m[ImportField.GUARDIAN_NAME])
        assertEquals(4, m[ImportField.COURSE])
        assertEquals(5, m[ImportField.WHATSAPP_NUMBER])
        assertEquals(6, m[ImportField.NOTES])
    }
}
