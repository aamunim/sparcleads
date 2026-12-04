package com.sparcleads.atracker.feature.notifications

import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** How a notice's time reads in the inbox (§1.15 §3.4): "now", "N min ago", "N h ago", else a date. */
sealed interface NoticeTime {
    data object Now : NoticeTime
    data class Minutes(val n: Int) : NoticeTime
    data class Hours(val n: Int) : NoticeTime
    data class Date(val text: String) : NoticeTime
}

object NoticeFormat {
    private val leadingSymbols = Regex("^[^\\p{L}\\p{N}]+")
    private val dateFormat = DateTimeFormatter.ofPattern("d MMM", Locale.ENGLISH)

    fun time(createdAt: String, now: Instant, zone: ZoneId = ZoneId.of("Asia/Dhaka")): NoticeTime {
        val at = runCatching { Instant.parse(normalise(createdAt)) }.getOrElse { return NoticeTime.Date(createdAt) }
        val minutes = Duration.between(at, now).toMinutes()
        return when {
            minutes < 1 -> NoticeTime.Now
            minutes < 60 -> NoticeTime.Minutes(minutes.toInt())
            minutes < 24 * 60 -> NoticeTime.Hours((minutes / 60).toInt())
            else -> NoticeTime.Date(at.atZone(zone).format(dateFormat))
        }
    }

    /** The day a notice came, in [zone]; null when the time cannot be read. */
    fun day(createdAt: String, zone: ZoneId = ZoneId.of("Asia/Dhaka")): java.time.LocalDate? =
        runCatching { Instant.parse(normalise(createdAt)).atZone(zone).toLocalDate() }.getOrNull()

    /** Titles are shown without a leading emoji or symbol (§1.15 §3.4). */
    fun title(title: String): String = title.replace(leadingSymbols, "").ifBlank { title }

    /** Postgres gives "2026-12-01 10:00:00.123+00"; Instant.parse needs ISO-8601. */
    private fun normalise(s: String): String {
        var t = s.trim().replace(' ', 'T')
        if (t.endsWith("+00")) t = t.dropLast(3) + "Z"
        if (Regex("[+-]\\d\\d$").containsMatchIn(t)) t += ":00"
        return t
    }
}
