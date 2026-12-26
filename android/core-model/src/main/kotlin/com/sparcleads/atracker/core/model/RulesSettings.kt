package com.sparcleads.atracker.core.model

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull

// Settings → Rules, first part (D231): the scoring points and Reminders & SLA.

private fun JsonObject.flag(key: String, default: Boolean) = (this[key] as? JsonPrimitive)?.booleanOrNull ?: default
private fun JsonObject.int(key: String): Int? = (this[key] as? JsonPrimitive)?.intOrNull
private fun JsonObject.text(key: String): String? = (this[key] as? JsonPrimitive)?.contentOrNull

/** How many open leads fall in each chance band (likely 70+, maybe 40–69, unlikely below 40). */
@Serializable
data class ScoreBandCounts(val likely: Int = 0, val maybe: Int = 0, val unlikely: Int = 0, val open: Int = 0, val off: Boolean = false)

/** What `score_settings()` returns. */
@Serializable
data class ScoreSettings(
    val config: JsonObject = JsonObject(emptyMap()),
    val defaults: JsonObject = JsonObject(emptyMap()),
    val version: Int = 0,
    val bands: ScoreBandCounts? = null
)

/** The scoring points being edited. Keys the screen does not show are kept as they are. */
data class ScoreConfig(
    val enabled: Boolean,
    val base: Int,
    val points: Map<String, Int>,
    private val extra: JsonObject = JsonObject(emptyMap())
) {
    fun point(key: String) = points[key] ?: 0

    fun with(key: String, value: Int) = copy(points = points + (key to value.coerceIn(POINTS)))

    fun toJson(): JsonObject = JsonObject(
        extra + mapOf(
            "enabled" to JsonPrimitive(enabled),
            "base" to JsonPrimitive(base),
            "rules" to JsonObject(points.mapValues { JsonPrimitive(it.value) })
        )
    )

    companion object {
        val POINTS = -100..100
        val BASE = 0..100

        /** The signs that add points, then the ones that take them away, in screen order. */
        val PLUS = listOf("visited", "answered", "visit_planned", "interested_stage", "ready_stage", "referral", "hot")
        val MINUS = listOf("cold", "silent_7", "silent_30", "missed_3", "wrong_number")

        fun from(o: JsonObject): ScoreConfig {
            val rules = o["rules"] as? JsonObject ?: JsonObject(emptyMap())
            return ScoreConfig(
                enabled = o.flag("enabled", true),
                base = (o.int("base") ?: 30).coerceIn(BASE),
                points = rules.mapNotNull { (k, v) -> (v as? JsonPrimitive)?.intOrNull?.let { k to it } }.toMap(),
                extra = JsonObject(o.filterKeys { it !in setOf("enabled", "base", "rules") })
            )
        }
    }
}

/** Speed to lead (`speed_to_lead`). Hours left empty mean that step is off. */
data class SpeedConfig(
    val enabled: Boolean = true,
    val minutes: Int = 15,
    val teamLeadHours: Int? = 4,
    val adminHours: Int? = 24,
    val workingHoursOnly: Boolean = false
) {
    fun toJson(): JsonObject = JsonObject(
        mapOf<String, JsonElement>(
            "enabled" to JsonPrimitive(enabled),
            "minutes" to JsonPrimitive(minutes),
            "team_lead_hours" to (teamLeadHours?.let { JsonPrimitive(it) } ?: JsonNull),
            "admin_hours" to (adminHours?.let { JsonPrimitive(it) } ?: JsonNull),
            "working_hours_only" to JsonPrimitive(workingHoursOnly)
        )
    )

    companion object {
        val MINUTES = 5..240
        val TEAM_LEAD_HOURS = 1..72
        val ADMIN_HOURS = 1..168

        fun from(o: JsonObject) = SpeedConfig(
            enabled = o.flag("enabled", true),
            minutes = (o.int("minutes") ?: 15).coerceIn(MINUTES),
            teamLeadHours = if (o.containsKey("team_lead_hours")) o.int("team_lead_hours")?.coerceIn(TEAM_LEAD_HOURS) else 4,
            adminHours = if (o.containsKey("admin_hours")) o.int("admin_hours")?.coerceIn(ADMIN_HOURS) else 24,
            workingHoursOnly = o.flag("working_hours_only", false)
        )
    }
}

