package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Test

class DocumentTextTest {
    @Test
    fun fillsVariables() {
        assertEquals(
            "Received ৳500 from Rahim",
            DocumentText.fill(
                "Received ৳{amount} from {name}{nope}",
                mapOf(
                    "amount" to "500",
                    "name" to "Rahim"
                )
            )
        )
    }

    @Test
    fun moneyUsesLakhGrouping() {
        assertEquals("500", DocumentText.money(500.0))
        assertEquals("10,500", DocumentText.money(10500.0))
        assertEquals("10,50,000.50", DocumentText.money(1050000.5))
        assertEquals("1,00,00,000", DocumentText.money(1.0e7))
    }

    @Test
    fun valuesShowNumbersAsMoney() {
        val v = DocumentText.values(Json.parseToJsonElement("""{"amount": 10500.00, "name": "Rahim", "x": null}""").jsonObject)
        assertEquals("10,500", v["amount"])
        assertEquals("Rahim", v["name"])
        assertEquals("", v["x"])
    }

    @Test
    fun wordsInEnglish() {
        assertEquals("Ten thousand five hundred taka only", DocumentText.wordsEn(10500.0))
        assertEquals("One lakh twenty-five thousand taka only", DocumentText.wordsEn(125000.0))
        assertEquals("Two crore three lakh four hundred one taka only", DocumentText.wordsEn(20300401.0))
        assertEquals("Zero taka only", DocumentText.wordsEn(0.0))
    }

    @Test
    fun wordsInBangla() {
        assertEquals("দশ হাজার পাঁচ শত টাকা মাত্র", DocumentText.wordsBn(10500.0))
        assertEquals("এক লক্ষ পঁচিশ হাজার টাকা মাত্র", DocumentText.wordsBn(125000.0))
        assertEquals("নিরানব্বই টাকা মাত্র", DocumentText.wordsBn(99.0))
    }
}
