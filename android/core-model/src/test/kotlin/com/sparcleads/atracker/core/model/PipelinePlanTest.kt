package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Test

class PipelinePlanTest {
    private fun stage(id: String, order: Int, courses: List<String>? = null, active: Boolean = true) =
        ListItem(id = id, name = id, kind = "open", sortOrder = order, courseIds = courses, isActive = active)

    private val test = stage("test", 40)
    private val stages = listOf(stage("cse", 30, listOf("cse")), test, stage("all", 10), stage("off", 20, active = false))
    private val counts = listOf(StageLeads("test", "bba", 2), StageLeads("test", "cse", 3), StageLeads("test", null, 1))

    @Test
    fun countsByStageAndCourse() {
        assertEquals(6, PipelinePlan.leadsIn(counts, "test"))
        assertEquals(2, PipelinePlan.leadsIn(counts, "test", "bba"))
    }

    @Test
    fun targetsMustTakeEveryMovedLead() {
        // switching off: the leads are of two courses, so a stage of one course can't take them
        assertEquals(listOf("all"), PipelinePlan.targets(stages, test, null, counts).map { it.id })
        // taking CSE off: only CSE's leads move
        assertEquals(listOf("all", "cse"), PipelinePlan.targets(stages, test, "cse", counts).map { it.id })
    }
}
