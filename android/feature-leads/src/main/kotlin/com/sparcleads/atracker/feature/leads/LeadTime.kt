package com.sparcleads.atracker.feature.leads

import com.sparcleads.atracker.core.model.NextCall
import com.sparcleads.atracker.core.model.NextCallGroup
import java.time.Instant
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** Times on lead cards and the lead page, in the institution's time zone (§2.4, §0.2 additions). */
object LeadTime {
    private val dayFormat = DateTimeFormatter.ofPattern("d MMM", Locale.ENGLISH)
    private val dayTimeFormat = DateTimeFormatter.ofPattern("d MMM, h:mm a", Locale.ENGLISH)

    /** Accepts ISO-8601 with an offset and the "2026-12-01 10:00:00+00" form Postgres sends. */
    fun parse(text: String?): Instant? {
        if (text.isNullOrBlank()) return null
        var t = text.trim().replace(' ', 'T')
        if (Regex("[+-]\\d\\d$").containsMatchIn(t)) t += ":00"
        return runCatching { OffsetDateTime.parse(t).toInstant() }.getOrNull()
            ?: runCatching { Instant.parse(t) }.getOrNull()
    }

    fun group(nextFollowUpAt: String?, now: Instant, zone: ZoneId): NextCallGroup {
        val due = parse(nextFollowUpAt)
        return NextCall.group(
            dueEpochDay = due?.atZone(zone)?.toLocalDate()?.toEpochDay(),
            todayEpochDay = now.atZone(zone).toLocalDate().toEpochDay(),
            overdue = due != null && due.isBefore(now)
        )
    }

    fun day(text: String?, zone: ZoneId): String? = parse(text)?.atZone(zone)?.format(dayFormat)

    fun dayTime(text: String?, zone: ZoneId): String? = parse(text)?.atZone(zone)?.format(dayTimeFormat)
}
