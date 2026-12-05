package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
data class CreditLevel(val value: Int = 0, val name: String = "", val icon: String = "🏅", val need: Int? = null)

@Serializable
data class BoardRow(
    @SerialName("user_id") val userId: String,
    val name: String = "",
    val total: Int = 0,
    val rank: Int = 0,
    val streak: Int = 0,
    val level: CreditLevel? = null
)

@Serializable
data class Ahead(val name: String = "", val by: Int = 0)

@Serializable
data class BoardMe(
    @SerialName("left_out") val leftOut: Boolean? = false,
    val rank: Int? = null,
    val total: Int = 0,
    val streak: Int = 0,
    val ahead: Ahead? = null,
    @SerialName("all_time") val allTime: Int = 0,
    val level: CreditLevel? = null,
    val next: CreditLevel? = null
)

@Serializable
data class LeftOut(@SerialName("user_id") val userId: String, val name: String = "")

/** The leaderboard (`leaderboard`, §4.5 11.2). */
@Serializable
data class Leaderboard(
    val enabled: Boolean = false,
    val owner: Boolean = false,
    val rows: List<BoardRow> = emptyList(),
    val me: BoardMe = BoardMe(),
    @SerialName("left_out") val leftOut: List<LeftOut>? = null
)

@Serializable
data class CreditKind(val kind: String, val qty: Double = 0.0, val points: Double = 0.0, val p: Double = 0.0)

@Serializable
data class Badge(val key: String, val icon: String = "", val name: String = "")

@Serializable
data class CreditAdjustment(val points: Int = 0, val reason: String = "", val day: String = "", val by: String? = null)

@Serializable
data class CreditBreakdown(
    @SerialName("user_id") val userId: String,
    val name: String? = null,
    val total: Double = 0.0,
    val kinds: List<CreditKind> = emptyList(),
    @SerialName("all_time") val allTime: Int = 0,
    val streak: Int = 0,
    val badges: List<Badge> = emptyList(),
    val adjustments: List<CreditAdjustment> = emptyList(),
    val level: CreditLevel? = null,
    val next: CreditLevel? = null
)

/** Home: the streak chip and "My place this week". */
@Serializable
data class CreditStatus(
    val enabled: Boolean = false,
    val rank: Int? = null,
    val of: Int = 0,
    val total: Int = 0,
    val moved: Int? = null,
    val streak: Int = 0,
    val level: CreditLevel? = null,
    val next: CreditLevel? = null
)

/** The kinds of work in the order of Settings → Credits, with their default points and daily cap (§4.5 11.1). */
object CreditKinds {
    val defaults: List<Triple<String, Int, Int>> = listOf(
        Triple("call", 1, 0), Triple("talked", 3, 0), Triple("talk_min", 1, 0), Triple("incoming", 2, 0),
        Triple("wa_message", 1, 0), Triple("wa_talked", 2, 0), Triple("template", 1, 0), Triple("note", 2, 0),
        Triple("next_call_set", 1, 0), Triple("next_call_on_time", 2, 0), Triple("lead_added", 5, 0), Triple("lead_imported", 0, 0),
        Triple("stage_forward", 3, 0), Triple("visit_planned", 5, 0), Triple("visit_done", 10, 0), Triple("paper", 2, 0),
        Triple("admitted", 50, 0), Triple("money", 2, 0), Triple("app_time", 1, 30), Triple("missed", 0, 0)
    )

    /** Progress to the next level, 0–1. */
    fun progress(allTime: Int, level: CreditLevel?, next: CreditLevel?): Float {
        if (next == null) return 1f
        val from = level?.value ?: 0
        return ((allTime - from).toFloat() / (next.value - from).coerceAtLeast(1)).coerceIn(0f, 1f)
    }
}
