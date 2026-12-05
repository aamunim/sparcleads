package com.sparcleads.atracker.core.model

import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Test

class SyncStatusTest {
    private val now = Instant.parse("2026-12-05T10:00:00Z")
    private val base = SyncHealthRow(userId = "u", deviceId = "p", enabled = true, permission = "granted", waiting = 0)

    @Test
    fun working() {
        assertEquals(SyncStatus.OK, SyncStatus.of(base, now, now.minusSeconds(600)).first)
    }

    @Test
    fun noPhone() {
        assertEquals(SyncStatus.NOT_SET_UP, SyncStatus.of(base.copy(deviceId = null), now, null).first)
    }

    @Test
    fun notAllowed() {
        assertEquals(SyncStatus.NOT_ALLOWED, SyncStatus.of(base.copy(allowed = false), now, null).first)
    }

    @Test
    fun permissionOffIsAProblem() {
        val (s, why) = SyncStatus.of(base.copy(permission = "denied"), now, now)
        assertEquals(SyncStatus.PROBLEM, s)
        assertEquals(listOf("permission"), why)
    }

    @Test
    fun lateAfterADay() {
        val (s, why) = SyncStatus.of(base.copy(waiting = 25), now, now.minusSeconds(26 * 3600))
        assertEquals(SyncStatus.LATE, s)
        assertEquals(listOf("late:26", "waiting:25"), why)
    }

    @Test
    fun neverSynced() {
        assertEquals(listOf("never"), SyncStatus.of(base, now, null).second)
    }
}
