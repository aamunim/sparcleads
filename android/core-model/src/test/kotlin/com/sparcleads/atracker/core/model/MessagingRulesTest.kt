package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class MessagingRulesTest {
    private val sample = Json.parseToJsonElement(
        """{"promo_requires_opt_in": {"sms": false, "whatsapp": true, "email": false},
            "optout_blocks_transactional": false,
            "keywords": {"stop": ["stop", "বন্ধ"], "stop_all": ["stop all"], "start": ["start"]},
            "confirm_text": {"en": "No more messages.", "bn": "আর মেসেজ পাবেন না।"},
            "promo_window": {"start": "09:00", "end": "20:00", "days": ["sun", "sat"], "hold_on_holidays": false},
            "transactional_window": {"start": "07:00", "end": "22:00"},
            "caps": {"sms_promo_day": 1, "sms_promo_7d": 3, "sms_promo_30d": 8, "wa_promo_day": 1, "wa_promo_7d": 4,
                     "all_day": 2, "transactional_day": 10},
            "freq_cap_action": "skip", "optout_link_in_promo": false, "optout_alert_pct": 3, "call_dnc_mode": "warn"}"""
    ).jsonObject

    @Test
    fun readsAndWritesThePolicyKeepingUnknownKeys() {
        val p = MessagingPolicy.from(sample)
        assertEquals(true, p.optInOnly["whatsapp"])
        assertEquals(listOf("sat", "sun"), p.promoDays)
        assertEquals(9 * 60, p.promoStart)
        val j = p.withCap("sms_promo_day", 99).toJson()
        assertEquals("50", j["caps"]!!.jsonObject["sms_promo_day"]!!.jsonPrimitive.content)
        assertEquals("warn", j["call_dnc_mode"]!!.jsonPrimitive.content)
        assertEquals("09:00", (j["promo_window"] as JsonObject)["start"]!!.jsonPrimitive.content)
        assertEquals(MessagingPolicy.from(p.toJson()), MessagingPolicy.from(MessagingPolicy.from(p.toJson()).toJson()))
    }

    @Test
    fun stopWordsAreTidiedAndKeptInOneList() {
        val p = MessagingPolicy.from(sample)
        assertEquals("other", p.wordProblem("start", " STOP "))
        assertEquals("have", p.wordProblem("stop", "Stop"))
        assertEquals("long", p.wordProblem("stop", "x".repeat(21)))
        val q = p.withWord("stop", "  Unsubscribe ")
        assertEquals(listOf("stop", "বন্ধ", "unsubscribe"), q.stop)
        assertEquals(p, p.withWord("start", "stop"))
        assertEquals(listOf("বন্ধ"), p.withoutWord("stop", "stop").stop)
        assertEquals(
            listOf("stop", "বন্ধ"),
            p.toJson()["keywords"]!!.jsonObject["stop"]!!.jsonArray.map { it.jsonPrimitive.content }
        )
    }

    @Test
    fun problemsComeBeforeSaving() {
        val p = MessagingPolicy.from(sample)
        assertNull(p.problem())
        assertEquals("order", p.copy(promoEnd = 8 * 60).problem())
        assertEquals("short", p.copy(txEnd = 7 * 60 + 30).problem())
        assertEquals("days", p.copy(promoDays = emptyList()).problem())
        assertEquals("nostop", p.copy(stop = emptyList()).problem())
        assertEquals("longconfirm", p.copy(confirmBn = "ক".repeat(71)).problem())
        assertEquals(listOf("sat", "sun", "fri"), p.withDay("fri", true).promoDays)
    }
}
