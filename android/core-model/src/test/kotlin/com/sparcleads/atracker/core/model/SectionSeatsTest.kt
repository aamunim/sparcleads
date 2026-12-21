package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

// D295: a section's own seat limit, as the structure and the admission sheet read it.
class SectionSeatsTest {
    private val json = Json { ignoreUnknownKeys = true }

    @Test fun aSectionWithoutSeatsIsNeverFull() {
        assertFalse(StructSection("s", "c", "b", name = "A", taken = 99).full)
        assertFalse(SectionRef("s", "A").full)
    }

    @Test fun seatsTakenMakeItFull() {
        assertTrue(StructSection("s", "c", "b", name = "A", seats = 40, taken = 40).full)
        assertFalse(StructSection("s", "c", "b", name = "A", seats = 45, taken = 40).full)
    }

    @Test fun theSheetReadsSeatsLeft() {
        val b = json.decodeFromString(
            AdmissionBatch.serializer(),
            """{"id": "b", "name": "Main", "sections": [{"id": "a", "name": "A", "seats": 1, "left": 0}, {"id": "b", "name": "B"}]}"""
        )
        assertEquals(listOf(true, false), b.sections.map { it.full })
        assertEquals(1, b.sections[0].seats)
    }
}
