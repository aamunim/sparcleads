package com.sparcleads.atracker.core.model

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class SavedViewTest {
    private val late = LeadFilters(nextCall = "overdue")

    @Test
    fun aViewShowsWhenTheFiltersAndItsSortMatch() {
        val view = SavedFilter(id = "v", name = "Late", filters = late.toJson(), sort = "name")
        assertTrue(view.matches(late, "name"))
        assertFalse(view.matches(late, "newest"))
        assertFalse(view.matches(LeadFilters(), "name"))
    }

    @Test
    fun aGroupedViewNeedsItsGrouping() {
        val view = SavedFilter(id = "v", name = "Late", filters = late.toJson(), groupBy = "stage")
        assertTrue(view.matches(late, "name", "stage"))
        assertFalse(view.matches(late, "name", null))
    }

    @Test
    fun aViewWithoutASortFitsAnySort() {
        val view = SavedFilter(id = "v", name = "Late", filters = late.toJson())
        assertTrue(view.matches(late, "newest"))
    }
}
