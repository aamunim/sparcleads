package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** CSV reading and writing for import and export (§2.13). UTF-8, with or without a BOM. */
object Csv {
    private const val BOM = '\uFEFF'

    /** Rows of cells. Quotes, doubled quotes, commas / semicolons / tabs and CRLF are handled. */
    fun parse(text: String): List<List<String>> {
        val body = text.removePrefix(BOM.toString())
        val sep = separatorOf(body)
        val rows = mutableListOf<List<String>>()
        var row = mutableListOf<String>()
        val cell = StringBuilder()
        var quoted = false
        var i = 0
        while (i < body.length) {
            val c = body[i]
            when {
                quoted && c == '"' && i + 1 < body.length && body[i + 1] == '"' -> {
                    cell.append('"')
                    i++
                }
                c == '"' && (quoted || cell.isEmpty()) -> quoted = !quoted
                !quoted && c == sep -> {
                    row.add(cell.toString())
                    cell.clear()
                }
                !quoted && (c == '\n' || c == '\r') -> {
                    if (c == '\r' && i + 1 < body.length && body[i + 1] == '\n') i++
                    row.add(cell.toString())
                    cell.clear()
                    rows.add(row)
                    row = mutableListOf()
                }
                else -> cell.append(c)
            }
            i++
        }
        if (cell.isNotEmpty() || row.isNotEmpty()) {
            row.add(cell.toString())
            rows.add(row)
        }
        return rows.filter { r -> r.any { it.isNotBlank() } }
    }

    /** The separator used in the first line: comma, semicolon (European Excel) or tab. */
    private fun separatorOf(text: String): Char {
        val first = text.lineSequence().firstOrNull().orEmpty()
        return listOf(',', ';', '\t').maxByOrNull { s -> first.count { it == s } } ?: ','
    }

    /** A CSV file with a BOM, so Excel opens Bangla text correctly; every cell is quoted when needed. */
    fun write(header: List<String>, rows: List<List<String?>>): String = buildString {
        append(BOM)
        (listOf(header) + rows).forEach { r ->
            append(r.joinToString(",") { cell(it.orEmpty()) })
            append("\r\n")
        }
    }

    private fun cell(v: String): String {
        // a leading = + - @ would run as a formula in Excel (CSV injection)
        val safe = if (v.isNotEmpty() && v[0] in "=+-@" && !v.matches(Regex("^[+-]?\\d+$"))) "'$v" else v
        return if (safe.any { it == ',' || it == '"' || it == '\n' || it == '\r' } || safe.startsWith("0")) {
            "\"" + safe.replace("\"", "\"\"") + "\""
        } else {
            safe
        }
    }
}

/** The fields of a lead import and the header words that point to them (English and Bangla). */
enum class ImportField(val key: String, val aliases: List<String>, val required: Boolean = false) {
    NAME("name", listOf("name", "full name", "student name", "student", "নাম", "শিক্ষার্থীর নাম"), required = true),
    GUARDIAN_PHONE(
        "guardian_phone",
        listOf("guardian phone", "guardian mobile", "father phone", "parent phone", "অভিভাবকের ফোন", "অভিভাবকের মোবাইল")
    ),
    GUARDIAN_NAME(
        "guardian_name",
        listOf("guardian", "guardian name", "father", "father name", "parent", "অভিভাবক", "অভিভাবকের নাম", "বাবার নাম")
    ),
    GUARDIAN_RELATION("guardian_relation", listOf("relation", "guardian relation", "সম্পর্ক")),
    WHATSAPP_USERNAME("whatsapp_username", listOf("whatsapp username", "wa username", "username")),
    WHATSAPP_NUMBER("whatsapp_number", listOf("whatsapp", "whatsapp number", "wa", "wa number", "হোয়াটসঅ্যাপ")),
    ALT_PHONE("alt_phone", listOf("alt phone", "alternative phone", "other phone", "phone 2", "mobile 2", "বিকল্প ফোন")),
    PHONE("phone", listOf("phone", "mobile", "phone number", "mobile number", "contact", "cell", "ফোন", "মোবাইল", "মোবাইল নম্বর")),
    EMAIL("email", listOf("email", "e-mail", "mail", "ইমেইল")),
    AREA("area", listOf("area", "address", "location", "district", "upazila", "এলাকা", "ঠিকানা")),
    SOURCE("source", listOf("source", "lead source", "উৎস")),
    COURSE("course", listOf("course", "program", "programme", "subject", "department", "কোর্স", "বিষয়")),
    NOTES("notes", listOf("notes", "note", "remarks", "comment", "comments", "মন্তব্য", "নোট"));

    companion object {
        /**
         * Guesses which column feeds each field (§2.13.1): first exact header words, then a header that
         * contains a word; more specific fields first (Guardian phone before Phone); a column is used once.
         */
        fun guess(headers: List<String>): Map<ImportField, Int> {
            val norm = headers.map { it.trim().lowercase().replace(Regex("[_*:]+"), " ").replace(Regex("\\s+"), " ").trim() }
            val out = linkedMapOf<ImportField, Int>()
            for (pass in 0..1) {
                for (f in entries) {
                    if (f in out) continue
                    val idx = norm.indices.firstOrNull { i ->
                        i !in out.values && f.aliases.any { a -> if (pass == 0) norm[i] == a else norm[i].contains(a) }
                    }
                    if (idx != null) out[f] = idx
                }
            }
            return out
        }
    }
}

/** A row that could not be imported. */
@Serializable
data class ImportError(val row: Int, val reason: String)

/** `import_leads` result for one chunk. */
@Serializable
data class ImportChunk(
    @SerialName("batch_id") val batchId: String,
    val created: Int = 0,
    val updated: Int = 0,
    val skipped: Int = 0,
    val errors: List<ImportError> = emptyList()
)

/** A row of `import_history`. */
@Serializable
data class ImportBatch(
    val id: String,
    @SerialName("file_name") val fileName: String,
    @SerialName("created_at") val createdAt: String? = null,
    val created: Int = 0,
    val updated: Int = 0,
    val skipped: Int = 0,
    val errors: Int = 0,
    @SerialName("undone_at") val undoneAt: String? = null,
    val removed: Int? = null,
    val kept: Int? = null,
    val by: String? = null,
    @SerialName("can_undo") val canUndo: Boolean = false
)

@Serializable
data class UndoResult(val removed: Int = 0, val kept: Int = 0)
