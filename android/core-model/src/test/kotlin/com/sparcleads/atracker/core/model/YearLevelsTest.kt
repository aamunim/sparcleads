package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class YearLevelsTest {
    private val json = Json { ignoreUnknownKeys = true }

    @Test
    fun levels() {
        val d = json.decodeFromString<YearLevels>(
            """{"levels": [{"id": "a", "name": "School", "year": "2027", "own": true}, {"id": "b", "name": "College", "year": null}],
                "courses": [{"id": "1", "name": "Class 6", "level_id": "a"}, {"id": "2", "name": "HSC", "level_id": null}]}"""
        )
        assertTrue(d.useful)
        assertEquals(listOf("Class 6"), d.coursesOf("a").map { it.name })
        assertEquals("College", d.levelName("b"))
        assertEquals(null, d.levelName(null))
        assertFalse(YearLevels(levels = d.levels.take(1)).useful)
        assertTrue(YearLevelMove().nothing)
    }

    @Test
    fun aYearShowsItsLevel() {
        val y = json.decodeFromString<AcademicYear>(
            """{"id": "y", "name": "2027", "start_date": "2027-01-01", "end_date": "2027-12-31", "level_id": "a", "level": "School"}"""
        )
        assertEquals("2027 · School", y.label)
        assertEquals("2027", y.copy(level = null).label)
    }
}
