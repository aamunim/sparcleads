package com.sparcleads.atracker.core.model

import java.time.Instant
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class UndoMergeTest {
    private val json = Json { ignoreUnknownKeys = true }
    private val now = Instant.parse("2026-12-20T10:00:00Z")

    private fun line(id: Long, action: String, at: String, mergeId: String?) = json.decodeFromString<ChangeLine>(
        """{"id": $id, "at": "$at", "action": "$action", "kind": "merged", "lead_id": "l1"${
            if (mergeId != null) ""","details": {"merge_id": "$mergeId", "others": ["l2"]}""" else ""
        }}"""
    )

    @Test
    fun aRecentMergeCanBeUndone() {
        val m = line(1, "merged", "2026-12-18T08:00:00+00:00", "m1")
        assertEquals("m1", m.mergeId)
        assertTrue(m.canUndoMerge(listOf(m), now))
    }

    @Test
    fun notAfterThirtyDaysOrOnceUndone() {
        val old = line(1, "merged", "2026-11-19T08:00:00+00:00", "m1")
        assertFalse(old.canUndoMerge(listOf(old), now))
        val m = line(2, "merged", "2026-12-18T08:00:00+00:00", "m2")
        val undone = line(3, "unmerged", "2026-12-19T08:00:00+00:00", "m2")
        assertFalse(m.canUndoMerge(listOf(undone, m), now))
    }

    @Test
    fun otherLinesHaveNoMerge() {
        val away = line(1, "merged_away", "2026-12-18T08:00:00+00:00", "m1")
        assertNull(away.mergeId)
        assertFalse(away.canUndoMerge(listOf(away), now))
    }
}
