package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class EventMeasureTest {
    private val a =
        EventCompareRow("a", "A", "", total = 100, new = 80, admitted = 8, cost = 8000.0, costPerLead = 80.0, costPerAdmission = 1000.0)
    private val b =
        EventCompareRow("b", "B", "", total = 40, new = 40, admitted = 10, cost = 1000.0, costPerLead = 25.0, costPerAdmission = 100.0)
    private val free = EventCompareRow("c", "C", "", total = 60, new = 0, costPerLead = 0.0)

    private fun order(m: EventMeasure) = m.sort(listOf(a, b, free)).joinToString("") { it.id }

    @Test
    fun theBestEventComesFirst() {
        assertEquals("acb", order(EventMeasure.LEADS))
        assertEquals("bac", order(EventMeasure.ADMITTED))
        assertEquals("bac", order(EventMeasure.RATE))
        assertEquals("bac", order(EventMeasure.COST_PER_LEAD))
    }

    @Test
    fun anEventWithoutCostHasNoCostPerLead() {
        assertNull(EventMeasure.COST_PER_LEAD.of(free))
        assertNull(EventMeasure.RATE.of(free))
        assertEquals(10.0, EventMeasure.RATE.of(a)!!, 0.001)
    }
}
