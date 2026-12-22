package com.sparcleads.atracker.core.model

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject

/** What the sign-in-by-SMS function answers (D313). [error]: bad_number, wait, too_many, wrong, expired or server. */
@Serializable
data class OtpAnswer(val ok: Boolean = false, val error: String? = null, val wait: Int? = null, val session: JsonObject? = null)

object OtpCode {
    const val LENGTH = 6

    /** Only digits, Bangla ones as English, at most six. */
    fun clean(text: String): String = digits(text).take(LENGTH)

    /** A Bangladeshi mobile, with or without 88 in front. */
    fun isMobile(text: String): Boolean = MOBILE.matches(digits(text))

    private fun digits(text: String) = text.mapNotNull { c -> Character.digit(c, 10).takeIf { it >= 0 } }.joinToString("")

    private val MOBILE = Regex("(88)?01[3-9][0-9]{8}")
}
