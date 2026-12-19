package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull

// Settings → Team (D248): double-call warning (§2.39), call lock (§2.40) and which notifications
// send (§1.15). The settings exist on the server since 1-E; these models only read and write them.

private fun JsonObject.on(key: String, default: Boolean) = (this[key] as? JsonPrimitive)?.booleanOrNull ?: default
private fun JsonObject.num(key: String) = (this[key] as? JsonPrimitive)?.intOrNull
private fun JsonObject.word(key: String) = (this[key] as? JsonPrimitive)?.contentOrNull

/** The `double_call` setting. Defaults are the server's. Unknown keys are kept. */
data class DoubleCallConfig(
    val enabled: Boolean = true,
    val minutes: Int = 30,
    val countAttempts: Boolean = false,
    val countNotes: Boolean = true,
    val countWhatsapp: Boolean = false,
    val own: Boolean = false,
    val logAnyway: Boolean = true,
    val rest: JsonObject = JsonObject(emptyMap())
) {
    fun toJson() = JsonObject(
        rest + mapOf(
            "enabled" to JsonPrimitive(enabled),
            "minutes" to JsonPrimitive(minutes.coerceIn(1, 1440)),
            "count_attempts" to JsonPrimitive(countAttempts),
            "count_notes" to JsonPrimitive(countNotes),
            "count_whatsapp" to JsonPrimitive(countWhatsapp),
            "own" to JsonPrimitive(own),
            "log_anyway" to JsonPrimitive(logAnyway)
        )
    )

    companion object {
        val MINUTES = listOf(10, 15, 30, 60, 120)

        fun from(o: JsonObject) = DoubleCallConfig(
            enabled = o.on("enabled", true),
            minutes = o.num("minutes") ?: 30,
            countAttempts = o.on("count_attempts", false),
            countNotes = o.on("count_notes", true),
            countWhatsapp = o.on("count_whatsapp", false),
            own = o.on("own", false),
            logAnyway = o.on("log_anyway", true),
            rest = o
        )
    }
}

/** The `call_lock` setting. */
data class CallLockConfig(
    val enabled: Boolean = true,
    val mode: String = "block",
    val minutes: Int = 15,
    val override: String = "admin",
    val whatsapp: Boolean = false,
    val cards: Boolean = true,
    val rest: JsonObject = JsonObject(emptyMap())
) {
    fun toJson() = JsonObject(
        rest + mapOf(
            "enabled" to JsonPrimitive(enabled),
            "mode" to JsonPrimitive(mode),
            "minutes" to JsonPrimitive(minutes.coerceIn(3, 60)),
            "override" to JsonPrimitive(override),
            "whatsapp" to JsonPrimitive(whatsapp),
            "cards" to JsonPrimitive(cards)
        )
    )

    companion object {
        val MODES = listOf("block", "warn")
        val OVERRIDES = listOf("none", "admin", "admin_tl")
        val MINUTES = listOf(10, 15, 20, 30)

        fun from(o: JsonObject) = CallLockConfig(
            enabled = o.on("enabled", true),
            mode = o.word("mode")?.takeIf { it in MODES } ?: "block",
            minutes = o.num("minutes") ?: 15,
            override = o.word("override")?.takeIf { it in OVERRIDES } ?: "admin",
            whatsapp = o.on("whatsapp", false),
            cards = o.on("cards", true),
            rest = o
        )
    }
}

/** One row of `notification_kinds` (platform list). */
@Serializable
data class NotificationKind(
    val key: String,
    @SerialName("group_key") val groupKey: String,
    val switchable: Boolean = true,
    val sort: Int = 0,
    @SerialName("title_en") val titleEn: String,
    @SerialName("title_bn") val titleBn: String
)

/** The `notifications` setting: kinds switched off for everyone (missing = on). */
data class NotificationsConfig(val kinds: Map<String, Boolean> = emptyMap(), val rest: JsonObject = JsonObject(emptyMap())) {
    fun isOn(key: String) = kinds[key] ?: true

    fun with(key: String, on: Boolean) = copy(kinds = kinds + (key to on))

    fun offCount(list: List<NotificationKind>) = list.count { it.switchable && !isOn(it.key) }

    fun toJson() = JsonObject(rest + ("kinds" to JsonObject(kinds.mapValues { JsonPrimitive(it.value) })))

    companion object {
        val GROUPS = listOf("leads", "handover", "admission", "system")

        /** The screen group of a kind; smaller groups (feedback, exports, branding …) show under system. */
        fun groupOf(k: NotificationKind) = k.groupKey.takeIf { it in GROUPS } ?: "system"

        fun from(o: JsonObject) = NotificationsConfig(
            kinds = (o["kinds"] as? JsonObject)?.mapNotNull { (k, v) ->
                (v as? JsonPrimitive)?.booleanOrNull?.let { k to it }
            }?.toMap().orEmpty(),
            rest = o
        )
    }
}

/** The `web` setting (§9.5, D250): who may use the website besides admins. */
data class WebAccessConfig(
    val enabled: Boolean = true,
    val mode: String = "roles",
    val roles: List<String> = listOf("team_leader"),
    val userIds: List<String> = emptyList()
) {
    /** "Some roles" / "Some people" need at least one pick. */
    val problem: Boolean get() = enabled && ((mode == "roles" && roles.isEmpty()) || (mode == "users" && userIds.isEmpty()))

    fun toggleRole(key: String) = copy(roles = if (key in roles) roles - key else roles + key)

    fun toggleUser(id: String) = copy(userIds = if (id in userIds) userIds - id else userIds + id)

    fun toJson() = JsonObject(
        mapOf(
            "enabled" to JsonPrimitive(enabled),
            "who" to JsonObject(
                mapOf(
                    "mode" to JsonPrimitive(mode),
                    "roles" to JsonArray(roles.distinct().map { JsonPrimitive(it) }),
                    "user_ids" to JsonArray(userIds.distinct().map { JsonPrimitive(it) })
                )
            )
        )
    )

    companion object {
        val MODES = listOf("everyone", "roles", "users")

        fun from(o: JsonObject): WebAccessConfig {
            val who = o["who"] as? JsonObject ?: JsonObject(emptyMap())
            fun list(k: String) = (who[k] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }
            return WebAccessConfig(
                enabled = o.on("enabled", true),
                mode = who.word("mode")?.takeIf { it in MODES } ?: "roles",
                roles = list("roles") ?: listOf("team_leader"),
                userIds = list("user_ids").orEmpty()
            )
        }
    }
}

/** `web_access_info()`: is the website add-on on, and may I use it. */
@Serializable
data class WebAccessInfo(@SerialName("web_enabled") val webEnabled: Boolean = false, val allowed: Boolean = false)
