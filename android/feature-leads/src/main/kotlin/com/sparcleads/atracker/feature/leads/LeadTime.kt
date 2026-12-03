package com.sparcleads.atracker.feature.leads

import com.sparcleads.atracker.core.model.NextCall
import com.sparcleads.atracker.core.model.NextCallGroup
import com.sparcleads.atracker.core.model.OfficeCalendar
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

    /**
     * A local day [days] from today at [hour]:00, as an instant (institution time zone). A later day
     * that is a day off or a holiday moves to the next open day (§2.46).
     */
    fun at(now: Instant, zone: ZoneId, days: Long, hour: Int): Instant {
        val day = now.atZone(zone).toLocalDate().plusDays(days)
        val open = if (days > 0) OfficeDays.calendar.nextOpen(day) else day
        return open.atTime(hour, 0).atZone(zone).toInstant()
    }

    /** MoveStageSheet date chips (§2.25 A1.3): tomorrow, in 2 days, next week, each 11 am. */
    fun stageDateChips(now: Instant, zone: ZoneId): List<Pair<Preset, Instant>> = listOf(
        Preset.TOMORROW to at(now, zone, 1, 11),
        Preset.IN_2_DAYS to at(now, zone, 2, 11),
        Preset.NEXT_WEEK to at(now, zone, 7, 11)
    )

    /** Next-call chips: in an hour, this evening (before 5 pm only), tomorrow, in 3 days, next week at 10 am. */
    fun nextCallChips(now: Instant, zone: ZoneId): List<Pair<Preset, Instant>> = buildList {
        add(Preset.IN_1_HOUR to now.plusSeconds(3600))
        if (now.atZone(zone).hour < 17) add(Preset.THIS_EVENING to at(now, zone, 0, 18))
        add(Preset.TOMORROW to at(now, zone, 1, 10))
        add(Preset.IN_3_DAYS to at(now, zone, 3, 10))
        add(Preset.NEXT_WEEK to at(now, zone, 7, 10))
    }

    /** Not Now "try again" chips (§2.25 A1.5): 1, 3 or 6 months later at 10:00 local. */
    fun tryAgain(now: Instant, zone: ZoneId, months: Long): Instant =
        now.atZone(zone).toLocalDate().plusMonths(months).atTime(10, 0).atZone(zone).toInstant()

    enum class Preset { IN_1_HOUR, IN_2_HOURS, THIS_EVENING, TOMORROW, IN_2_DAYS, IN_3_DAYS, NEXT_WEEK }

    /** "In 2 hours" is offered only when it is still today and before 20:00 (§2.38.3). */
    fun inTwoHours(now: Instant, zone: ZoneId): Instant? {
        val at = now.plusSeconds(7200)
        val local = at.atZone(zone)
        return at.takeIf { local.toLocalDate() == now.atZone(zone).toLocalDate() && local.hour < 20 }
    }

    /** The Call result sheet's next-call chips: in 2 hours (when offered), tomorrow, in 3 days, next week at 10:00. */
    fun afterCallChips(now: Instant, zone: ZoneId): List<Pair<Preset, Instant>> = buildList {
        inTwoHours(now, zone)?.let { add(Preset.IN_2_HOURS to it) }
        add(Preset.TOMORROW to at(now, zone, 1, 10))
        add(Preset.IN_3_DAYS to at(now, zone, 3, 10))
        add(Preset.NEXT_WEEK to at(now, zone, 7, 10))
    }

    /** The default next call for an outcome (§2.38.3 table); null = no next call. */
    fun defaultAfterCall(outcome: String, now: Instant, zone: ZoneId): Instant? = when (outcome) {
        "wrong_number" -> null
        "call_back", "busy", "no_answer" -> inTwoHours(now, zone) ?: at(now, zone, 1, 10)
        "switched_off" -> at(now, zone, 1, 10)
        else -> at(now, zone, 3, 10)
    }

    /**
     * Hand-over task "Today" (§2.16.3): 6 PM, or when that is less than an hour away, at least an
     * hour from now rounded up to :00 or :30.
     */
    fun handoverToday(now: Instant, zone: ZoneId): Instant {
        val six = at(now, zone, 0, 18)
        if (!six.isBefore(now.plusSeconds(3600))) return six
        val soon = now.plusSeconds(3600).atZone(zone).withSecond(0).withNano(0)
        val up = when {
            soon.minute == 0 || soon.minute == 30 -> soon
            soon.minute < 30 -> soon.withMinute(30)
            else -> soon.withMinute(0).plusHours(1)
        }
        return up.toInstant()
    }

    /** Hand-over task "Tomorrow": 11 AM. */
    fun handoverTomorrow(now: Instant, zone: ZoneId): Instant = at(now, zone, 1, 11)
}

/** The institution's working days and holidays, loaded when the leads area opens (§2.46, D127). */
object OfficeDays {
    @Volatile
    var calendar: OfficeCalendar = OfficeCalendar()
}
