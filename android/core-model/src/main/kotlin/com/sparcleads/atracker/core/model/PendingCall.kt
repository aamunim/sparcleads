package com.sparcleads.atracker.core.model

/**
 * A call placed from a lead page and not yet written down (D276). It lives outside the screen so the
 * result sheet still opens when the app comes back after the screen was lost (app lock, a fresh
 * sign-in, or the phone closing the app while the call was on).
 */
data class PendingCall(
    val leadId: String,
    val number: String?,
    val startedAt: Long,
    val left: Boolean,
    /** Where the call was placed: "lead" (the lead page) or "list" (the Leads list or board, D281). */
    val source: String = SOURCE_LEAD
) {
    /** The app went away for the call and came back: time to ask for the result. */
    fun ready(now: Long): Boolean = left && !expired(now)

    /** Too old to ask about (the person never came back to the app in time). */
    fun expired(now: Long): Boolean = now - startedAt > MAX_AGE_MS || now < startedAt - 60_000

    /** Seconds away from the app: the estimate when the phone's call log cannot say. */
    fun secondsAway(now: Long): Int = ((now - startedAt) / 1000).coerceIn(0, Int.MAX_VALUE.toLong()).toInt()

    companion object {
        const val MAX_AGE_MS = 3 * 60 * 60 * 1000L
        const val SOURCE_LEAD = "lead"
        const val SOURCE_LIST = "list"

        /** The same number when the last 10 digits match (so +880, 880 and 0 prefixes agree). */
        fun sameNumber(a: String?, b: String?): Boolean {
            val x = a?.filter { it.isDigit() }?.takeLast(10) ?: return false
            val y = b?.filter { it.isDigit() }?.takeLast(10) ?: return false
            return x.length >= 7 && x == y
        }
    }
}
