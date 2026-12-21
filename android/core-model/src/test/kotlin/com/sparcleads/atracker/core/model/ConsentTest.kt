package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ConsentTest {
    private val stopped = ConsentInfo(status = mapOf("sms" to ConsentState("opted_out"), "whatsapp" to ConsentState("opted_in")))

    @Test fun stopAllNeedsNoChannels() {
        assertNull(ConsentInfo.problem("phone", "opt_out_all", emptySet(), "staff_verbal", "", stopped))
        assertEquals("channels", ConsentInfo.problem("phone", "opt_out", emptySet(), "staff_verbal", "", stopped))
    }

    @Test fun liftingAStopNeedsAWrittenNote() {
        assertEquals("note", ConsentInfo.problem("phone", "opt_in", setOf("sms"), "staff_verbal", "ok", stopped))
        assertEquals("note", ConsentInfo.problem("phone", "opt_in", setOf("sms"), "staff_written", " ", stopped))
        assertNull(ConsentInfo.problem("phone", "opt_in", setOf("sms"), "staff_written", "Sent a letter", stopped))
        assertNull(ConsentInfo.problem("phone", "opt_in", setOf("whatsapp"), "staff_verbal", "", stopped))
    }

    @Test fun emailHasOneChannel() {
        assertEquals(listOf("email"), ConsentInfo.channelsFor("email"))
        assertEquals(listOf("sms", "whatsapp", "call"), ConsentInfo.channelsFor("phone"))
    }
}
