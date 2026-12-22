package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class StudentCardDesignTest {
    @Test
    fun aDesignSurvivesJson() {
        val d = StudentCardDesign(listOf("guardian", "phone"), listOf("papers"), listOf("whatsapp", "call"))
        assertEquals(d, StudentCardDesign.from(d.toJson()))
        assertEquals(StudentCardDesign(), StudentCardDesign.from(JsonObject(emptyMap())))
    }

    @Test
    fun unknownPartsAreLeftOutAndOffStaysOff() {
        val d = StudentCardDesign.from(
            Json.parseToJsonElement("""{"facts": ["nid", "course"], "marks": [], "actions": ["fax"]}""").jsonObject
        )
        assertEquals(StudentCardDesign(listOf("course"), emptyList(), emptyList()), d)
    }

    @Test
    fun aFifthFactIsNotAdded() {
        assertEquals(StudentCardDesign().facts, StudentCardDesign().toggleFact("phone").facts)
    }

    @Test
    fun aViewBringsItsPicksBack() {
        val picks = StudentPicks("fee_due", "bba", "fee_due")
        val view = SavedFilter("v", "BBA fee due", picks.toJson(), sort = "fee_due")
        assertEquals(picks, StudentPicks().with(view))
        assertTrue(picks.shows(view))
        assertFalse(StudentPicks("fee_due").shows(view))
    }

    @Test
    fun aViewWithoutASortKeepsTheLists() {
        val view = SavedFilter("v", "Mine", StudentPicks("mine").toJson())
        assertTrue(StudentPicks("mine", sort = "name").shows(view))
    }
}
