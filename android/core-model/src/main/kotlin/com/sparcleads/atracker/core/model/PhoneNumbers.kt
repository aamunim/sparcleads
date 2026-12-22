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
    val missed: Int = 0,
    /** The phonebook contacts that have this number (D337); empty for a call-log number. */
    val contactIds: Set<Long> = emptySet()
)

/** One number of a phonebook contact, as the phone gives it. */
data class RawContact(val name: String, val number: String?, val contactId: Long = 0)

/** A group (label) of the phonebook; groups with the same name in several accounts are one (D337). */
data class PhoneGroup(val name: String, val contactIds: Set<Long>)

/** What `save_numbers_as_leads` answers for one part (D337). */
@Serializable
data class SavedNumbers(
    @SerialName("batch_id") val batchId: String,
    val saved: List<NumberLead> = emptyList(),
    val already: Int = 0,
    val failed: Int = 0,
    val error: String? = null
) {
    operator fun plus(o: SavedNumbers) = SavedNumbers(o.batchId, saved + o.saved, already + o.already, failed + o.failed, error ?: o.error)
}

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
    fun fromContacts(contacts: List<RawContact>): List<PhoneEntry> = contacts
        .mapNotNull { c -> BdMobile.normalize(c.number)?.let { it to c } }
        .groupBy({ it.first }, { it.second })
        .map { (phone, list) -> PhoneEntry(phone, list.first().name.trim(), contactIds = list.map { it.contactId }.toSet()) }
        .sortedBy { it.name.lowercase() }

    /** [rows] are (name, contact id) pairs; groups without a number in [list] are left out. */
    fun groups(rows: List<Pair<String, Long>>, list: List<PhoneEntry>): List<PhoneGroup> {
        val known = list.flatMap { it.contactIds }.toSet()
        return rows
            .filter { (name, id) -> name.isNotBlank() && id in known }
            .groupBy({ it.first.trim() }, { it.second })
            .map { (name, ids) -> PhoneGroup(name, ids.toSet()) }
            .sortedBy { it.name.lowercase() }
    }

    fun inGroup(list: List<PhoneEntry>, group: PhoneGroup?): List<PhoneEntry> =
        if (group == null) list else list.filter { e -> e.contactIds.any { it in group.contactIds } }

    enum class Filter { UNKNOWN, TODAY, WEEK, MISSED }

    /**
     * What the list shows for [query] and the [filters] on: "unknown" hides numbers that are
     * already leads and, in the call log, those saved in the phonebook; today and this week count from [dayStart].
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
                (Filter.UNKNOWN !in filters || e.phone !in leads && (e.name.isEmpty() || e.contactIds.isNotEmpty())) &&
                (Filter.TODAY !in filters || (e.lastAt ?: 0) >= dayStart) &&
                (Filter.WEEK !in filters || (e.lastAt ?: 0) >= week) &&
                (Filter.MISSED !in filters || e.missed > 0)
        }
    }
}
