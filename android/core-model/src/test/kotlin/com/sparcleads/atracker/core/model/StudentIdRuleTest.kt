package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class StudentIdRuleTest {
    private val rules = listOf(
        StudentIdRule("r1", courseId = "c1", pattern = "SCI-{YY}{000}"),
        StudentIdRule("r2", batchId = "b1", kind = "range", rangeStart = 1001, rangeEnd = 1100),
        StudentIdRule("r3", sectionId = "s2", pattern = "B-{0000}")
    )

    @Test
    fun theMostExactRuleWins() {
        assertEquals("r3", StudentIdRule.effective(rules, "c1", "b1", "s2")?.id)
        assertEquals("r2", StudentIdRule.effective(rules, "c1", "b1", "s1")?.id)
        assertEquals("r1", StudentIdRule.effective(rules, "c1", "b9", null)?.id)
        assertNull(StudentIdRule.effective(rules, "c9", null, null))
    }

    @Test
    fun onlyItsOwnRuleCountsAtAPlace() {
        assertNull(StudentIdRule.at(rules, "batch", "b9"))
        assertEquals("r2", StudentIdRule.at(rules, "batch", "b1")?.id)
    }

    @Test
    fun badRulesAreCaught() {
        assertNull(StudentIdRule.problem("pattern", "ID-{000}", "", ""))
        assertEquals("pattern", StudentIdRule.problem("pattern", "ID-{YY}", "", ""))
        assertNull(StudentIdRule.problem("range", "", "1", "100000"))
        assertEquals("range", StudentIdRule.problem("range", "", "1", "100001"))
        assertEquals("range", StudentIdRule.problem("range", "", "50", "10"))
        assertNull(StudentIdRule.problem("inherit", "", "", ""))
    }
}
