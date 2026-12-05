package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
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
}
