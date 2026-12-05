package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class IntegrationsTest {
    @Test
    fun healthFollowsTheState() {
        assertEquals("ok", Webhook(active = true).health)
        assertEquals("failing", Webhook(active = true, lastError = "HTTP 500").health)
        assertEquals("off", Webhook(active = false, lastError = "HTTP 500").health)
    }

    @Test
    fun apiUrlIsBuiltFromTheProject() {
        assertEquals("https://abc.supabase.co/functions/v1/lead-api", IntegrationText.apiUrl("https://abc.supabase.co/"))
        assertEquals("https://abc.supabase.co/functions/v1/lead-api", IntegrationText.apiUrl("abc.supabase.co"))
        assertTrue(IntegrationText.curlExample("https://x/y").contains("Bearer atk_"))
    }

    @Test
    fun onlyHttpsAddresses() {
        assertTrue(IntegrationText.urlLooksOk("https://crm.example.org/hooks/in"))
        assertFalse(IntegrationText.urlLooksOk("http://crm.example.org/in"))
        assertFalse(IntegrationText.urlLooksOk("https://localhost/in"))
    }
}
