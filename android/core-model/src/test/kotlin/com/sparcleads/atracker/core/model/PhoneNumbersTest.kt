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
                RawContact("Zia", "01300000002", 1),
                RawContact("anis", "+880 1300-000001", 2),
                RawContact("Dup", "01300000002", 3),
                RawContact("Land", "029123456", 4)
            )
        )
        assertEquals(listOf("anis", "Zia"), list.map { it.name })
        // a contact with a name is not hidden by the first filter, only one that is a lead
        val leads = mapOf("01300000001" to NumberLead("01300000001", "l1", "Anis"))
        assertEquals(listOf("Zia"), PhoneNumbers.filter(list, "", setOf(PhoneNumbers.Filter.UNKNOWN), leads, 0).map { it.name })
        // groups: the same name twice is one; a group without a mobile number is not offered
        val groups = PhoneNumbers.groups(listOf("Seminar" to 1L, " Seminar" to 2L, "Family" to 4L, "School" to 3L), list)
        assertEquals(listOf("School", "Seminar"), groups.map { it.name })
        assertEquals(listOf("Zia"), PhoneNumbers.inGroup(list, groups[0]).map { it.name })
        assertEquals(2, PhoneNumbers.inGroup(list, groups[1]).size)
        assertEquals(2, PhoneNumbers.inGroup(list, null).size)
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
