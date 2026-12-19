package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ApplicantFeedbackTest {
    @Test
    fun defaultsAndRoundTrip() {
        val d = ApplicantFeedbackConfig.from(JsonObject(emptyMap()))
        assertEquals(ApplicantFeedbackConfig(), d)
        assertFalse(d.enabled)
        assertTrue(d.afterVisit)
        val c = d.copy(enabled = true, delay = "next_morning", lowAlert = 1, capDays = 60)
        assertEquals(c, ApplicantFeedbackConfig.from(c.toJson()))
        assertEquals(JsonPrimitive("sms"), c.toJson()["channel"])
    }

    @Test
    fun unknownValuesFallBack() {
        val c = ApplicantFeedbackConfig.from(
            JsonObject(
                mapOf(
                    "delay" to JsonPrimitive("5h"),
                    "low_alert" to JsonPrimitive(4),
                    "cap_days" to JsonPrimitive(0),
                    "message_en" to JsonPrimitive("  ")
                )
            )
        )
        assertEquals("3h", c.delay)
        assertEquals(2, c.lowAlert)
        assertEquals(30, c.capDays)
        assertEquals(ApplicantFeedbackConfig.DEFAULT_MESSAGE_EN, c.messageEn)
    }

    @Test
    fun visitSwitchKeepsOtherKinds() {
        val c = ApplicantFeedbackConfig()
        val off = c.withVisit(false)
        assertEquals(listOf("counselling"), off.askAfter)
        assertEquals(listOf("counselling", "visit"), off.withVisit(true).askAfter)
        assertEquals(2, off.withVisit(true).toJson()["ask_after"]!!.jsonArray.size)
    }

    @Test
    fun problems() {
        val c = ApplicantFeedbackConfig()
        assertNull(c.problem())
        assertEquals(ApplicantFeedbackConfig.Problem.NO_LINK, c.copy(messageBn = "ধন্যবাদ").problem())
        assertEquals(ApplicantFeedbackConfig.Problem.MESSAGE_LONG, c.copy(messageEn = "{feedback_link}" + "x".repeat(300)).problem())
        assertEquals(ApplicantFeedbackConfig.Problem.QUESTION_EMPTY, c.copy(questionEn = " ").problem())
        assertEquals(ApplicantFeedbackConfig.Problem.QUESTION_LONG, c.copy(questionBn = "x".repeat(121)).problem())
        assertEquals(ApplicantFeedbackConfig.Problem.NO_ASK, c.copy(enabled = true, askAfter = emptyList()).problem())
        assertNull(c.copy(askAfter = emptyList()).problem())
    }

    @Test
    fun summary() {
        val s = FeedbackSummary(sent = 48, answered = 21, average = 4.2, counts = listOf(1, 2, 2, 6, 10))
        assertEquals(44, s.responseRate)
        assertEquals(10, s.count(5))
        assertEquals(0, s.count(6))
        assertNull(FeedbackSummary().responseRate)
    }
}
