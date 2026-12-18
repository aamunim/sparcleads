package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull

// Settings → Leads, first part (D234): the pipeline board (§2.7) and campus visits (§2.43 §10.1).

private fun JsonObject.flag(key: String, default: Boolean) = (this[key] as? JsonPrimitive)?.booleanOrNull ?: default
private fun JsonObject.ids(key: String): List<String> =
    (this[key] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.orEmpty()

/** `app_settings.board`: on or off, the Admitted / Not Now columns, and who may use the board. */
data class BoardConfig(
    val enabled: Boolean = true,
    val closedColumns: Boolean = true,
    val mode: String = "all",
    val roles: List<String> = emptyList(),
    val userIds: List<String> = emptyList()
) {
    fun toggleRole(key: String) = copy(roles = if (key in roles) roles - key else roles + key)

    fun toggleUser(id: String) = copy(userIds = if (id in userIds) userIds - id else userIds + id)

    /** "roles" or "users" with nobody picked; null when it can be saved. */
    fun problem(): String? = when {
        mode == "roles" && roles.isEmpty() -> "roles"
        mode == "users" && userIds.isEmpty() -> "users"
        else -> null
    }

    fun toJson(): JsonObject = JsonObject(
        mapOf(
            "enabled" to JsonPrimitive(enabled),
            "closed_columns" to JsonPrimitive(closedColumns),
            "who" to JsonObject(
                mapOf(
                    "mode" to JsonPrimitive(mode),
                    // the lists of the other modes are kept, so switching back does not lose them
                    "roles" to JsonArray(roles.map { JsonPrimitive(it) }),
                    "user_ids" to JsonArray(userIds.map { JsonPrimitive(it) })
                )
            )
        )
    )

    companion object {
        val MODES = listOf("all", "roles", "users")

        fun from(o: JsonObject): BoardConfig {
            val who = o["who"] as? JsonObject ?: JsonObject(emptyMap())
            return BoardConfig(
                enabled = o.flag("enabled", true),
                closedColumns = o.flag("closed_columns", true),
                mode = (who["mode"] as? JsonPrimitive)?.contentOrNull?.takeIf { it in MODES } ?: "all",
                roles = who.ids("roles"),
                userIds = who.ids("user_ids")
            )
        }
    }
}

/** `app_settings.campus_visit`: on or off, Visited moves to Interested, the call after "didn't come" (null = none). */
data class VisitConfig(val enabled: Boolean = true, val visitedMovesToInterested: Boolean = true, val missedDays: Int? = 1) {
    fun toJson(): JsonObject = JsonObject(
        mapOf(
            "enabled" to JsonPrimitive(enabled),
            "visited_moves_to_interested" to JsonPrimitive(visitedMovesToInterested),
            "missed_follow_up_days" to (missedDays?.let { JsonPrimitive(it) } ?: JsonNull)
        )
    )

    companion object {
        /** The choices the server accepts; null = "Don't set a call". */
        val MISSED_DAYS = listOf(1, 2, 3, 7, null)

        fun from(o: JsonObject): VisitConfig {
            val days = o["missed_follow_up_days"]
            return VisitConfig(
                enabled = o.flag("enabled", true),
                visitedMovesToInterested = o.flag("visited_moves_to_interested", true),
                missedDays = when {
                    days == null -> 1
                    days is JsonNull -> null
                    else -> (days as? JsonPrimitive)?.intOrNull?.takeIf { it in listOf(1, 2, 3, 7) } ?: 1
                }
            )
        }
    }
}
