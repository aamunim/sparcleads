package com.sparcleads.atracker.core.model

import com.sparcleads.atracker.shared.BdMobile
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** A number that already belongs to a lead I can see (`leads_by_numbers`, D224). */
@Serializable
data class NumberLead(val phone: String, @SerialName("lead_id") val leadId: String, val name: String)

/** One raw call from the phone's call log, as the Import numbers screen reads it. */
data class LogCall(val number: String?, val name: String?, val type: Int, val at: Long, val seconds: Long)

/**
 * A number offered on the Import numbers screen (D224): from the call log (the last call, how many)
 * or from the phonebook (the contact's name). [phone] is the Bangladesh mobile as 01XXXXXXXXX.
 */
data class PhoneEntry(
    val phone: String,
    val name: String = "",
    val lastType: Int? = null,
    val lastAt: Long? = null,
    val lastSeconds: Long = 0,
    val calls: Int = 0,
    val missed: Int = 0
)

object PhoneNumbers {
    const val INCOMING = 1
    const val OUTGOING = 2
    const val MISSED = 3
    const val REJECTED = 5

    fun isMissed(type: Int?) = type == MISSED || type == REJECTED

    /** Calls grouped by number, newest first; only Bangladesh mobiles. */
    fun fromCalls(calls: List<LogCall>): List<PhoneEntry> = calls
        .mapNotNull { c -> BdMobile.normalize(c.number)?.let { it to c } }
        .groupBy({ it.first }, { it.second })
        .map { (phone, list) ->
            val last = list.maxBy { it.at }
            PhoneEntry(
                phone = phone,
                name = list.firstNotNullOfOrNull { it.name?.trim()?.takeIf(String::isNotEmpty) }.orEmpty(),
                lastType = last.type,
                lastAt = last.at,
                lastSeconds = last.seconds,
                calls = list.size,
                missed = list.count { isMissed(it.type) }
            )
        }
        .sortedByDescending { it.lastAt }

    /** Phonebook entries: one per mobile, sorted by name. */
    fun fromContacts(contacts: List<Pair<String, String?>>): List<PhoneEntry> = contacts
        .mapNotNull { (name, number) -> BdMobile.normalize(number)?.let { PhoneEntry(it, name.trim()) } }
        .distinctBy { it.phone }
        .sortedBy { it.name.lowercase() }

    enum class Filter { UNKNOWN, TODAY, WEEK, MISSED }

    /**
     * What the list shows for [query] and the [filters] on: "unknown" hides numbers that are
     * already leads or saved in the phonebook; today and this week count from [dayStart].
     */
    fun filter(
        list: List<PhoneEntry>,
        query: String,
        filters: Set<Filter>,
        leads: Map<String, NumberLead>,
        dayStart: Long
    ): List<PhoneEntry> {
        val q = BdMobile.toAsciiDigits(query.trim()).lowercase()
        val week = dayStart - 6L * 24 * 60 * 60 * 1000
        return list.filter { e ->
            (q.isEmpty() || e.phone.contains(q.filter { it.isDigit() }.ifEmpty { "\u0000" }) || e.name.lowercase().contains(q)) &&
                (Filter.UNKNOWN !in filters || e.phone !in leads && e.name.isEmpty()) &&
                (Filter.TODAY !in filters || (e.lastAt ?: 0) >= dayStart) &&
                (Filter.WEEK !in filters || (e.lastAt ?: 0) >= week) &&
                (Filter.MISSED !in filters || e.missed > 0)
        }
    }
}
