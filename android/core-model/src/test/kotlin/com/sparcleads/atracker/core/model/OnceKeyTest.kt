package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test

class OnceKeyTest {
    @Test
    fun oneIdUntilItIsSaved() {
        val key = OnceKey()
        val first = key.of(listOf("lead", 500))
        assertEquals(first, key.of(listOf("lead", 500)))
        val other = key.of(listOf("lead", 600))
        assertNotEquals(first, other)
        key.done()
        assertNotEquals(other, key.of(listOf("lead", 600)))
    }
}
