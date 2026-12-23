package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class BuilderConfigTest {
    @Test
    fun changingSourceKeepsOnlyWhatFits() {
        val c = BuilderConfig(source = "calls", measure = "sum", groupBy = listOf("detail", "person")).withSource("leads")
        assertEquals("count", c.measure)
        assertEquals(listOf("person"), c.groupBy)
    }

    @Test
    fun savedConfigComesBack() {
        val c = BuilderConfig(
            source = "payments",
            measure = "sum",
            groupBy = listOf("course", "month"),
            period = "year",
            prevYear = true,
            chart = "line",
            courseIds = listOf("c1"),
            stageIds = listOf("s1")
        )
        assertEquals(c, BuilderConfig.fromJson(c.toJson()))
    }

    @Test
    fun scheduledReportNoticeOpensTheReport() {
        val d = kotlinx.serialization.json.buildJsonObject {
            put("route", kotlinx.serialization.json.JsonPrimitive("/builder"))
            put("report_id", kotlinx.serialization.json.JsonPrimitive("r1"))
        }
        assertEquals("builder/r1", NoticeRoute.destination(d))
    }

    @Test
    fun chartsFitTheGrouping() {
        assertEquals(listOf("table", "bar", "line"), BuilderSpec.charts(listOf("month")))
        assertEquals(listOf("table", "heatmap"), BuilderSpec.charts(listOf("weekday", "hour")))
    }

    @Test
    fun requestCarriesDatesAndFilters() {
        val r = BuilderConfig(branchIds = listOf("b1")).request("2026-12-01", "2026-12-05")
        assertEquals("2026-12-01", r["from"]!!.jsonPrimitive.content)
        assertEquals(1, ((r["filters"] as kotlinx.serialization.json.JsonObject)["branch_ids"] as JsonArray).size)
    }

    @Test
    fun ownFieldsFitTheirSources() {
        // lead fields everywhere, student fields with admissions and payments, payment fields with payments (D262)
        assertTrue(BuilderSpec.fieldFits("field:lead.blood_group", "calls"))
        assertFalse(BuilderSpec.fieldFits("field:student.shift", "leads"))
        assertTrue(BuilderSpec.fieldFits("field:student.shift", "admissions"))
        assertFalse(BuilderSpec.fieldFits("field:payment.paid_by", "admissions"))
        assertFalse(BuilderSpec.fieldFits("course", "leads"))
        val cfg = BuilderConfig(source = "payments", measure = "sum", groupBy = listOf("field:payment.paid_by", "field:lead.hostel"))
        assertEquals(listOf("field:lead.hostel"), cfg.withSource("leads").groupBy)
    }

    @Test
    fun ownFieldFiltersRoundTripAndFollowTheSource() {
        // D269: own-field filters are saved, counted, toggled, and dropped when the source no longer fits
        val c = BuilderConfig(source = "admissions")
            .toggleField("field:lead.blood_group", "b_pos")
            .toggleField("field:student.shift", "day")
            .toggleField("field:student.shift", "night")
        assertEquals(3, c.filterCount)
        assertEquals(c, BuilderConfig.fromJson(c.toJson()))
        val fields = (c.request("2026-12-01", "2026-12-05")["filters"] as kotlinx.serialization.json.JsonObject)["fields"]
            as kotlinx.serialization.json.JsonObject
        assertEquals(2, (fields["field:student.shift"] as JsonArray).size)
        assertEquals(mapOf("field:lead.blood_group" to listOf("b_pos")), c.withSource("leads").fieldFilters)
        assertTrue(c.toggleField("field:lead.blood_group", "b_pos").fieldFilters.keys == setOf("field:student.shift"))
    }

    // D296: department groups and filters, offered only where departments are on
    @Test
    fun departmentGroupAndFilter() {
        assertTrue("department" in BuilderSpec.shownDims("leads", departments = true))
        assertFalse("department" in BuilderSpec.shownDims("leads", departments = false))
        val c = BuilderConfig(groupBy = listOf("department"), departmentIds = listOf("d1"))
        val back = BuilderConfig.fromJson(c.toJson())
        assertEquals(listOf("department"), back.groupBy)
        assertEquals(listOf("d1"), back.departmentIds)
        assertEquals(1, back.filterCount)
    }

    // D366: the event filter is saved, counted and kept for every source
    @Test
    fun eventFilter() {
        val c = BuilderConfig(eventIds = listOf("e1", "e2"))
        val back = BuilderConfig.fromJson(c.toJson())
        assertEquals(listOf("e1", "e2"), back.eventIds)
        assertEquals(2, back.filterCount)
        assertEquals(listOf("e1", "e2"), c.withSource("calls").eventIds)
        val sent = c.request("2026-12-01", "2026-12-05")["filters"] as kotlinx.serialization.json.JsonObject
        assertEquals(2, (sent["event_ids"] as JsonArray).size)
    }
}
