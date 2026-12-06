package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

// Configuration history, diff and rollback, and promoting practice changes to live (§8.2 items 2–3).

@Serializable
data class ConfigVersionRow(
    val id: String = "",
    val kind: String = "",
    @SerialName("object_key") val objectKey: String = "",
    val version: Int = 0,
    val status: String = "published",
    val label: String? = null,
    val by: String? = null,
    @SerialName("by_platform") val byPlatform: Boolean = false,
    val at: String? = null,
    @SerialName("can_roll_back") val canRollBack: Boolean = false
)

@Serializable
data class ConfigChange(val field: String? = null, val before: JsonElement? = null, val after: JsonElement? = null)

@Serializable
data class ConfigPartChange(val part: String = "", val changes: List<ConfigChange> = emptyList())

@Serializable
data class PackPartDiff(val added: List<String> = emptyList(), val changed: List<PackChangedRow> = emptyList(), val same: Int = 0) {
    val count: Int get() = added.size + changed.size
}

@Serializable
data class PackChangedRow(val key: String = "", val fields: List<String> = emptyList())

object ConfigText {
    /** "settings:ai" → "ai"; other kinds stay. */
    fun objectName(kind: String): String = kind.substringAfter(':')

    /** A JSON value in one short line for the diff. */
    fun short(v: JsonElement?, max: Int = 80): String {
        val s = when (v) {
            null -> "—"
            is JsonPrimitive -> v.content
            else -> v.toString()
        }
        return if (s.length > max) s.take(max - 1) + "…" else s
    }

    /** A pack apply's diff is per part; any other version's diff is a list of fields. */
    fun isPartDiff(diff: List<JsonObject>): Boolean = diff.firstOrNull()?.containsKey("part") == true
}
