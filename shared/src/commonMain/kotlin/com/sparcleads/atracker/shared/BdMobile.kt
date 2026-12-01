package com.sparcleads.atracker.shared

/**
 * The Bangladesh mobile rule (spec §2.3). Mirrors `public.bd_mobile` / `public.bd_mobiles` in
 * the database; both run `bd_mobile_vectors.json` in CI.
 */
object BdMobile {
    private val VALID = Regex("^01[3-9][0-9]{8}$")
    private val COUNTRY = Regex("^8800?1[3-9][0-9]{8}$")
    private val NATIONAL = Regex("^1[3-9][0-9]{8}$")
    private val SEPARATORS = Regex("[,/;|\\n]|\\s+or\\s+|\\s+বা\\s+", RegexOption.IGNORE_CASE)
    private val NON_DIGIT = Regex("[^0-9]")
    private val FAKE = Regex("^0130000[0-9]{4}$")
    private const val BANGLA_DIGITS = "০১২৩৪৫৬৭৮৯"

    /** The first mobile in [text], as `01XXXXXXXXX`, or null. */
    fun normalize(text: String?): String? {
        if (text == null) return null
        if (VALID.matches(text)) return text
        return all(text).firstOrNull()
    }

    /** Every mobile in [text], in order. */
    fun all(text: String?): List<String> {
        if (text.isNullOrBlank()) return emptyList()
        val ascii = toAsciiDigits(text)
        val found = ascii.split(SEPARATORS).flatMap { part(it) }
        return found.ifEmpty { part(ascii) }
    }

    /** Seed, demo and practice numbers (decisions D17): valid, but never sent to. */
    fun isFake(mobile: String?): Boolean = mobile != null && FAKE.matches(mobile)

    fun toAsciiDigits(text: String): String = buildString(text.length) {
        for (c in text) {
            val i = BANGLA_DIGITS.indexOf(c)
            append(if (i >= 0) '0' + i else c)
        }
    }

    private fun part(text: String): List<String> {
        var d = NON_DIGIT.replace(text, "")
        if (d.startsWith("00")) d = d.substring(2)
        if (d.length == 22 && d.startsWith("01") && d.substring(11, 13) == "01") {
            val a = one(d.substring(0, 11))
            val b = one(d.substring(11))
            if (a != null && b != null) return listOf(a, b)
        } else if (d.length == 26 && d.startsWith("8801") && d.substring(13, 17) == "8801") {
            val a = one(d.substring(0, 13))
            val b = one(d.substring(13))
            if (a != null && b != null) return listOf(a, b)
        }
        return listOfNotNull(one(d))
    }

    private fun one(digits: String): String? {
        val d = when {
            COUNTRY.matches(digits) -> "0" + digits.takeLast(10)
            NATIONAL.matches(digits) -> "0$digits"
            else -> digits
        }
        return d.takeIf { VALID.matches(it) }
    }
}
