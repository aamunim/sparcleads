package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/** One type's number pattern (`number_patterns_list`, §3.15). */
@Serializable
data class NumberPattern(
    @SerialName("doc_type") val docType: String,
    val id: String? = null,
    val custom: Boolean = false,
    val pattern: String,
    /** never, year, course, year_course */
    val scope: String = "year",
    @SerialName("start_value") val startValue: Long = 1,
    /** [[from, to], …] */
    val reserved: List<List<Long>> = emptyList(),
    val next: List<String>? = null
)

@Serializable
data class NumberPatterns(@SerialName("can_edit") val canEdit: Boolean = false, val rows: List<NumberPattern> = emptyList())

@Serializable
data class NumberPreview(val next: List<String> = emptyList(), val problem: String? = null)

/** One block of a document: header, text, table, qr, signature, footer or spacer. */
@Serializable
data class DocBlock(
    val type: String,
    val text: String? = null,
    /** payments, fees, totals */
    val table: String? = null,
    /** start, center, end */
    val align: String? = null,
    /** title, body, small */
    val size: String? = null,
    val bold: Boolean? = null
)

/** A document layout (`document_templates`, §3.16); version 0 is the built-in one. */
@Serializable
data class DocTemplate(
    @SerialName("doc_type") val docType: String = "",
    val language: String = "bn",
    /** A4, A5, 80mm */
    val page: String = "A5",
    val copies: Int = 1,
    val blocks: List<DocBlock> = emptyList(),
    val version: Int = 0,
    @SerialName("published_at") val publishedAt: String? = null,
    val custom: Boolean = false
)

@Serializable
data class DocTemplates(
    @SerialName("can_edit") val canEdit: Boolean = false,
    val variables: List<String> = emptyList(),
    val rows: List<DocTemplate> = emptyList()
)

/** What `document_issue` gives: the number and verify token, the layout, the values and the tables. */
@Serializable
data class IssuedDocument(
    val id: String,
    @SerialName("doc_type") val docType: String,
    val number: String,
    /** valid or void */
    val status: String = "valid",
    @SerialName("issued_at") val issuedAt: String,
    @SerialName("verify_token") val verifyToken: String,
    val template: DocTemplate,
    val values: JsonObject = JsonObject(emptyMap()),
    val tables: JsonObject = JsonObject(emptyMap()),
    @SerialName("logo_path") val logoPath: String? = null
)

@Serializable
data class LeadDocument(
    val id: String,
    @SerialName("doc_type") val docType: String,
    val number: String,
    val status: String = "valid",
    @SerialName("issued_at") val issuedAt: String,
    @SerialName("payment_id") val paymentId: String? = null,
    @SerialName("test_id") val testId: String? = null,
    @SerialName("issued_by") val issuedBy: String? = null
)

@Serializable
data class LeadDocuments(@SerialName("can_void") val canVoid: Boolean = false, val rows: List<LeadDocument> = emptyList())

/** Filling a document's text: variables, money and amounts in words (English and Bangla). */
object DocumentText {
    private val VAR = Regex("""\{([a-z_]+)\}""")

    /** Replaces each `{name}` with its value; unknown names become empty. Numbers are shown as money. */
    fun fill(text: String, values: Map<String, String>): String = VAR.replace(text) { m -> values[m.groupValues[1]] ?: "" }

    /** The values as text: numbers with lakh grouping and no ".00". */
    fun values(json: JsonObject): Map<String, String> = json.mapValues { (_, v) -> text(v) }

    fun text(v: JsonElement?): String = when (v) {
        null, is JsonNull -> ""
        is JsonPrimitive -> if (v.isString) v.content else v.contentOrNull?.toDoubleOrNull()?.let { money(it) } ?: v.content
        is JsonArray, is JsonObject -> v.toString()
    }

    /** 1050000.5 → "10,50,000.50"; whole numbers have no decimals. */
    fun money(v: Double): String {
        val neg = v < 0
        val cents = Math.round(kotlin.math.abs(v) * 100)
        val whole = (cents / 100).toString()
        val grouped = if (whole.length <= 3) {
            whole
        } else {
            val head = whole.dropLast(3)
            head.reversed().chunked(2).joinToString(",").reversed() + "," + whole.takeLast(3)
        }
        val frac = cents % 100
        return (if (neg) "-" else "") + grouped + if (frac == 0L) "" else "." + frac.toString().padStart(2, '0')
    }

