package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Test

class PhoneNumbersTest {
    private val calls = listOf(
        LogCall("+8801300001234", null, PhoneNumbers.INCOMING, 5000, 192),
        LogCall("01300001234", "Hannan", PhoneNumbers.OUTGOING, 3000, 20),
        LogCall("01300007781", null, PhoneNumbers.MISSED, 4000, 0),
        LogCall("01300007781", null, PhoneNumbers.MISSED, 3500, 0),
        LogCall("029123456", null, PhoneNumbers.INCOMING, 6000, 10),
        LogCall(null, null, PhoneNumbers.INCOMING, 7000, 10)
    )

    @Test
    fun callsAreGroupedByMobileNewestFirst() {
        val list = PhoneNumbers.fromCalls(calls)
        assertEquals(listOf("01300001234", "01300007781"), list.map { it.phone })
        assertEquals(PhoneEntry("01300001234", "Hannan", PhoneNumbers.INCOMING, 5000, 192, 2, 0), list[0])
        assertEquals(2, list[1].missed)
    }

    @Test
    fun contactsAreOnePerMobileByName() {
        val list = PhoneNumbers.fromContacts(
            listOf(
                "Zia" to "01300000002",
                "anis" to "+880 1300-000001",
                "Dup" to "01300000002",
                "Land" to "029123456"
            )
        )
        assertEquals(listOf("anis", "Zia"), list.map { it.name })
    }

    @Test
    fun filters() {
        val list = PhoneNumbers.fromCalls(calls)
        val leads = mapOf("01300007781" to NumberLead("01300007781", "l1", "Ria"))
        fun f(q: String, vararg on: PhoneNumbers.Filter) = PhoneNumbers.filter(list, q, on.toSet(), leads, 4500).map { it.phone }
        assertEquals(listOf("01300001234", "01300007781"), f(""))
        assertEquals(listOf("01300007781"), f("7781"))
        assertEquals(listOf("01300001234"), f("hann"))
        assertEquals(emptyList<String>(), f("", PhoneNumbers.Filter.UNKNOWN))
        assertEquals(listOf("01300001234"), f("", PhoneNumbers.Filter.TODAY))
        assertEquals(listOf("01300007781"), f("", PhoneNumbers.Filter.MISSED))
    }
}
