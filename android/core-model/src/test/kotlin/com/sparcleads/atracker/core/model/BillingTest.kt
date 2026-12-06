package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class BillingTest {
    @Test
    fun payUrlNeedsAnOpenInvoiceAndAHost() {
        val i = Invoice(status = "open", payPath = "/billing/abc")
        assertEquals("https://app.example.org/billing/abc", i.payUrl("https://app.example.org/"))
        assertNull(i.payUrl(null))
        assertNull(i.copy(status = "paid").payUrl("https://app.example.org"))
    }

    @Test
    fun aPaidInvoiceCanStillBeViewed() {
        val i = Invoice(status = "paid", pagePath = "/billing/abc")
        assertNull(i.payUrl("https://app.example.org"))
        assertEquals("https://app.example.org/billing/abc", i.pageUrl("https://app.example.org"))
    }

    @Test
    fun openInvoicesOnly() {
        val s = BillingStatus(invoices = listOf(Invoice(id = "1"), Invoice(id = "2", status = "paid")))
        assertEquals(listOf("1"), s.openInvoices.map { it.id })
    }

    @Test
    fun creditBarIsAShareOfTheLastRefill() {
        assertEquals(0.25f, CreditWallet(balance = 25, reference = 100).left())
        assertEquals(0f, CreditWallet(balance = 5, reference = 0).left())
        assertEquals(1f, CreditWallet(balance = 150, reference = 100).left())
    }

    @Test
    fun aScheduledChangeHasItsPlanName() {
        val s = BillingSubscription(nameEn = "Growth", nextNameEn = "Starter", nextNameBn = "স্টার্টার")
        assertEquals("স্টার্টার", s.nextName(true))
        assertEquals("Starter", s.nextName(false))
        assertEquals(true, BillingQuote(mode = "scheduled").scheduled)
    }
}
