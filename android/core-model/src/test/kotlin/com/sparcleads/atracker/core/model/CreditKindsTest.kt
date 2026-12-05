package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Test

class CreditKindsTest {
    @Test
    fun progressToTheNextLevel() {
        assertEquals(0.5f, CreditKinds.progress(750, CreditLevel(500), CreditLevel(1000)), 0.001f)
        assertEquals(0.25f, CreditKinds.progress(25, null, CreditLevel(100)), 0.001f)
        assertEquals(1f, CreditKinds.progress(200_000, CreditLevel(100_000), null), 0.001f)
    }

    @Test
    fun defaultsMatchTheServer() {
        assertEquals(20, CreditKinds.defaults.size)
        assertEquals(50, CreditKinds.defaults.first { it.first == "admitted" }.second)
        assertEquals(30, CreditKinds.defaults.first { it.first == "app_time" }.third)
    }
}
