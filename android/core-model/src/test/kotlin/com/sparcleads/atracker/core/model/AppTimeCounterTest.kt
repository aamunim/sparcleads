package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AppTimeCounterTest {
    private fun counter() = AppTimeCounter(idleMs = 10 * 60_000L, tickMs = 15_000L, newId = { "s1" })

    @Test
    fun countsTicksWhileTouched() {
        val c = counter()
        assertNotNull(c.touch(0))
        var t = 0L
        repeat(8) {
            t += 15_000
            c.touch(t)
            assertNull(c.tick(t))
        }
        val r = c.stop(t)!!
        assertEquals(120, r.activeSec)
        assertTrue(r.ended)
        assertFalse(c.running)
    }

    @Test
    fun aSleepingPhoneAddsAtMostTwoTicks() {
        val c = counter()
        c.touch(0)
        c.touch(60_000)
        c.tick(60_000)
        assertEquals(30, c.current()!!.activeSec)
    }

    @Test
    fun idleTimeEndsTheSessionAtTheLastTouch() {
        val c = counter()
        c.touch(0)
        var t = 0L
        repeat(4) {
            t += 15_000
            c.tick(t)
        }
        // no touch since 0: the session ends after 10 minutes, counting nothing past the last touch
        val ended = c.tick(10 * 60_000L)!!
        assertTrue(ended.ended)
        assertEquals(60, ended.activeSec)
        assertFalse(c.running)
    }

    @Test
    fun aTouchAfterTheEndStartsANewSession() {
        var n = 0
        val c = AppTimeCounter(newId = { "s${++n}" })
        c.touch(0)
        c.stop(1_000)
        assertEquals("s2", c.touch(5_000)!!.id)
    }

    @Test
    fun textHelpers() {
        assertEquals("2h 05m", ActivityText.duration(7500))
        assertEquals("45m", ActivityText.duration(2700))
        assertEquals("↑", ActivityText.trend(3, 1))
        assertEquals("", ActivityText.trend(1, 1))
    }
}
