package com.sparcleads.atracker.core.model

/**
 * The institution's renamed words in the app's own texts (§1.13, D246). The built-in words are the
 * server's `terminology_keys`; for every overridden word the app's texts get the institution's word in
 * one pass (so a renamed word is never renamed twice). English keeps the case of each match and the
 * plural; Bangla matches a word that starts after a space or punctuation and keeps what follows
 * (লিডের → ছাত্রের). "Team lead" / "টিম লিডার" stay as they are.
 */
object TermWords {
    data class Word(val en: String, val enPlural: String?, val bn: String)

    val defaults: Map<String, Word> = mapOf(
        "term.lead" to Word("Lead", "Leads", "লিড"),
        "term.applicant" to Word("Applicant", "Applicants", "আবেদনকারী"),
        "term.student" to Word("Student", "Students", "শিক্ষার্থী"),
        "term.guardian" to Word("Guardian", "Guardians", "অভিভাবক"),
        "term.counsellor" to Word("Counsellor", "Counsellors", "কাউন্সেলর"),
        "term.course" to Word("Course", "Courses", "কোর্স"),
        "term.batch" to Word("Batch", "Batches", "ব্যাচ"),
        "term.section" to Word("Section", "Sections", "সেকশন"),
        "term.branch" to Word("Branch", "Branches", "শাখা"),
        "term.roll" to Word("Roll", "Rolls", "রোল"),
        "term.stage" to Word("Stage", "Stages", "ধাপ"),
        "term.not_now" to Word("Not now", "Not now", "এখন না"),
        "term.admission" to Word("Admission", "Admissions", "ভর্তি")
    )

    class Replacer internal constructor(
        private val en: Map<String, Pair<String, String>>,
        private val bn: Map<String, Pair<String, String>>
    ) {
        private val enRegex = en.keys.sortedByDescending { it.length }.takeIf { it.isNotEmpty() }
            ?.joinToString("|", "\\b(?:", ")\\b") { Regex.escape(it) }?.let { Regex(it, RegexOption.IGNORE_CASE) }
        private val bnRegex = bn.keys.sortedByDescending { it.length }.takeIf { it.isNotEmpty() }
            ?.joinToString("|", "(?<![\\u0980-\\u09FF])(?:", ")") { Regex.escape(it) }?.let { Regex(it) }

        fun apply(text: String): String {
            var out = text
            enRegex?.let { r ->
                val source = out
                out = r.replace(source) { m ->
                    val (key, to) = en[m.value.lowercase()] ?: return@replace m.value
                    val before = source.substring(0, m.range.first).lowercase()
                    if (key == "term.lead" && before.endsWith("team ")) m.value else withCase(m.value, to)
                }
            }
            bnRegex?.let { r ->
                val source = out
                out = r.replace(source) { m ->
                    val (key, to) = bn[m.value] ?: return@replace m.value
                    val after = source.substring(m.range.last + 1)
                    val before = source.substring(0, m.range.first)
                    if (key == "term.lead" && (after.startsWith("ার") || before.endsWith("টিম "))) m.value else to
                }
            }
            return out
        }

        private fun withCase(match: String, to: String): String = when {
            match.length > 1 && match == match.uppercase() -> to.uppercase()
            match.first().isUpperCase() -> to.replaceFirstChar { it.uppercase() }
            else -> to.replaceFirstChar { it.lowercase() }
        }
    }

    /** The replacer for these words, or null when the institution renamed nothing. */
    fun replacer(terms: Map<String, TermValue>): Replacer? {
        val en = mutableMapOf<String, Pair<String, String>>()
        val bn = mutableMapOf<String, Pair<String, String>>()
        terms.forEach { (key, t) ->
            val d = defaults[key] ?: return@forEach
            if (!t.overridden) return@forEach
            val enNew = t.en.trim()
            if (enNew.isNotEmpty() && enNew != d.en) en[d.en.lowercase()] = key to enNew
            val plNew = (t.enPlural ?: "").trim().ifEmpty { if (enNew != d.en) enNew + "s" else "" }
            if (d.enPlural != null && plNew.isNotEmpty() && plNew != d.enPlural && d.enPlural != d.en) {
                en[d.enPlural.lowercase()] = key to plNew
            }
            val bnNew = t.bn.trim()
            if (bnNew.isNotEmpty() && bnNew != d.bn) bn[d.bn] = key to bnNew
        }
        return if (en.isEmpty() && bn.isEmpty()) null else Replacer(en, bn)
    }
}
