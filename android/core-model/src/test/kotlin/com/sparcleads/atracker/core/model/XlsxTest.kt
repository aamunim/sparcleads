package com.sparcleads.atracker.core.model

import java.io.ByteArrayInputStream
import java.util.zip.ZipInputStream
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class XlsxTest {
    private fun entries(bytes: ByteArray): Map<String, String> {
        val out = mutableMapOf<String, String>()
        ZipInputStream(ByteArrayInputStream(bytes)).use { z ->
            while (true) {
                val e = z.nextEntry ?: break
                out[e.name] = z.readBytes().toString(Charsets.UTF_8)
            }
        }
        return out
    }

    @Test
    fun workbookHasItsParts() {
        val files =
            entries(Xlsx.write(listOf(Xlsx.Sheet("Report", listOf(listOf("Name", "Calls"), listOf("রহিম", 12), listOf("A & B", 2.5))))))
        assertTrue(
            files.keys.containsAll(
                listOf("[Content_Types].xml", "_rels/.rels", "xl/workbook.xml", "xl/styles.xml", "xl/worksheets/sheet1.xml")
            )
        )
        val sheet = files.getValue("xl/worksheets/sheet1.xml")
        assertTrue(sheet.contains("<c r=\"B2\"><v>12</v></c>"))
        assertTrue(sheet.contains("<v>2.5</v>"))
        assertTrue(sheet.contains("রহিম"))
        assertTrue(sheet.contains("A &amp; B"))
        assertTrue(sheet.contains("<c r=\"A1\" s=\"1\" t=\"inlineStr\">"))
    }

    @Test
    fun sheetNamesAreCleanAndUnique() {
        val wb = entries(Xlsx.write(listOf(Xlsx.Sheet("a/b", emptyList()), Xlsx.Sheet("A B", emptyList())))).getValue("xl/workbook.xml")
        assertTrue(wb.contains("name=\"a b\""))
        assertTrue(wb.contains("name=\"A B 2\""))
    }

    @Test
    fun columnLetters() {
        assertEquals("A", Xlsx.column(0))
        assertEquals("Z", Xlsx.column(25))
        assertEquals("AA", Xlsx.column(26))
    }
}
