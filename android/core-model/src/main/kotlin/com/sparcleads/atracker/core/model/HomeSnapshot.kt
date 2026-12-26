package com.sparcleads.atracker.core.model

import kotlinx.serialization.Serializable

/**
 * What Home showed last time, kept on the phone so the next open shows it at once and then
 * refreshes (D224). [savedAt] is epoch milliseconds.
 */
@Serializable
data class HomeSnapshot(
    val savedAt: Long,
    val due: DueCalls? = null,
    val visits: List<TodayVisit>? = null,
    val studentsTab: Boolean = false,
    val students: StudentsSummary? = null,
    val discounts: Int = 0,
    val approvals: Int = 0,
    val canSms: Boolean = false,
    val today: HomeSummary? = null,
    val month: ReportSummary? = null,
    val credits: CreditStatus? = null,
    val supervisorOn: Boolean = false,
    val unread: Int = 0,
    /** Settings → Branding: "Show a greeting" (D393). */
    val greeting: Boolean = true
) {
    companion object {
        /** An older snapshot is not shown: a day-old "calls due" would mislead. */
        const val MAX_AGE_MS = 12L * 60 * 60 * 1000

        fun usable(s: HomeSnapshot?, now: Long): HomeSnapshot? = s?.takeIf { now - it.savedAt in 0 until MAX_AGE_MS }
    }
}
