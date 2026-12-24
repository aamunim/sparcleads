package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WaOpensTest {
    private val open = WaOpen("wa-abc12345", "l1", "Rahim", "lead_page", withText = true, openedAt = 1_000_000L)

    @Test
    fun returnRules() {
        assertEquals(WaReturn.Wait, WaRules.onReturn(open, 1_100_000L, askAfter = true))
        val left = open.copy(leftAt = 1_001_000L)
        assertEquals(WaReturn.Ask(left, 20), WaRules.onReturn(left, 1_021_000L, askAfter = true))
        assertEquals(WaReturn.Unknown(left, 20), WaRules.onReturn(left, 1_021_000L, askAfter = false))
        // away longer than 30 minutes: not asked any more
        assertTrue(WaRules.onReturn(left, 1_001_000L + 31 * 60_000L, askAfter = true) is WaReturn.Unknown)
        // the app stayed for 3 minutes after the open: WhatsApp never came up
        assertEquals(WaReturn.Forget, WaRules.onReturn(open.copy(leftAt = 1_000_000L + 3 * 60_000L), 1_300_000L, askAfter = true))
    }

    @Test
    fun doubleTapAndQueue() {
        assertTrue(WaRules.isRepeat(open, "l1", 1_003_000L))
        assertFalse(WaRules.isRepeat(open, "l1", 1_005_000L))
        assertFalse(WaRules.isRepeat(open, "l2", 1_001_000L))
        assertFalse(WaRules.isRepeat(null, "l1", 1_001_000L))
        val other = open.copy(clientId = "wa-other123")
        val q = WaRules.enqueue(listOf(WaOp("open", open), WaOp("result", open, "sent")), WaOp("open", other), max = 2)
        assertEquals(listOf(WaOp("open", other)), q)
        val id = WaRules.clientId(1_700_000_000_000L, -5L)
        assertTrue(Regex("^[A-Za-z0-9_-]{8,64}$").matches(id))
    }

    @Test
    fun activityKind() {
        val j = ActivityFilter("wa_open", outcome = "sent", whenSel = "7d").toJson()
        assertEquals(JsonPrimitive("sent"), j["outcome"])
        assertEquals(null, ActivityFilter("wa_open", outcome = "connected").toJson()["outcome"])
        val back = ActivityFilter.from(
            buildJsonObject {
                put("kind", JsonPrimitive("wa_open"))
                put("outcome", JsonPrimitive("replied"))
            }
        )
        assertEquals("replied", back?.outcome)
    }

    @Test fun countsInPercent() {
        val x = WaCounts(opens = 7, sent = 3, called = 1, estimated = 1, unknown = 2, replied = 2)
        assertEquals(57, x.donePct)
        assertEquals(40, x.replyPct)
        assertEquals(0, WaCounts().donePct)
        assertEquals(null, WaCounts(opens = 2, unknown = 2).replyPct)
    }

    @Test fun oneTableToShare() {
        val report = WaOpensReport(
            total = WaCounts(opens = 5, sent = 2),
            people = listOf(WaCounts("u", "Karim", opens = 5, sent = 2)),
            days = listOf(WaCounts("2026-12-24", opens = 5, sent = 2)),
            sources = listOf(WaCounts("board", opens = 5, sent = 2))
        )
        val rows = report.table(listOf("Total", "Person", "Day", "From", "Template")) { if (it == "board") "Board" else it }
        assertEquals(
            listOf(
                listOf("Total", "", 5, 2),
                listOf("Person", "Karim", 5, 2),
                listOf("Day", "2026-12-24", 5, 2),
                listOf("From", "Board", 5, 2)
            ),
            rows.map { it.take(4) }
        )
        assertEquals(setOf(8), rows.map { it.size }.toSet())
    }
}
