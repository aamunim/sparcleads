package com.sparcleads.atracker.core.model

import java.time.LocalDate
import org.junit.Assert.assertEquals
import org.junit.Test

class ChangePeriodTest {
    private val wed = LocalDate.of(2026, 12, 2)

    @Test
    fun weekStartsOnSaturday() {
        assertEquals(LocalDate.of(2026, 11, 28) to wed, ChangePeriod.THIS_WEEK.range(wed))
        val sat = LocalDate.of(2026, 11, 28)
        assertEquals(sat to sat, ChangePeriod.THIS_WEEK.range(sat))
    }

    @Test
    fun otherPeriods() {
        assertEquals(wed to wed, ChangePeriod.TODAY.range(wed))
        assertEquals(wed.minusDays(1) to wed.minusDays(1), ChangePeriod.YESTERDAY.range(wed))
        assertEquals(LocalDate.of(2026, 12, 1) to wed, ChangePeriod.THIS_MONTH.range(wed))
    }

    @Test
    fun unknownKindIsOther() {
        assertEquals(ChangeKind.OTHER, ChangeKind.of("nope"))
        assertEquals(ChangeKind.NEXT_CALL, ChangeKind.of("next_call"))
    }
}
