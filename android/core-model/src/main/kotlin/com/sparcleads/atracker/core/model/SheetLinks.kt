package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
data class SheetFilters(
    @SerialName("stage_id") val stageId: String? = null,
    @SerialName("source_id") val sourceId: String? = null,
    /** A saved view of the Leads list, in place of a stage and a source (D336). */
    @SerialName("view_id") val viewId: String? = null
)

/** A Google Sheet that brings leads ("in") or gets them ("out"). */
@Serializable
data class SheetLink(
    val id: String,
    val direction: String = "in",
    val title: String? = null,
    val tabs: List<String> = emptyList(),
    val tab: String? = null,
    val headers: List<String> = emptyList(),
    val fields: List<String> = emptyList(),
    @SerialName("course_id") val courseId: String? = null,
    @SerialName("source_id") val sourceId: String? = null,
    @SerialName("skip_old") val skipOld: Boolean = true,
    val filters: SheetFilters = SheetFilters(),
    val columns: List<String> = emptyList(),
    val every: String = "day",
    val on: Boolean = false,
    val working: Boolean = false,
    val error: String? = null,
    @SerialName("last_run_at") val lastRunAt: String? = null,
    @SerialName("last_count") val lastCount: Int? = null,
    val waiting: Int = 0,
    @SerialName("run_as") val runAs: String? = null,
    @SerialName("leads_7d") val leads7d: Int = 0
) {
    val isIn: Boolean get() = direction == "in"

    /** error, opening, on, off */
    val state: String
        get() = when {
            error != null -> "error"
            title == null -> "opening"
            on -> "on"
            else -> "off"
        }

    companion object {
        val FIELDS = listOf("name", "phone", "alt_phone", "email", "area", "guardian_name", "guardian_phone", "course", "note", "skip")
    }
}

/** Settings → Google Sheets (`sheets_get`, D326). */
@Serializable
data class SheetLinks(
    /** The address to share a sheet with; null until the platform has its key. */
    val email: String? = null,
    @SerialName("can_export") val canExport: Boolean = false,
    val columns: List<String> = emptyList(),
    val links: List<SheetLink> = emptyList(),
    val courses: List<FbOption> = emptyList(),
    val sources: List<FbOption> = emptyList(),
    val stages: List<FbOption> = emptyList(),
    val views: List<FbOption> = emptyList()
)
