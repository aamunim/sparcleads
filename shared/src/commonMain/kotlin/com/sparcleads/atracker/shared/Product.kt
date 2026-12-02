package com.sparcleads.atracker.shared

/** Product-wide constants shared by every client. */
object Product {
    const val NAME = "Admission Tracker"

    /** Institutions use this zone unless they choose another one (spec §0.2 additions). */
    const val DEFAULT_TIME_ZONE = "Asia/Dhaka"

    /** Public pages live under /i/<slug>/ (decisions D2). */
    fun publicPath(institutionSlug: String, page: String): String {
        require(SLUG.matches(institutionSlug)) { "Invalid institution slug: $institutionSlug" }
        return "/i/$institutionSlug/" + page.trimStart('/')
    }

    /** institutions.slug: 3–40 characters, lower-case letters, digits and dashes (spec §0.3 additions). */
    val SLUG = Regex("^[a-z0-9-]{3,40}$")

    /** A web address suggested from the institution's name: "Green School, Dhaka" → "green-school-dhaka". */
    fun slugFromName(name: String): String = name.lowercase()
        .replace(Regex("[^a-z0-9]+"), "-")
        .trim('-')
        .take(40)
        .trimEnd('-')
}
