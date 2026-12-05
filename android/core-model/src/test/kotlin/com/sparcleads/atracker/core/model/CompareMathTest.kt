package com.sparcleads.atracker.core.model

import java.time.LocalDate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CompareMathTest {
    private val today = LocalDate.of(2026, 3, 20) // a Friday

    @Test
    fun presets() {
        assertEquals(LocalDate.of(2026, 3, 14) to today, CompareMath.period("thisweek", today))
        assertEquals(LocalDate.of(2026, 3, 7) to LocalDate.of(2026, 3, 13), CompareMath.period("lastweek", today))
        assertEquals(LocalDate.of(2026, 2, 1) to LocalDate.of(2026, 2, 28), CompareMath.period("lastmonth", today))
        assertEquals(LocalDate.of(2026, 1, 1) to today, CompareMath.period("thisquarter", today))
        assertEquals(LocalDate.of(2025, 10, 1) to LocalDate.of(2025, 12, 31), CompareMath.period("lastquarter", today))
        assertEquals(LocalDate.of(2026, 3, 14) to today, CompareMath.period("last7", today))
    }

    @Test
    fun previousEquivalent() {
        // 1–20 March: the 20 days before
        val (b0, b1) = CompareMath.periodB("previous", LocalDate.of(2026, 3, 1), today, today)
        assertEquals(LocalDate.of(2026, 2, 9), b0)
        assertEquals(LocalDate.of(2026, 2, 28), b1)
        assertEquals(
            LocalDate.of(2025, 3, 1) to LocalDate.of(2025, 3, 20),
            CompareMath.periodB("sameyear", LocalDate.of(2026, 3, 1), today, today)
        )
    }

    @Test
    fun changes() {
        assertEquals(50, CompareMath.pct(15.0, 10.0))
        assertNull(CompareMath.pct(5.0, 0.0))
        assertEquals(true, CompareMath.better(4.0, 9.0, lowerIsBetter = true))
        assertEquals("↑3", CompareMath.rankMove(1, 4))
        assertEquals("↓1", CompareMath.rankMove(3, 2))
        assertEquals(2.5, CompareMath.per(5.0, 2)!!, 0.0)
        assertEquals("5m", CompareMath.show("talk_sec", 300.0))
        assertEquals("1.5", CompareMath.show("calls_per_admission", 1.5))
        val p = ComparePeriod(days = 10, workDays = 8)
        assertEquals(2.0, CompareMath.scaled("calls", 20.0, "day", p)!!, 0.0)
        assertEquals(2.5, CompareMath.scaled("calls", 20.0, "work", p)!!, 0.0)
        assertEquals(90.0, CompareMath.scaled("avg_call_sec", 90.0, "day", p)!!, 0.0)
    }

    @Test
    fun savedConfigKeepsRelativePeriods() {
        val cfg = CompareConfig(
            people = listOf("u1"),
            names = mapOf("u1" to "Kamal"),
            groups = listOf(CompareGroup("All", "all")),
            periodA = "lastmonth",
            periodB = "previous",
            metrics = listOf("calls")
        )
        assertEquals(cfg, CompareConfig.fromJson(cfg.toJson()))
        val req = cfg.request(today)
        assertEquals("\"2026-02-01\"", req["a"]!!.toString().substringAfter("\"from\":").substringBefore(","))
    }

    @Test
    fun teamsAndFiltersAreSaved() {
        val cfg = CompareConfig(
            groups = listOf(CompareGroup("North", "team", teamId = "t1")),
            teamHistory = "current",
            courseIds = listOf("c1"),
            branchIds = listOf("b1")
        )
        assertEquals(cfg, CompareConfig.fromJson(cfg.toJson()))
        assertEquals(2, cfg.filterCount)
        val req = cfg.request(LocalDate.of(2026, 3, 15))
        assertEquals("\"current\"", req["team_history"].toString())
        assertEquals("{\"course_ids\":[\"c1\"],\"branch_ids\":[\"b1\"]}", req["filters"].toString())
    }
}