/** Days without contact per open stage (`no_contact`): stage key → days, 0 = off. */
data class NoContactConfig(val enabled: Boolean = true, val stages: Map<String, Int> = emptyMap()) {
    fun days(stageKey: String) = stages[stageKey] ?: 0

    fun with(stageKey: String, days: Int) = copy(stages = (stages + (stageKey to days.coerceIn(DAYS))).filterValues { it > 0 })

    fun toJson(): JsonObject = JsonObject(
        mapOf("enabled" to JsonPrimitive(enabled), "stages" to JsonObject(stages.mapValues { JsonPrimitive(it.value) }))
    )

    companion object {
        val DAYS = 0..365

        fun from(o: JsonObject) = NoContactConfig(
            enabled = o.flag("enabled", true),
            stages = (o["stages"] as? JsonObject)?.mapNotNull { (k, v) ->
                (v as? JsonPrimitive)?.intOrNull?.takeIf { it > 0 }?.let { k to it }
            }?.toMap().orEmpty()
        )
    }
}

/** Quiet hours as minutes of the day; start = end means off. */
data class QuietHours(val start: Int = 22 * 60, val end: Int = 8 * 60) {
    val off: Boolean get() = start == end

    fun toJson(): JsonObject = JsonObject(mapOf("start" to JsonPrimitive(clock(start)), "end" to JsonPrimitive(clock(end))))

    companion object {
        const val STEP = 30

        /** Goes to the server, so always 0–9, also on a phone in Bangla. */
        fun clock(minutes: Int): String = "%02d:%02d".format(java.util.Locale.ROOT, (minutes / 60) % 24, minutes % 60)

        fun parse(s: String?): Int? {
            val m = Regex("^([01][0-9]|2[0-3]):([0-5][0-9])$").matchEntire(s ?: return null) ?: return null
            return m.groupValues[1].toInt() * 60 + m.groupValues[2].toInt()
        }

        /** One step later or earlier, round the clock, landing on the half hour. */
        fun step(minutes: Int, up: Boolean): Int {
            val snapped = if (up) (minutes / STEP + 1) * STEP else ((minutes + STEP - 1) / STEP - 1) * STEP
            return Math.floorMod(snapped, 24 * 60)
        }

        fun from(o: JsonObject) = QuietHours(parse(o.text("start")) ?: 22 * 60, parse(o.text("end")) ?: 8 * 60)
    }
}

/** The settings a Reminders & SLA screen edits, each with its version (0 = never saved). */
data class SlaSettings(
    val speed: SpeedConfig,
    val speedVersion: Int,
    val noContact: NoContactConfig,
    val noContactVersion: Int,
    val quiet: QuietHours,
    val quietVersion: Int,
    /** The whole `notifications` setting, kept so saving the one switch keeps the rest. */
    val notifications: JsonObject,
    val notificationsVersion: Int
) {
    val assignedInQuiet: Boolean get() = notifications.flag("assigned_in_quiet_hours", false)

    fun withAssignedInQuiet(on: Boolean) =
        copy(notifications = JsonObject(notifications + ("assigned_in_quiet_hours" to JsonPrimitive(on))))

    companion object {
        fun from(all: Map<String, Pair<JsonObject, Int>>): SlaSettings {
            fun get(k: String) = all[k] ?: (JsonObject(emptyMap()) to 0)
            val (sp, spV) = get("speed_to_lead")
            val (nc, ncV) = get("no_contact")
            val (q, qV) = get("quiet_hours")
            val (n, nV) = get("notifications")
            return SlaSettings(SpeedConfig.from(sp), spV, NoContactConfig.from(nc), ncV, QuietHours.from(q), qV, n, nV)
        }
    }
}
