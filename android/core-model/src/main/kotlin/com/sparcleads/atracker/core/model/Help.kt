package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** The `help` setting (§1.32.10). */
@Serializable
data class HelpSettings(
    @SerialName("tours_on") val toursOn: Boolean = true,
    @SerialName("practice_on") val practiceOn: Boolean = true,
    @SerialName("practice_checklist_on") val checklistOn: Boolean = true,
    @SerialName("show_tips") val showTips: Boolean = true
)

/** A platform help article (§1.32.6). */
@Serializable
data class HelpArticle(
    val key: String,
    @SerialName("title_en") val titleEn: String,
    @SerialName("title_bn") val titleBn: String,
    @SerialName("body_en") val bodyEn: String = "",
    @SerialName("body_bn") val bodyBn: String = "",
    val category: String = "getting_started",
    val tags: List<String> = emptyList(),
    @SerialName("video_url") val videoUrl: String? = null
) {
    fun title(bangla: Boolean) = if (bangla) titleBn else titleEn
    fun body(bangla: Boolean) = if (bangla) bodyBn.ifBlank { bodyEn } else bodyEn.ifBlank { bodyBn }
}

/** A short tip that can point to an article. */
@Serializable
data class HelpTip(
    @SerialName("tip_key") val key: String,
    @SerialName("title_en") val titleEn: String,
    @SerialName("title_bn") val titleBn: String,
    @SerialName("body_en") val bodyEn: String,
    @SerialName("body_bn") val bodyBn: String,
    @SerialName("article_key") val articleKey: String? = null
) {
    fun title(bangla: Boolean) = if (bangla) titleBn else titleEn
    fun body(bangla: Boolean) = if (bangla) bodyBn else bodyEn
}

@Serializable
data class TourStep(
    val anchor: String = "",
    @SerialName("title_en") val titleEn: String,
    @SerialName("title_bn") val titleBn: String,
    @SerialName("body_en") val bodyEn: String,
    @SerialName("body_bn") val bodyBn: String
) {
    fun title(bangla: Boolean) = if (bangla) titleBn else titleEn
    fun body(bangla: Boolean) = if (bangla) bodyBn else bodyEn
}

/** A guided tour; seen per version, so a changed tour shows again (§1.32.3). */
@Serializable
data class HelpTour(val key: String, val screen: String? = null, val version: Int = 1, val steps: List<TourStep> = emptyList()) {
    val seenKey: String get() = "tour:$key:$version"
}

/** The institution's own help page ("Our fee rules"). */
@Serializable
data class HelpNote(
    val id: String,
    @SerialName("title_en") val titleEn: String,
    @SerialName("title_bn") val titleBn: String,
    @SerialName("body_en") val bodyEn: String = "",
    @SerialName("body_bn") val bodyBn: String = "",
    val roles: List<String> = emptyList(),
    val status: String = "published"
) {
    fun title(bangla: Boolean) = if (bangla) titleBn else titleEn
    fun body(bangla: Boolean) = if (bangla) bodyBn.ifBlank { bodyEn } else bodyEn.ifBlank { bodyBn }
}

/** `help_bundle()`: everything the Help screen and the tours need. */
@Serializable
data class HelpBundle(
    val settings: HelpSettings = HelpSettings(),
    val articles: List<HelpArticle> = emptyList(),
    val tips: List<HelpTip> = emptyList(),
    val tours: List<HelpTour> = emptyList(),
    val notes: List<HelpNote> = emptyList(),
    val seen: List<String> = emptyList()
) {
    /** The tour to show on a screen the first time, or null when it was seen, is off or has no steps. */
    fun tourFor(screen: String): HelpTour? =
        tours.firstOrNull { it.screen == screen && it.steps.isNotEmpty() && it.seenKey !in seen }?.takeIf { settings.toursOn }

    /** Articles whose title, body or tags hold every word of the query (any case, either language). */
    fun search(query: String): List<HelpArticle> {
        val words = query.trim().lowercase().split(Regex("\\s+")).filter { it.isNotEmpty() }
        if (words.isEmpty()) return articles
        return articles.filter { a ->
            val text = listOf(a.titleEn, a.titleBn, a.bodyEn, a.bodyBn, a.tags.joinToString(" ")).joinToString(" ").lowercase()
            words.all { it in text }
        }
    }

    companion object {
        val categories = listOf(
            "getting_started", "leads", "calls", "follow_ups", "admission", "fees", "reports", "settings", "troubleshooting"
        )
    }
}

/** `practice_status()` (D245). */
@Serializable
data class PracticeStatus(
    @SerialName("in_practice") val inPractice: Boolean = false,
    val available: Boolean = false,
    @SerialName("checklist_on") val checklistOn: Boolean = true,
    @SerialName("live_id") val liveId: String? = null,
    @SerialName("live_name") val liveName: String? = null,
    @SerialName("live_name_bn") val liveNameBn: String? = null,
    /** task → when it was done. */
    val tasks: Map<String, String> = emptyMap(),
    @SerialName("my_leads") val myLeads: Int = 0
) {
    val done: Int get() = TASKS.count { it in tasks }

    companion object {
        val TASKS = listOf("call_new_lead", "set_next_call", "move_to_visit", "mark_not_now")
    }
}
