package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ReferralsTest {
    @Test
    fun settingsRoundTripKeepsTiersSortedAndUnique() {
        val s = ReferralSettings(
            rewardsOn = true,
            amount = 500,
            byCourse = mapOf("c1" to 800),
            tiers = listOf(RewardTier(5, 2000), RewardTier(3, 1000), RewardTier(3, 1500)),
            thanksBn = "ধন্যবাদ {first_name}"
        )
        val back = ReferralSettings.fromJson(s.toJson())
        assertTrue(back.rewardsOn)
        assertEquals(listOf(3, 5), back.tiers.map { it.at })
        assertEquals(800, back.amountFor("c1"))
        assertEquals(500, back.amountFor("c2"))
        assertEquals(500, back.amountFor(null))
        assertTrue(back.linksOn)
    }

    @Test
    fun settingsFromEmptyObjectUseSafeDefaults() {
        val s = ReferralSettings.fromJson(Json.parseToJsonElement("{}").jsonObject)
        assertFalse(s.rewardsOn)
        assertEquals(0, s.amount)
        assertTrue(s.tiers.isEmpty())
    }

    @Test
    fun columnsAreGuessedFromBanglaAndEnglishHeaders() {
        val m = ReferrerColumn.guess(listOf("নাম", "Mobile", "WhatsApp number", "Passing year", "Course"))
        assertEquals(0, m[ReferrerColumn.NAME])
        assertEquals(1, m[ReferrerColumn.PHONE])
        assertEquals(2, m[ReferrerColumn.WHATSAPP])
        assertEquals(3, m[ReferrerColumn.PASSING_YEAR])
        assertEquals(4, m[ReferrerColumn.COURSE])
    }

    @Test
    fun rowsLeaveBlankCellsOut() {
        val rows = ReferrerColumn.rows(
            listOf(listOf("Rahim", " 01300000101 ", "")),
            mapOf(ReferrerColumn.NAME to 0, ReferrerColumn.PHONE to 1, ReferrerColumn.WHATSAPP to 2)
        )
        assertEquals("""[{"name":"Rahim","phone":"01300000101"}]""", rows.toString())
    }

    @Test
    fun duplicateKeepsMoreReferralsThenOlder() {
        val a = DupRef("a", "A", referrals = 1, createdAt = "2026-01-02")
        val b = DupRef("b", "B", referrals = 1, createdAt = "2026-01-01")
        assertEquals("b", DuplicatePair(a, b).keep.id)
        assertEquals("a", DuplicatePair(a.copy(referrals = 3), b).keep.id)
    }

    @Test
    fun pageListsOnlyAdmittedNotThanked() {
        val p = ReferrerPage(
            id = "r",
            name = "R",
            leads = listOf(
                ReferredLead("1", "One", admittedAt = "2026-12-01"),
                ReferredLead("2", "Two", admittedAt = "2026-12-01", thanked = true),
                ReferredLead("3", "Three")
            )
        )
        assertEquals(listOf("1"), p.toThank.map { it.id })
    }

    @Test
    fun referLinksAreBuiltFromTheResultsBase() {
        val base = ReferLink.baseFromResults("https://app.example.org/i/test-one/results/")
        assertEquals("https://app.example.org/i/test-one/refer/", base)
        assertEquals("https://app.example.org/i/test-one/refer/ABCD-EFGH", ReferLink.url(base!!, "ABCD-EFGH"))
        assertEquals(null, ReferLink.baseFromResults(null))
        assertEquals("Rahim", ReferLink.firstName("  Rahim Uddin "))
    }

    @Test
    fun referralLinksParse() {
        val json = Json { ignoreUnknownKeys = true }
        val l = json.decodeFromString(
            ReferralLinks.serializer(),
            """{"on": true, "links": [{"code": "ABCDEFGH", "main": true, "opens": 3, "forms": 1, "admitted": 0},
               {"code": "ABCD-EFGH", "courses": [{"id": "c", "name": "B.Ed"}], "show_info": false, "hide_name": true}]}"""
        )
        assertTrue(l.links[0].main)
        assertEquals(3, l.links[0].opens)
        assertTrue(l.links[1].hideName)
        assertEquals("B.Ed", l.links[1].courses.single().name)
    }
}
