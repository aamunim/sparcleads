package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject

// A platform announcement shown on Home (§8.4.7).
@Serializable
data class Announcement(
    val id: String = "",
    @SerialName("title_en") val titleEn: String = "",
    @SerialName("title_bn") val titleBn: String = "",
    @SerialName("body_en") val bodyEn: String = "",
    @SerialName("body_bn") val bodyBn: String = "",
    /** info, warning or critical (critical can't be dismissed). */
    val severity: String = "info",
    @SerialName("button_label") val buttonLabel: String? = null,
    @SerialName("button_url") val buttonUrl: String? = null
) {
    fun title(bangla: Boolean): String = if (bangla) titleBn.ifBlank { titleEn } else titleEn
    fun body(bangla: Boolean): String = if (bangla) bodyBn.ifBlank { bodyEn } else bodyEn
    val canDismiss: Boolean get() = severity != "critical"

    /** An in-app route ("/plan" → "plan"), or null for a web address or nothing. */
    val appRoute: String? get() = buttonUrl?.takeIf { it.startsWith("/") }?.let {
        NoticeRoute.destination(buildJsonObject { put("route", JsonPrimitive(it)) })
    }

    /** A web address to open in the browser. */
    val webUrl: String? get() = buttonUrl?.takeIf { it.startsWith("https://") }
}
