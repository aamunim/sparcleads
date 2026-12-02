package com.sparcleads.atracker.shared

import com.sparcleads.atracker.shared.Format.DateStyle
import com.sparcleads.atracker.shared.Format.Digits
import com.sparcleads.atracker.shared.Format.Grouping
import com.sparcleads.atracker.shared.Format.MoneySymbol
import kotlin.test.Test
import kotlin.test.assertEquals

class FormatTest {
    @Test
    fun banglaDigitsOnlyChangeDigits() {
        assertEquals("০১৭১১-০০০০০০", Format.digits("01711-000000", Digits.BANGLA))
        assertEquals("01711-000000", Format.digits("01711-000000", Digits.ASCII))
    }

    @Test
    fun grouping() {
        assertEquals("1,00,000", Format.group(100_000, Grouping.LAKH))
        assertEquals("12,34,567", Format.group(1_234_567, Grouping.LAKH))
        assertEquals("1,234,567", Format.group(1_234_567, Grouping.INTERNATIONAL))
        assertEquals("999", Format.group(999, Grouping.LAKH))
        assertEquals("-1,500", Format.group(-1500, Grouping.LAKH))
    }

    @Test
    fun money() {
        assertEquals("৳ 1,500", Format.money(1500, MoneySymbol.TAKA_SIGN, Grouping.LAKH, Digits.ASCII))
        assertEquals("১,৫০০ টাকা", Format.money(1500, MoneySymbol.TAKA_WORD, Grouping.LAKH, Digits.BANGLA))
        assertEquals("Tk 1,50,000", Format.money(150_000, MoneySymbol.TK, Grouping.LAKH, Digits.ASCII))
    }

    @Test
    fun dates() {
        assertEquals("28 Nov 2026", Format.date(2026, 11, 28, DateStyle.SHORT_EN, Digits.ASCII))
        assertEquals("২৮ নভেম্বর ২০২৬", Format.date(2026, 11, 28, DateStyle.LONG_BN, Digits.ASCII))
        assertEquals("০৩/১২/২০২৬", Format.date(2026, 12, 3, DateStyle.NUMERIC, Digits.BANGLA))
        assertEquals("03/12/2026", Format.date(2026, 12, 3, DateStyle.NUMERIC, Digits.ASCII))
    }
}
