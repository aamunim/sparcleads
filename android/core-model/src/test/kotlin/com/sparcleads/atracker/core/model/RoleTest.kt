package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class RoleTest {
    @Test
    fun keysRoundTrip() {
        Role.entries.forEach { assertEquals(it, Role.fromKey(it.key)) }
        assertNull(Role.fromKey("unknown"))
    }

    @Test
    fun systemRolesMatchDecisionD1() {
        assertEquals(
            setOf("owner", "admin", "team_leader", "counsellor"),
            Role.entries.filter { it.isSystem }.map { it.key }.toSet()
        )
    }
}
