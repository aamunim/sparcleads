package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class HelpTest {
    private val json = Json { ignoreUnknownKeys = true }
    private val step = TourStep("a", "One", "এক", "Body", "বডি")
    private val bundle = HelpBundle(
        articles = listOf(
            HelpArticle("after-call", "After a call", "কলের পরে", "Set the next call.", "পরের কলের সময় দিন।", "calls", listOf("call")),
            HelpArticle("admit", "Admit a student", "শিক্ষার্থী ভর্তি", "Tap Admit.", "ভর্তি চাপুন।", "admission")
        ),
        tours = listOf(HelpTour("home", "home", 2, listOf(step, step, step)), HelpTour("lead", "lead", 1, emptyList())),
        seen = listOf("tour:home:1")
    )

    @Test
    fun toursShowOncePerVersion() {
        assertEquals("home", bundle.tourFor("home")?.key)
        assertNull(bundle.copy(seen = listOf("tour:home:2")).tourFor("home"))
        assertNull(bundle.tourFor("lead")) // no steps left
        assertNull(bundle.copy(settings = HelpSettings(toursOn = false)).tourFor("home"))
    }

    @Test
    fun searchEveryWordEitherLanguage() {
        assertEquals(listOf("after-call"), bundle.search("next CALL").map { it.key })
        assertEquals(listOf("admit"), bundle.search("ভর্তি").map { it.key })
        assertEquals(2, bundle.search("  ").size)
        assertEquals(0, bundle.search("fees").size)
    }

    @Test
    fun practiceStatus() {
        val p = json.decodeFromString<PracticeStatus>(
            """{"in_practice":true,"available":true,"checklist_on":true,"live_id":"i1","live_name":"Test One",
            "live_name_bn":null,"tasks":{"move_to_visit":"2026-12-19T10:00:00+00:00"},"my_leads":12}"""
        )
        assertEquals(1, p.done)
        assertEquals(12, p.myLeads)
    }
}
