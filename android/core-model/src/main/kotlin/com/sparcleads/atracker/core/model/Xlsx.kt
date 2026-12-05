package com.sparcleads.atracker.core.model

import java.io.ByteArrayOutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/**
 * A plain Excel workbook (.xlsx, Office Open XML) without a library: one or more sheets of rows, the first row of
 * each in bold and frozen, numbers as numbers and everything else as text (inline strings, so Bangla stays as is).
 */
object Xlsx {
    class Sheet(val name: String, val rows: List<List<Any?>>)

    fun write(sheets: List<Sheet>): ByteArray {
        require(sheets.isNotEmpty())
        val out = ByteArrayOutputStream()
        ZipOutputStream(out).use { z ->
            fun put(path: String, body: String) {
                z.putNextEntry(ZipEntry(path))
                z.write(body.toByteArray(Charsets.UTF_8))
                z.closeEntry()
            }
            val names = uniqueNames(sheets.map { it.name })
            put(
                "[Content_Types].xml",
                XML + "<Types xmlns=\"$TYPES\">" +
                    "<Default Extension=\"rels\" ContentType=\"$RELS_CT\"/>" +
                    "<Default Extension=\"xml\" ContentType=\"application/xml\"/>" +
                    "<Override PartName=\"/xl/workbook.xml\" ContentType=\"${CT}sheet.main+xml\"/>" +
                    "<Override PartName=\"/xl/styles.xml\" ContentType=\"${CT}styles+xml\"/>" +
                    sheets.indices.joinToString("") {
                        "<Override PartName=\"/xl/worksheets/sheet${it + 1}.xml\" " +
                            "ContentType=\"${CT}worksheet+xml\"/>"
                    } + "</Types>"
            )
            put(
                "_rels/.rels",
                XML + "<Relationships xmlns=\"$PREL\">" +
                    "<Relationship Id=\"rId1\" Type=\"$OREL/officeDocument\" " +
                    "Target=\"xl/workbook.xml\"/></Relationships>"
            )
            put(
                "xl/workbook.xml",
                XML + "<workbook xmlns=\"$MAIN\" " +
                    "xmlns:r=\"$OREL\"><sheets>" +
                    names.mapIndexed { i, n -> "<sheet name=\"${esc(n)}\" sheetId=\"${i + 1}\" r:id=\"rId${i + 1}\"/>" }.joinToString("") +
                    "</sheets></workbook>"
            )
            put(
                "xl/_rels/workbook.xml.rels",
                XML + "<Relationships xmlns=\"$PREL\">" +
                    sheets.indices.joinToString("") {
                        "<Relationship Id=\"rId${it + 1}\" Type=\"$OREL/worksheet\" " +
                            "Target=\"worksheets/sheet${it + 1}.xml\"/>"
                    } +
                    "<Relationship Id=\"rId${sheets.size + 1}\" Type=\"$OREL/styles\" " +
                    "Target=\"styles.xml\"/></Relationships>"
            )
            put(
                "xl/styles.xml",
                XML + "<styleSheet xmlns=\"$MAIN\">" +
                    "<fonts count=\"2\"><font><sz val=\"11\"/><name val=\"Calibri\"/></font>" +
                    "<font><b/><sz val=\"11\"/><name val=\"Calibri\"/></font></fonts>" +
                    "<fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill>" +
                    "<fill><patternFill patternType=\"gray125\"/></fill></fills>" +
                    "<borders count=\"1\"><border><left/><right/><top/><bottom/><diagonal/></border></borders>" +
                    "<cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs>" +
                    "<cellXfs count=\"2\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/>" +
                    "<xf numFmtId=\"0\" fontId=\"1\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyFont=\"1\"/></cellXfs>" +
                    "</styleSheet>"
            )
            sheets.forEachIndexed { i, s -> put("xl/worksheets/sheet${i + 1}.xml", sheetXml(s.rows)) }
        }
        return out.toByteArray()
    }

    private const val CT = "application/vnd.openxmlformats-officedocument.spreadsheetml."
    private const val OREL = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    private const val PREL = "http://schemas.openxmlformats.org/package/2006/relationships"
    private const val MAIN = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private const val TYPES = "http://schemas.openxmlformats.org/package/2006/content-types"
    private const val RELS_CT = "application/vnd.openxmlformats-package.relationships+xml"
    private const val XML = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"

    private fun sheetXml(rows: List<List<Any?>>): String {
        val sb = StringBuilder(XML)
        sb.append("<worksheet xmlns=\"$MAIN\">")
        if (rows.isNotEmpty()) {
            sb.append(
                "<sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/>"
            )
            sb.append("</sheetView></sheetViews>")
        }
        sb.append("<sheetData>")
        rows.forEachIndexed { r, row ->
            sb.append("<row r=\"").append(r + 1).append("\">")
            row.forEachIndexed { c, v ->
                val ref = column(c) + (r + 1)
                val style = if (r == 0) " s=\"1\"" else ""
                when {
                    v == null -> {}
                    v is Number && v.toDouble().isFinite() ->
                        sb.append("<c r=\"").append(ref).append("\"").append(style).append("><v>").append(number(v)).append("</v></c>")
                    else -> sb.append(
                        "<c r=\""
                    ).append(ref).append("\"").append(style).append(" t=\"inlineStr\"><is><t xml:space=\"preserve\">")
                        .append(esc(v.toString())).append("</t></is></c>")
                }
            }
            sb.append("</row>")
        }
        sb.append("</sheetData></worksheet>")
        return sb.toString()
    }

    private fun number(v: Number): String {
        val d = v.toDouble()
        return if (d == Math.floor(d) && kotlin.math.abs(d) < 1e15) d.toLong().toString() else d.toString()
    }

    /** 0 → A, 25 → Z, 26 → AA. */
    fun column(i: Int): String {
        var n = i + 1
        val sb = StringBuilder()
        while (n > 0) {
            val m = (n - 1) % 26
            sb.insert(0, ('A' + m))
            n = (n - 1) / 26
        }
        return sb.toString()
    }

    /** Sheet names: no []:*?/\, at most 31 characters, unique. */
    private fun uniqueNames(names: List<String>): List<String> {
        val seen = mutableSetOf<String>()
        return names.mapIndexed { i, raw ->
            val base = raw.replace(Regex("[\\[\\]:*?/\\\\]"), " ").trim().take(31).ifBlank { "Sheet${i + 1}" }
            var n = base
            var k = 2
            while (!seen.add(n.lowercase())) n = base.take(28) + " " + k++
            n
        }
    }

    // Characters XML 1.0 does not allow are dropped.
    private fun esc(s: String): String = buildString(s.length) {
        s.forEach { ch ->
            when {
                ch == '&' -> append("&amp;")
                ch == '<' -> append("&lt;")
                ch == '>' -> append("&gt;")
                ch == '"' -> append("&quot;")
                ch.code < 0x20 && ch != '\t' && ch != '\n' && ch != '\r' -> {}
                else -> append(ch)
            }
        }
    }
}
