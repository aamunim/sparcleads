package com.sparcleads.atracker.shared

/** One word in both languages; null = not overridden in that language. */
data class TermText(val en: String?, val enPlural: String?, val bn: String?)

/**
 * UI text fallback on the device (spec §1.31):
 * 1. the institution's override in the person's language;
 * 2. the built-in word in the person's language;
 * 3. the institution's override in the other language;
 * 4. the built-in English word. A key name never shows.
 */
object Terms {
    fun resolve(builtIn: TermText, override: TermText?, language: String, plural: Boolean = false): String {
        fun pick(t: TermText?, lang: String): String? = when (lang) {
            "bn" -> t?.bn
            else -> if (plural) t?.enPlural ?: t?.en else t?.en
        }?.takeIf { it.isNotBlank() }
        val other = if (language == "bn") "en" else "bn"
        return pick(override, language)
            ?: pick(builtIn, language)
            ?: pick(override, other)
            ?: pick(builtIn, "en")
            ?: ""
    }
}
