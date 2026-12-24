package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LeadFiltersTest {
    @Test
    fun roundTripAndCount() {
        val f = LeadFilters(
            nextCall = "today",
            ratings = listOf("hot", "none"),
            stageIds = listOf("s1"),
            assignedTo = listOf("none"),
            lastContacted = "no_7d",
            contactBy = "wa_only"
        )
        assertEquals(6, f.count)
        assertEquals(f, LeadFilters.from(f.toJson()))
        assertEquals(5, f.without("rating").count)
        assertTrue(LeadFilters().isEmpty)
    }

    @Test
    fun unknownValuesAreDroppedRangesKept() {
        val f = LeadFilters.from(
            Json.parseToJsonElement(
                """{"next_call": "someday", "ratings": ["hot", "boiling"], "added": {"from": "2026-01-01", "to": "2026-01-31"}, "sort": "name"}"""
            ).jsonObject
        )
        assertEquals(LeadFilters(ratings = listOf("hot"), added = "2026-01-01..2026-01-31"), f)
    }

    @Test
    fun toggleAddsAndRemoves() {
        assertEquals(listOf("a", "b"), LeadFilters.toggle(listOf("a"), "b"))
        assertEquals(listOf("a"), LeadFilters.toggle(listOf("a", "b"), "b"))
    }

    @Test
    fun moreFiltersRoundTrip() {
        val f =
            LeadFilters(admitted = "this_month", lostReasonIds = listOf("r1"), papers = "missing", visit = "never", batchIds = listOf("b1"))
        assertEquals(5, f.count)
        assertEquals(f, LeadFilters.from(f.toJson()))
    }

    @Test
    fun ownFieldsRoundTrip() {
        val f = LeadFilters(
            fields = mapOf(
                "blood" to OwnPick(values = listOf("a_pos", OwnPick.EMPTY)),
                "gpa" to OwnPick(min = "4.5"),
                "born" to OwnPick(days = "2026-12-01..2026-12-10")
            )
        )
        assertEquals(listOf("own_fields"), f.active())
        assertEquals(
            Json.parseToJsonElement(
                """{"fields": {"blood": ["a_pos", "-"], "gpa": {"min": 4.5}, "born": {"from": "2026-12-01", "to": "2026-12-10"}}}"""
            ),
            f.toJson()
        )
        assertEquals(f, LeadFilters.from(f.toJson()))
        assertEquals(LeadFilters(), f.without("own_fields"))
        // Bangla digits count, half a number is no pick
        assertEquals("{\"min\":5}", OwnPick(min = "৫", max = "-").toJson().toString())
        assertEquals(true, LeadFilters(fields = mapOf("gpa" to OwnPick(max = "."))).isEmpty)
    }

    @Test
    fun activityAndFeeRoundTrip() {
        val f = LeadFilters(
            activity = ActivityFilter("call", outcome = "no_answer", whenSel = "7d", by = "u1", min = 3, not = true),
            fee = "paid"
        )
        assertEquals(listOf("activity", "fee"), f.active())
        assertEquals(f, LeadFilters.from(f.toJson()))
        assertEquals(LeadFilters(), f.without("activity").without("fee"))
    }

    @Test
    fun activityDropsWhatItsKindDoesNotUse() {
        val j = ActivityFilter("note", outcome = "connected", words = " fee ", from = "s1").toJson()
        assertEquals(setOf("kind", "words", "when"), j.keys)
        assertEquals(
            null,
            ActivityFilter.from(
                kotlinx.serialization.json.buildJsonObject {
                    put("kind", kotlinx.serialization.json.JsonPrimitive("bogus"))
                }
            )
        )
        val broken = kotlinx.serialization.json.buildJsonObject {
            put("kind", kotlinx.serialization.json.JsonPrimitive("call"))
            put("when", kotlinx.serialization.json.JsonPrimitive("someday"))
            put("min", kotlinx.serialization.json.JsonPrimitive(500))
        }
        assertEquals(ActivityFilter("call", min = 100), ActivityFilter.from(broken))
    }

    @Test
    fun dayRangesRoundTrip() {
        val f = LeadFilters(added = "2026-12-01..2026-12-10", nextCall = "today", visit = "2026-12-24..2026-12-24")
        val j = f.toJson()
        assertEquals("{\"from\":\"2026-12-01\",\"to\":\"2026-12-10\"}", j["added"].toString())
        assertEquals("\"today\"", j["next_call"].toString())
        assertEquals(f, LeadFilters.from(j))
        val a = ActivityFilter("call", whenSel = ActivityFilter.CUSTOM, fromDay = "2026-12-01", toDay = "2026-12-05")
        assertEquals(a, ActivityFilter.from(a.toJson()))
    }

    @Test
    fun dayRangeRules() {
        val d = java.time.LocalDate.parse("2026-12-10")
        assertEquals("2026-12-01..2026-12-10", DayRange.of(d, java.time.LocalDate.parse("2026-12-01")))
        assertEquals("2026-12-10..2026-12-10", DayRange.of(d))
        assertEquals(null, DayRange.parse("today"))
        fun obj(vararg kv: Pair<String, String>) = kotlinx.serialization.json.JsonObject(
            kv.associate {
                it.first to
                    kotlinx.serialization.json.JsonPrimitive(it.second)
            }
        )
        assertEquals("2026-12-10..2026-12-10", DayRange.from(obj("to" to "2026-12-10")))
        assertEquals(null, DayRange.from(obj("from" to "2026-02-31")))
        // a broken saved range is no filter; custom activity days without days fall back to 30 days
        assertEquals(null, LeadFilters.from(kotlinx.serialization.json.JsonObject(mapOf("added" to obj("from" to "someday")))).added)
        assertEquals("30d", ActivityFilter.from(obj("kind" to "call", "when" to "custom"))?.whenSel)
    }

    @Test
    fun papersBadgeFromStage() {
        val stages = listOf(
            Stage("s1", "new", "New", sortOrder = 1),
            Stage("s2", "partial", "Partial Paper", sortOrder = 2),
            Stage("s3", "ready", "Ready", sortOrder = 3),
            Stage("s9", "not_now", "Not Now", kind = "lost", sortOrder = 9)
        )
        assertEquals(false, papersBadgeShown(stages[0], false, LeadCardsConfig.AUTO, stages))
        assertEquals(true, papersBadgeShown(stages[2], false, LeadCardsConfig.AUTO, stages))
        assertEquals(true, papersBadgeShown(stages[0], false, LeadCardsConfig.ALL, stages))
        assertEquals(false, papersBadgeShown(stages[1], false, "s3", stages))
        assertEquals(false, papersBadgeShown(stages[3], false, LeadCardsConfig.ALL, stages))
        assertEquals(true, papersBadgeShown(stages[3], true, LeadCardsConfig.AUTO, stages))
    }

    @Test fun nextCallCountsMatchTheChips() {
        val n = Json { ignoreUnknownKeys = true }.decodeFromString(
            NextCallCounts.serializer(),
            """{"overdue":4,"today":12,"tomorrow":7,"this_week":20,"later":31,"not_set":3}"""
        )
        assertEquals(4, n.forChip("overdue"))
        assertEquals(12, n.forChip("today"))
        assertEquals(7, n.forChip("tomorrow"))
        assertEquals(39, n.forChip("week"))
        assertEquals(3, n.forChip("not_set"))
        assertEquals(null, n.forChip("later"))
        assertTrue(LeadFilters.NEXT_CALL.all { n.forChip(it) != null })
    }
}