    private val ones = listOf(
        "", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
        "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"
    )
    private val tens = listOf("", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety")

    private fun en99(n: Int): String = if (n < 20) ones[n] else tens[n / 10] + if (n % 10 > 0) "-" + ones[n % 10] else ""

    private fun en999(n: Int): String = listOfNotNull(
        (n / 100).takeIf { it > 0 }?.let { ones[it] + " hundred" },
        (n % 100).takeIf { it > 0 }?.let { en99(it) }
    ).joinToString(" ")

    /** 10500 → "Ten thousand five hundred taka only" (lakh and crore, as on Bangladeshi receipts). */
    fun wordsEn(amount: Double): String {
        var n = Math.round(kotlin.math.abs(amount) * 100) / 100
        if (n == 0L) return "Zero taka only"
        val parts = mutableListOf<String>()
        val crore = n / 10_000_000
        n %= 10_000_000
        if (crore >
            0
        ) {
            parts +=
                (if (crore > 99) wordsEn(crore.toDouble()).removeSuffix(" taka only").lowercase() else en99(crore.toInt())) + " crore"
        }
        val lakh = (n / 100_000).toInt()
        n %= 100_000
        if (lakh > 0) parts += en99(lakh) + " lakh"
        val thousand = (n / 1000).toInt()
        n %= 1000
        if (thousand > 0) parts += en99(thousand) + " thousand"
        if (n > 0) parts += en999(n.toInt())
        return parts.joinToString(" ").replaceFirstChar { it.uppercase() } + " taka only"
    }

    private val bn = (
        "শূন্য এক দুই তিন চার পাঁচ ছয় সাত আট নয় দশ এগারো বারো তেরো চৌদ্দ পনেরো ষোলো সতেরো আঠারো উনিশ বিশ " +
            "একুশ বাইশ তেইশ চব্বিশ পঁচিশ ছাব্বিশ সাতাশ আটাশ উনত্রিশ ত্রিশ একত্রিশ বত্রিশ তেত্রিশ চৌত্রিশ পঁয়ত্রিশ ছত্রিশ " +
            "সাঁইত্রিশ আটত্রিশ উনচল্লিশ চল্লিশ একচল্লিশ বিয়াল্লিশ তেতাল্লিশ চুয়াল্লিশ পঁয়তাল্লিশ ছেচল্লিশ সাতচল্লিশ আটচল্লিশ " +
            "উনপঞ্চাশ পঞ্চাশ একান্ন বাহান্ন তিপ্পান্ন চুয়ান্ন পঞ্চান্ন ছাপ্পান্ন সাতান্ন আটান্ন উনষাট ষাট একষট্টি বাষট্টি তেষট্টি " +
            "চৌষট্টি পঁয়ষট্টি ছেষট্টি সাতষট্টি আটষট্টি উনসত্তর সত্তর একাত্তর বাহাত্তর তিয়াত্তর চুয়াত্তর পঁচাত্তর ছিয়াত্তর " +
            "সাতাত্তর আটাত্তর উনআশি আশি একাশি বিরাশি তিরাশি চুরাশি পঁচাশি ছিয়াশি সাতাশি আটাশি উননব্বই নব্বই একানব্বই " +
            "বিরানব্বই তিরানব্বই চুরানব্বই পঁচানব্বই ছিয়ানব্বই সাতানব্বই আটানব্বই নিরানব্বই"
        ).split(" ")

    /** 10500 → "দশ হাজার পাঁচ শত টাকা মাত্র". */
    fun wordsBn(amount: Double): String {
        var n = Math.round(kotlin.math.abs(amount) * 100) / 100
        if (n == 0L) return "শূন্য টাকা মাত্র"
        val parts = mutableListOf<String>()
        val crore = n / 10_000_000
        n %= 10_000_000
        if (crore > 0) parts += (if (crore > 99) wordsBn(crore.toDouble()).removeSuffix(" টাকা মাত্র") else bn[crore.toInt()]) + " কোটি"
        val lakh = (n / 100_000).toInt()
        n %= 100_000
        if (lakh > 0) parts += bn[lakh] + " লক্ষ"
        val thousand = (n / 1000).toInt()
        n %= 1000
        if (thousand > 0) parts += bn[thousand] + " হাজার"
        val hundred = (n / 100).toInt()
        n %= 100
        if (hundred > 0) parts += bn[hundred] + " শত"
        if (n > 0) parts += bn[n.toInt()]
        return parts.joinToString(" ") + " টাকা মাত্র"
    }

    /** The values a document shows: the server's, plus the amount in words and the verify link. */
    fun documentValues(doc: IssuedDocument, verifyBase: String?): Map<String, String> {
        val v = values(doc.values).toMutableMap()
        val amount = (doc.values["amount"] as? JsonPrimitive)?.contentOrNull?.toDoubleOrNull() ?: 0.0
        v["amount_in_words_en"] = wordsEn(amount)
        v["amount_in_words_bn"] = wordsBn(amount)
        v["qr_verify"] = verifyBase?.let { it + doc.verifyToken } ?: ""
        return v
    }
}
