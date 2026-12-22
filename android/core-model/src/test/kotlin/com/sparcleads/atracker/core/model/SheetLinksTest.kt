package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Test

class SheetLinksTest {
    @Test
    fun states() {
        assertEquals("opening", SheetLink("1").state)
        assertEquals("off", SheetLink("1", title = "Form").state)
        assertEquals("on", SheetLink("1", title = "Form", on = true).state)
        assertEquals("error", SheetLink("1", title = "Form", on = true, error = "x").state)
    }
}
