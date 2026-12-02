package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class BankInputTest {
    @Test
    fun pasteFindsTheMobileAndTheName() {
        val rows = BankInput.fromPaste("01711000001\nRahim, 01711000002\n\n01811000003, Karim, Mirpur\n")
        assertEquals(3, rows.size)
        assertEquals(mapOf("phone" to "01711000001"), rows[0])
        assertEquals(mapOf("phone" to "01711000002", "name" to "Rahim"), rows[1])
        assertEquals(mapOf("phone" to "01811000003", "name" to "Karim", "area" to "Mirpur"), rows[2])
    }

    @Test
    fun fileUsesTheHeader() {
        val rows = BankInput.fromFile(
            listOf(
                listOf("Name", "Mobile", "WhatsApp", "Area"),
                listOf("Rahim", "01711000001", "01911000001", "Mirpur"),
                listOf("", "", "", "")
            )
        )
        assertEquals(
            listOf(mapOf("phone" to "01711000001", "name" to "Rahim", "area" to "Mirpur", "whatsapp_number" to "01911000001")),
            rows
        )
    }

    @Test
    fun whatsappIsThePhoneOnlyWhenAlone() {
        val rows = BankInput.fromFile(listOf(listOf("Name", "WhatsApp"), listOf("Rahim", "01711000001")))
        assertEquals("01711000001", rows!!.single()["phone"])
        assertEquals(null, rows.single()["whatsapp_number"])
    }

    @Test
    fun noPhoneColumn() {
        assertNull(BankInput.fromFile(listOf(listOf("Name", "Area"), listOf("Rahim", "Mirpur"))))
    }
}
