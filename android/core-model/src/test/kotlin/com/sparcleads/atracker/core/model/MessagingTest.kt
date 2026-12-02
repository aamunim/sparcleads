package com.sparcleads.atracker.core.model

import java.time.LocalDate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class MessagingTest {
    @Test
    fun fillKeepsUnknownAndListsMissing() {
        val f = TemplateFill.fill(
            "Hi {first_name},\n\n\n\nFee: {fee}\n{x} from {institution_name}",
            mapOf("first_name" to "Rahim", "institute" to "Sparc")
        )
        assertEquals("Hi Rahim,\n\nFee: \n{x} from Sparc", f.text)
        assertEquals(listOf("fee"), f.missing)
    }

    @Test
    fun editorChecks() {
        assertEquals("{first_name", TemplateFill.openBrace("Hi {first_name, ok"))
        assertNull(TemplateFill.openBrace("Hi {first_name}"))
        assertEquals(listOf("x"), TemplateFill.unknown("{x} {my_name} {counsellor_name}"))
    }

    @Test
    fun valuesFormatDatesByLanguage() {
        val ctx = TemplateContext(
            lead = ContextLead("1", "Rahim Uddin"),
            values = TemplateValues(visitAt = "2027-01-05T09:40:00+00:00", timeZone = "Asia/Dhaka")
        )
        assertEquals("5 Jan 2027, 3:40 PM", TemplateFill.values(ctx, false, LocalDate.of(2026, 11, 28))["visit_time"])
        assertEquals("৫ জানুয়ারি ২০২৭, দুপুর ৩:৪০", TemplateFill.values(ctx, true, LocalDate.of(2026, 11, 28))["visit_time"])
        assertEquals("২৮ নভেম্বর ২০২৬", TemplateFill.values(ctx, true, LocalDate.of(2026, 11, 28))["today"])
    }

    @Test
    fun whatsAppDigitsAndLink() {
        assertEquals("8801711000001", WhatsAppLink.digits("01711000001"))
        assertEquals("447700900123", WhatsAppLink.digits("+447700900123"))
        assertEquals("https://wa.me/8801711000001?text=Hi%20there", WhatsAppLink.waMe("8801711000001", "Hi there"))
        assertNull(WhatsAppLink.waMe("8801711000001", "আ".repeat(300)))
    }

    @Test
    fun shareMessageForOneAndMany() {
        val a = ShareLead("1", "Rahim", phones = listOf("01711000001"), course = "B.Ed", stage = "New", stageBn = "নতুন")
        val b = ShareLead("2", "Karim", phones = listOf("01711000002"))
        val fields = ShareFormat.Field.DEFAULTS
        assertEquals("*Rahim*\n*Phone:* 01711000001\n*Course:* B.Ed\n*Stage:* New", ShareFormat.build(listOf(a), fields, false))
        assertEquals(
            "*২টি লিড*\n\n*১. Rahim*\n*ফোন:* 01711000001\n*কোর্স:* B.Ed\n*ধাপ:* নতুন\n\n*২. Karim*\n*ফোন:* 01711000002\n\n\"কল করুন\"",
            ShareFormat.build(listOf(a, b), fields, true, note = "কল করুন")
        )
    }
}
