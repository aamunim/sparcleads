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

// Settings → Leads, second part (D235): lead cards (§12.6) and lead filters (§6.3).

/** `app_settings.lead_cards`: the orange "no contact" warning (0 = off) and where the papers badge starts. */
data class LeadCardsConfig(val staleDays: Int = 7, val papersFrom: String = AUTO) {
    fun toJson(): JsonObject = JsonObject(mapOf("stale_days" to JsonPrimitive(staleDays), "papers_from" to JsonPrimitive(papersFrom)))

    companion object {
        const val AUTO = "auto"
        const val ALL = "all"
        val STALE_DAYS = listOf(3, 5, 7, 10, 15, 30, 0)

        fun from(o: JsonObject) = LeadCardsConfig(
            staleDays = (o["stale_days"] as? JsonPrimitive)?.intOrNull?.takeIf { it in STALE_DAYS } ?: 7,
            papersFrom = (o["papers_from"] as? JsonPrimitive)?.contentOrNull ?: AUTO
        )

        /** "Auto": the open stage named "Partial Paper", else the first open stage containing "partial". */
        fun autoStage(stages: List<Stage>): Stage? {
            val open = stages.filter { it.isOpen && it.isActive }.sortedBy { it.sortOrder }
            return open.firstOrNull { it.name.trim().equals("Partial Paper", true) }
                ?: open.firstOrNull { it.name.contains("partial", true) || it.key.contains("partial", true) }
        }
    }
}

/**
 * "⏳ No contact for N days" (§2.4): an open lead whose last contact is at least [staleDays] days
 * old. Null when off, closed, never called (that shows "Not called yet") or recent.
 */
fun staleDaysFor(lastContactedAt: java.time.Instant?, now: java.time.Instant, staleDays: Int, open: Boolean): Int? {
    if (staleDays <= 0 || !open || lastContactedAt == null) return null
    val days = java.time.Duration.between(lastContactedAt, now).toDays().toInt()
    return days.takeIf { it >= staleDays }
}

data class FilterField(val key: String, val enabled: Boolean)

/** `app_settings.lead_filters`: every filter of the Leads filter sheet, in order, each on or off. */
data class LeadFiltersConfig(val fields: List<FilterField> = DEFAULT) {
    fun toggle(key: String) = copy(fields = fields.map { if (it.key == key) it.copy(enabled = !it.enabled) else it })

    /** Moves a filter one place up (-1) or down (+1). */
    fun move(key: String, by: Int): LeadFiltersConfig {
        val i = fields.indexOfFirst { it.key == key }
        val j = i + by
        if (i < 0 || j !in fields.indices) return this
        val list = fields.toMutableList()
        list[i] = fields[j]
        list[j] = fields[i]
        return copy(fields = list)
    }

    val noneOn: Boolean get() = fields.none { it.enabled }

    fun toJson(): JsonObject = JsonObject(
        mapOf(
            "fields" to JsonArray(
                fields.map { JsonObject(mapOf("key" to JsonPrimitive(it.key), "enabled" to JsonPrimitive(it.enabled))) }
            )
        )
    )

    companion object {
        val OFF_BY_DEFAULT = setOf("campaign", "lead_type")
        val KEYS = listOf(
            "next_call", "activity", "rating", "ai_chance", "stage", "tags", "assigned_to", "source", "branch", "department", "course",
            "campaign", "lead_type", "added", "last_contacted", "admitted", "papers", "visit", "fee", "batch",
            "not_now_reason", "contact_by", "own_fields"
        )
        val DEFAULT = KEYS.map { FilterField(it, it !in OFF_BY_DEFAULT) }

        /** Unknown keys are dropped, a repeated key is kept once, missing keys are appended (§6.3). */
        fun from(o: JsonObject): LeadFiltersConfig {
            val given = (o["fields"] as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }.mapNotNull { f ->
                val key = (f["key"] as? JsonPrimitive)?.contentOrNull?.takeIf { it in KEYS } ?: return@mapNotNull null
                FilterField(key, f.flag("enabled", true))
            }.distinctBy { it.key }
            val have = given.map { it.key }.toSet()
            return LeadFiltersConfig(given + DEFAULT.filter { it.key !in have })
        }
    }
}

/** A filter shared with everyone (Settings → Lead filters → Shared filters). */
@kotlinx.serialization.Serializable
data class SharedFilter(
    val id: String,
    val name: String,
    val owner: String? = null,
    @kotlinx.serialization.SerialName("created_at") val createdAt: String? = null
)

/** What `lead_filter_settings()` returns. */
@kotlinx.serialization.Serializable
data class LeadFilterSettings(
    val value: JsonObject = JsonObject(emptyMap()),
    val version: Int = 0,
    @kotlinx.serialization.SerialName("can_edit") val canEdit: Boolean = false,
    val shared: List<SharedFilter> = emptyList()
)
