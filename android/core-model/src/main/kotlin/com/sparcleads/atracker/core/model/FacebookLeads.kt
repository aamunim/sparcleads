package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** One question of a Facebook lead form. */
@Serializable
data class FbQuestion(val key: String = "", val label: String? = null, val type: String? = null)

@Serializable
data class FbForm(
    val id: String,
    val name: String = "",
    val on: Boolean = true,
    val questions: List<FbQuestion> = emptyList(),
    /** Question key to lead field; a question that is not here goes where Facebook's usual name says, else to the note. */
    val map: Map<String, String> = emptyMap(),
    @SerialName("course_id") val courseId: String? = null,
    @SerialName("campaign_id") val campaignId: String? = null,
    @SerialName("leads_7d") val leads7d: Int = 0
) {
    fun fieldOf(q: FbQuestion): String = map[q.key] ?: usual(q)

    companion object {
        val FIELDS = listOf("name", "phone", "alt_phone", "email", "area", "guardian_name", "guardian_phone", "note", "skip")

        fun usual(q: FbQuestion): String = when (q.key.lowercase()) {
            "full_name", "first_name", "last_name" -> "name"
            "phone_number", "phone" -> "phone"
            "email" -> "email"
            "city" -> "area"
            else -> "note"
        }
    }
}

@Serializable
data class FbPage(
    val id: String,
    val name: String = "",
    val subscribed: Boolean = false,
    val working: Boolean = false,
    val removing: Boolean = false,
    val error: String? = null,
    @SerialName("last_lead_at") val lastLeadAt: String? = null,
    val failed: Int = 0,
    val forms: List<FbForm> = emptyList()
) {
    /** removing, broken, working, ready */
    val state: String
        get() = when {
            removing -> "removing"
            error != null -> "broken"
            working || !subscribed -> "working"
            else -> "ready"
        }
}

@Serializable
data class FbPageChoice(val id: String, val name: String = "", val taken: Boolean = false)

@Serializable
data class FbOption(val id: String, val name: String = "")

/** Settings → Facebook leads (`facebook_get`, D325). */
@Serializable
data class FacebookLeads(
    val pages: List<FbPage> = emptyList(),
    val courses: List<FbOption> = emptyList(),
    val campaigns: List<FbOption> = emptyList()
)
