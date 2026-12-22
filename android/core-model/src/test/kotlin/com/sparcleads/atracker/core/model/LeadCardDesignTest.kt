package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LeadCardDesignTest {
    private val row = LeadRow("1", "Tanvir", stageId = "s", rating = "hot", sourceId = "f", courseIds = listOf("bba"), createdAt = "")

    @Test
    fun savedAndReadBack() {
        val d = LeadCardDesign(listOf("guardian", "field:gpa"), listOf(CardBadge("rating", "hot", "red", "VIP")), listOf("note"))
        assertEquals(d, LeadCardDesign.from(d.toJson()))
        assertEquals(LeadCardDesign(), LeadCardDesign.from(JsonObject(emptyMap())))
    }

    @Test
    fun noMoreThanFourFactsAndThreeButtons() {
        val full = LeadCardDesign.FACTS.fold(LeadCardDesign(facts = emptyList())) { d, k -> d.toggleFact(k) }
        assertEquals(LeadCardDesign.FACTS.take(4), full.facts)
        val buttons = LeadCardDesign.ACTIONS.fold(LeadCardDesign(actions = emptyList())) { d, k -> d.toggleAction(k) }
        assertEquals(3, buttons.actions.size)
    }

    @Test
    fun asksTheServerOnlyWhenNeeded() {
        assertFalse(LeadCardDesign().needsFacts)
        assertTrue(LeadCardDesign(facts = listOf("fee")).needsFacts)
        assertTrue(LeadCardDesign(badges = listOf(CardBadge("field:hostel", "true", "blue", "Hostel"))).needsFacts)
    }

    @Test
    fun badgeRules() {
        fun on(w: String, v: String, f: CardFacts? = null, days: Int? = null) = CardBadge(w, v, "red", "x").shows(row, f, days)
        assertTrue(on("rating", "hot"))
        assertFalse(on("rating", "warm"))
        assertTrue(on("course", "bba"))
        assertTrue(on("not_called", ""))
        assertTrue(on("stage_days", "7", days = 7))
        assertFalse(on("stage_days", "7", days = 6))
        val facts = CardFacts("1", fee = "paid", custom = JsonObject(mapOf("hostel" to JsonPrimitive(true))))
        assertTrue(on("fee", "paid", facts))
        assertTrue(on("field:hostel", "true", facts))
        assertFalse(on("field:hostel", "true"))
    }

    @Test
    fun removedFieldsLeaveTheDesign() {
        val d = LeadCardDesign(listOf("course", "field:gpa"), listOf(CardBadge("field:gpa", "1", "red", "x")))
        assertEquals(LeadCardDesign(listOf("course")), d.onlyFields(emptySet()))
    }
}
