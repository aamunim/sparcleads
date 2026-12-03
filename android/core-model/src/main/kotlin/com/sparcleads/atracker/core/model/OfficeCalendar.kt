package com.sparcleads.atracker.core.model

import java.time.LocalDate
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
data class Holiday(
    val id: String,
    val name: String,
    @SerialName("start_date") val startDate: String,
    @SerialName("end_date") val endDate: String,
    val kind: String = "closed",
    val opens: String? = null,
    val closes: String? = null,
    @SerialName("is_active") val isActive: Boolean = true
) {
    val start: LocalDate get() = LocalDate.parse(startDate)
    val end: LocalDate get() = LocalDate.parse(endDate)
    fun covers(day: LocalDate) = !day.isBefore(start) && !day.isAfter(end)
}

/** Working days (ISO 1 = Mon … 7 = Sun), office hours and holidays (§2.46). */
@Serializable
data class OfficeCalendar(
    @SerialName("working_days") val workingDays: List<Int> = listOf(1, 2, 3, 4, 6, 7),
    val opens: String = "09:00",
    val closes: String = "18:00",
    @SerialName("time_zone") val timeZone: String? = null,
    val holidays: List<Holiday> = emptyList()
) {
    /** The active closed holiday on this day, if any. */
    fun holidayOn(day: LocalDate): Holiday? = holidays.firstOrNull { it.isActive && it.kind == "closed" && it.covers(day) }

    fun isClosed(day: LocalDate): Boolean = day.dayOfWeek.value !in workingDays || holidayOn(day) != null

    /** This day, or the first open day after it (at most 90 days on; then the day itself). */
    fun nextOpen(day: LocalDate): LocalDate {
        if (workingDays.isEmpty()) return day
        var d = day
        repeat(90) {
            if (!isClosed(d)) return d
            d = d.plusDays(1)
        }
        return day
    }

    /** Checks of the settings card: at least one day, HH:MM, closing after opening. Null when fine. */
    fun problem(): String? = when {
        workingDays.isEmpty() -> "days"
        !HHMM.matches(opens) || !HHMM.matches(closes) -> "format"
        closes <= opens -> "order"
        else -> null
    }

    companion object {
        private val HHMM = Regex("^([01][0-9]|2[0-3]):[0-5][0-9]$")
    }
}

/** What saving a holiday answers: an overlapping holiday and the next calls and visits already on it. */
@Serializable
data class HolidaySaved(val id: String, val overlaps: String? = null, @SerialName("follow_ups") val followUps: Int = 0, val visits: Int = 0)
