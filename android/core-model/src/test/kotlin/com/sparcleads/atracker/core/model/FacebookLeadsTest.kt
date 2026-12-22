package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Test

class FacebookLeadsTest {
    @Test
    fun questionsFindTheirField() {
        val form = FbForm("1", map = mapOf("father" to "guardian_name"))
        assertEquals("name", form.fieldOf(FbQuestion("full_name")))
        assertEquals("phone", form.fieldOf(FbQuestion("PHONE_NUMBER")))
        assertEquals("guardian_name", form.fieldOf(FbQuestion("father")))
        assertEquals("note", form.fieldOf(FbQuestion("ssc_gpa")))
    }

    @Test
    fun pageStates() {
        assertEquals("working", FbPage("1").state)
        assertEquals("ready", FbPage("1", subscribed = true).state)
        assertEquals("broken", FbPage("1", subscribed = true, error = "x").state)
        assertEquals("removing", FbPage("1", removing = true, error = "x").state)
    }
}
