package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AutomationRulesTest {
    @Test
    fun aRuleGoesToJsonAndBack() {
        val d = RuleDraft(
            name = " No-show call ",
            trigger = RuleTrigger("visit", status = "missed"),
            conditions = listOf(RuleCondition("rating", values = listOf("hot"))),
            actions = listOf(RuleAction("next_call", unit = "days", n = 1, at = "10:00"), RuleAction("sms", templateId = "m1")),
            onceDays = 7,
            maxMessages = 200
        )
        val j = d.toJson("active")
        assertEquals("No-show call", j["name"]!!.jsonPrimitive.content)
        assertEquals("active", j["status"]!!.jsonPrimitive.content)
        val back = RuleDraft.from(
            AutoRule(
                id = "r",
                name = "No-show call",
                trigger = j["trigger"] as JsonObject,
                conditions = (j["conditions"] as JsonArray).map { it as JsonObject },
                actions = (j["actions"] as JsonArray).map { it as JsonObject },
                limits = j["limits"] as JsonObject
            )
        )
        assertEquals(d.trigger, back.trigger)
        assertEquals(d.conditions, back.conditions)
        assertEquals(d.actions, back.actions)
        assertEquals(7, back.onceDays)
        assertEquals(200, back.maxMessages)
    }

    @Test
    fun onlyTheMessageLimitOfARuleThatSendsIsKept() {
        val j = RuleDraft(name = "x", actions = listOf(RuleAction("escalate"))).toJson()
        assertNull((j["limits"] as JsonObject)["max_messages"])
    }

    @Test
    fun whatIsMissingBeforeTurningOn() {
        assertEquals("name", RuleDraft().missing)
        assertEquals("action", RuleDraft(name = "x").missing)
        assertEquals("choice", RuleDraft(name = "x", actions = listOf(RuleAction("sms"))).missing)
        assertNull(RuleDraft(name = "x", actions = listOf(RuleAction("escalate"))).missing)
    }

    @Test
    fun actionsMove() {
        val d = RuleDraft(name = "x", actions = listOf(RuleAction("escalate"), RuleAction("notify")))
        assertEquals(listOf("notify", "escalate"), d.move(0, 1).actions.map { it.type })
        assertEquals(d, d.move(0, -1))
    }

    @Test
    fun anyConditionsAndBranchesGoToJsonAndBack() {
        val branch = RuleAction(
            "branch",
            op = "any",
            conditions = listOf(RuleCondition("rating", values = listOf("hot")), RuleCondition("day", working = false)),
            then = listOf(RuleAction("escalate")),
            otherwise = listOf(RuleAction("tag_remove", tagId = "t1"))
        )
        val d = RuleDraft(
            name = "x",
            conditions = listOf(RuleCondition("rating", values = listOf("hot")), RuleCondition("tag", id = "t1")),
            match = "any",
            actions = listOf(RuleAction("tag_add", tagId = "t1"), RuleAction("wait", unit = "days", n = 2), branch)
        )
        val j = d.toJson()
        val conds = (j["conditions"] as JsonArray).map { it as JsonObject }
        assertEquals(1, conds.size)
        assertEquals("group", conds[0]["type"]!!.jsonPrimitive.content)
        val back = RuleDraft.from(
            AutoRule(id = "r", name = "x", conditions = conds, actions = (j["actions"] as JsonArray).map { it as JsonObject })
        )
        assertEquals("any", back.match)
        assertEquals(d.conditions, back.conditions)
        assertEquals(d.actions, back.actions)
        assertEquals(5, d.actionCount)
        assertNull(d.missing)
    }

    @Test
    fun aWaitNeedsAnActionAfterIt() {
        assertEquals("wait", RuleDraft(name = "x", actions = listOf(RuleAction("escalate"), RuleAction("wait"))).missing)
        assertEquals("choice", RuleDraft(name = "x", actions = listOf(RuleAction("branch"))).missing)
    }

    @Test
    fun sendingTheApplicantsPageNeedsNoChoiceAndCountsAsAMessage() {
        val a = RuleAction.of("self_link")
        assertTrue(a.complete)
        assertTrue(a.sendsMessage)
        assertTrue("self_link" in RuleAction.PLAIN)
        assertEquals("""{"type":"self_link"}""", a.toJson().toString())
    }
}
