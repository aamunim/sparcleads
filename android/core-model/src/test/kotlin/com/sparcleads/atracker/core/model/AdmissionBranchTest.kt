package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Mark admitted with branches (D290). */
class AdmissionBranchTest {
    private val json = Json { ignoreUnknownKeys = true }

    private val form = json.decodeFromString<AdmissionForm>(
        """
        {"can_mark": true, "branch_id": null, "show_batches": false,
         "branches": [{"id": "m", "name": "Mirpur"}, {"id": "u", "name": "Uttara"}],
         "courses": [{"id": "c6", "name": "Six", "branch_id": "m", "interested": true},
                     {"id": "c7", "name": "Seven", "branch_id": null},
                     {"id": "c8", "name": "Eight", "branch_id": "u"}]}
        """
    )

    @Test
    fun readsTheServerShape() {
        assertTrue(form.asksBranch)
        assertFalse(form.showBatches)
        assertEquals("m", form.courses.first().branchId)
    }

    @Test
    fun aBranchShowsItsClassesAndThoseForEveryBranch() {
        assertEquals(listOf("c6", "c7"), form.coursesIn("m").map { it.id })
        assertEquals(listOf("c7", "c8"), form.coursesIn("u").map { it.id })
        assertEquals(3, form.coursesIn(null).size)
    }

    @Test
    fun opensOnTheLeadsBranchElseThePickedClasss() {
        assertEquals("m", form.startBranch("c6"))
        assertNull(form.startBranch("c7"))
        assertEquals("u", form.copy(branchId = "u").startBranch("c6"))
    }

    @Test
    fun oneBranchAsksNothing() {
        val one = form.copy(branches = null)
        assertFalse(one.asksBranch)
        assertEquals(3, one.coursesIn("m").size)
        assertNull(one.startBranch("c6"))
        assertTrue(AdmissionForm().showBatches)
    }
}
