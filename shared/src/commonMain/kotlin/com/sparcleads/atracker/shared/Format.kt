package com.sparcleads.atracker.shared

/**
 * Display formats (spec §1.31): Bangla or ASCII digits, money with lakh or international grouping,
 * and the three date styles. Explicit mapping, never the phone's locale data, so every phone and the
 * server agree. Inputs and stored values always stay ASCII.
 */
object Format {
    private const val BANGLA = "০১২৩৪৫৬৭৮৯"
    private val MONTHS_EN = listOf("Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec")
    private val MONTHS_BN = listOf(
        "জানুয়ারি", "ফেব্রুয়ারি", "মার্চ", "এপ্রিল", "মে", "জুন",
        "জুলাই", "আগস্ট", "সেপ্টেম্বর", "অক্টোবর", "নভেম্বর", "ডিসেম্বর"
    )

    enum class Digits { ASCII, BANGLA }

    enum class MoneySymbol { TAKA_SIGN, TAKA_WORD, TK }

    enum class Grouping { LAKH, INTERNATIONAL }

    enum class DateStyle { SHORT_EN, LONG_BN, NUMERIC }

    fun digits(text: String, digits: Digits): String = when (digits) {
        Digits.ASCII -> text
        Digits.BANGLA -> buildString(text.length) {
            for (c in text) append(if (c in '0'..'9') BANGLA[c - '0'] else c)
        }
    }

    /** Groups an integer: lakh style 1,00,000 or international 100,000. */
    fun group(n: Long, grouping: Grouping): String {
        val negative = n < 0
        val s = (if (negative) -n else n).toString()
        val out = if (s.length <= 3) {
            s
        } else {
            val last3 = s.takeLast(3)
            val rest = s.dropLast(3)
            val size = if (grouping == Grouping.LAKH) 2 else 3
            rest.reversed().chunked(size).joinToString(",").reversed() + "," + last3
        }
        return if (negative) "-$out" else out
    }

    fun money(amount: Long, symbol: MoneySymbol, grouping: Grouping, digits: Digits): String {
        val n = digits(group(amount, grouping), digits)
        return when (symbol) {
            MoneySymbol.TAKA_SIGN -> "৳ $n"
            MoneySymbol.TAKA_WORD -> "$n টাকা"
            MoneySymbol.TK -> "Tk $n"
        }
    }

    /** month is 1–12. */
    fun date(year: Int, month: Int, day: Int, style: DateStyle, digits: Digits): String {
        require(month in 1..12 && day in 1..31) { "bad date" }
        val text = when (style) {
            DateStyle.SHORT_EN -> "$day ${MONTHS_EN[month - 1]} $year"
            DateStyle.LONG_BN -> "$day ${MONTHS_BN[month - 1]} $year"
            DateStyle.NUMERIC -> "${day.toString().padStart(2, '0')}/${month.toString().padStart(2, '0')}/$year"
        }
        // the Bangla style always reads in Bangla digits
        return digits(text, if (style == DateStyle.LONG_BN) Digits.BANGLA else digits)
    }
}
