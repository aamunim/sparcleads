package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Test

class CampaignStatTest {
    @Test
    fun costPerLeadAndAdmission() {
        val s = CampaignStat("c1", leads = 200, open = 150, admitted = 10)
        assertEquals(125.0, s.perLead(25000.0)!!, 0.001)
        assertEquals(2500.0, s.perAdmission(25000.0)!!, 0.001)
        assertEquals(null, s.perAdmission(null))
        assertEquals(null, s.perAdmission(0.0))
        assertEquals(null, CampaignStat("c2", leads = 5).perAdmission(1000.0))
        assertEquals(null, CampaignStat("c3").perLead(1000.0))
    }
}
