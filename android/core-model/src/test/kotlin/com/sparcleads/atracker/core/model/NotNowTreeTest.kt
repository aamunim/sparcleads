package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Test

class NotNowTreeTest {
    private fun r(id: String, parent: String? = null, order: Int = 0, active: Boolean = true, courses: List<String> = emptyList()) =
        LookupItem(id = id, name = id, sortOrder = order, isActive = active, parentId = parent, courseIds = courses)

    @Test
    fun mainReasonsCarryTheirActiveSubReasons() {
        val all = listOf(
            r("fee", order = 1),
            r("far", order = 2),
            r("admission", parent = "fee", order = 2),
            r("monthly", parent = "fee", order = 1),
            r("old", parent = "fee", active = false),
            r("off", active = false),
            r("hsc", courses = listOf("c1"))
        )
        val tree = notNowTree(all, listOf("c2"))
        assertEquals(listOf("fee", "far"), tree.map { it.first.id })
        assertEquals(listOf("monthly", "admission"), tree.first().second.map { it.id })
        assertEquals(listOf("hsc", "fee", "far"), notNowTree(all, listOf("c1")).map { it.first.id })
    }
}
