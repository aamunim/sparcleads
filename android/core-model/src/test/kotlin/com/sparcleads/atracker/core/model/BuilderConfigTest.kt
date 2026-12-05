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
            courseIds = listOf("c1"),
            stageIds = listOf("s1")
        )
        assertEquals(c, BuilderConfig.fromJson(c.toJson()))
    }

    @Test
    fun requestCarriesDatesAndFilters() {
        val r = BuilderConfig(branchIds = listOf("b1")).request("2026-12-01", "2026-12-05")
        assertEquals("2026-12-01", r["from"]!!.jsonPrimitive.content)
        assertEquals(1, ((r["filters"] as kotlinx.serialization.json.JsonObject)["branch_ids"] as JsonArray).size)
    }
}
