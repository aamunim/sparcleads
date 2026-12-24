package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class VoiceNotesTest {
    private fun sent(id: String, at: String, call: String? = null) = VoiceNote(id, "i/l/$id.m4a", callId = call, durationSec = 65, at = at)
    private fun waiting(id: String, at: String, lead: String = "l") = WaitingVoice(id, lead, "i/l", "note", 5, at)

    @Test
    fun clockAndSpeed() {
        assertEquals("1:05", VoiceNotes.clock(65))
        assertEquals("0:00", VoiceNotes.clock(-1))
        assertEquals(listOf(1.5f, 2f, 1f), listOf(1f, 1.5f, 2f).map(VoiceNotes::nextSpeed))
    }

    @Test
    fun oneRowForARecordingThatJustArrived() {
        val rows = VoiceNotes.rows(
            listOf(sent("a", "2027-03-01T10:00:00+00:00")),
            listOf(
                waiting("a", "2027-03-01T10:00:00Z"),
                waiting("b", "2027-03-01T11:00:00Z"),
                waiting("c", "2027-03-01T12:00:00Z", "other")
            ),
            "l"
        )
        assertEquals(listOf("b", "a"), rows.map { it.id })
        assertTrue(rows[0].waiting)
        assertNull(rows[0].path)
    }

    @Test
    fun timelineKeepsTheCallsRecordingUnderIt() {
        val calls = listOf(
            CallEntry(id = "c2", calledAt = "2027-03-01T12:00:00+00:00", outcome = "connected"),
            CallEntry(id = "c1", calledAt = "2027-03-01T09:00:00+00:00", outcome = "busy")
        )
        val rows = VoiceNotes.rows(
            listOf(
                sent("a", "2027-03-01T12:01:00+00:00", "c2"),
                sent("b", "2027-03-01T10:00:00+00:00"),
                sent("z", "2027-01-01T10:00:00+00:00", "old")
            ),
            emptyList(),
            "l"
        )
        assertEquals(listOf("c2", "b", "c1", "z"), VoiceNotes.timeline(calls, rows).map { it.first?.id ?: it.second?.id })
    }

    @Test
    fun theLineThatIsSaid() {
        val lines = listOf(VoiceSegment(0.4, 1.8, "a"), VoiceSegment(2.0, 2.4, "b"))
        assertEquals(listOf(-1, 0, 0, 1), listOf(0, 400, 1900, 9000).map { VoiceNotes.line(lines, it) })
    }

    @Test
    fun settings() {
        val cfg = VoiceConfig.from(Json.parseToJsonElement("""{"on": false, "max_minutes": 30, "x": 1}""").jsonObject)
        assertEquals(VoiceConfig(false, 30, cfg.rest), cfg)
        assertEquals("""{"x":1,"on":false,"max_minutes":60}""", cfg.copy(maxMinutes = 99).toJson().toString())
    }
}
