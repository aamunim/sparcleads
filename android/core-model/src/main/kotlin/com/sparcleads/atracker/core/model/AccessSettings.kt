package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull

// Settings → Students tab (§3.4 2.2) and Settings → Phone contacts access (§2.13 13.3), D264.

/** Who may use something: everyone, some roles or some people. Admins always may. */
data class WhoAccess(val mode: String = "all", val roles: List<String> = emptyList(), val userIds: List<String> = emptyList()) {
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
            "mode" to JsonPrimitive(mode),
            // the lists of the other modes are kept, so switching back does not lose them
            "roles" to JsonArray(roles.map { JsonPrimitive(it) }),
            "user_ids" to JsonArray(userIds.map { JsonPrimitive(it) })
        )
    )

    companion object {
        val MODES = listOf("all", "roles", "users")

        fun from(o: JsonObject?): WhoAccess {
            val who = o ?: JsonObject(emptyMap())
            fun ids(key: String) = (who[key] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.orEmpty()
            return WhoAccess(
                mode = (who["mode"] as? JsonPrimitive)?.contentOrNull?.takeIf { it in MODES } ?: "all",
                roles = ids("roles"),
                userIds = ids("user_ids")
            )
        }
    }
}

/** `app_settings.students`: the Students tab on or off, and who sees it. */
data class StudentsTabConfig(val enabled: Boolean = true, val who: WhoAccess = WhoAccess()) {
    fun problem(): String? = if (enabled) who.problem() else null

    fun toJson(): JsonObject = JsonObject(mapOf("enabled" to JsonPrimitive(enabled), "who" to who.toJson()))

    companion object {
        fun from(o: JsonObject): StudentsTabConfig = StudentsTabConfig(
            enabled = (o["enabled"] as? JsonPrimitive)?.booleanOrNull ?: true,
            who = WhoAccess.from(o["who"] as? JsonObject)
        )
    }
}

/** `app_settings.contacts_import`: who may make leads from the phone's contacts. */
data class ContactsAccessConfig(val who: WhoAccess = WhoAccess()) {
    fun problem(): String? = who.problem()

    fun toJson(): JsonObject = JsonObject(mapOf("who" to who.toJson()))

    companion object {
        fun from(o: JsonObject): ContactsAccessConfig = ContactsAccessConfig(WhoAccess.from(o["who"] as? JsonObject))
    }
}
