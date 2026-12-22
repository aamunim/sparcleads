package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** One level (School, College) and the academic year it uses now; [own] when that year is its own (D328). */
@Serializable
data class YearLevel(val id: String, val name: String, val year: String? = null, val own: Boolean = false)

@Serializable
data class LevelCourse(val id: String, val name: String, @SerialName("level_id") val levelId: String? = null)

/** `year_levels()`: the levels and the classes in each. */
@Serializable
data class YearLevels(val levels: List<YearLevel> = emptyList(), val courses: List<LevelCourse> = emptyList()) {
    /** Years by level only make sense with two levels or more. */
    val useful: Boolean get() = levels.size > 1

    fun coursesOf(levelId: String): List<LevelCourse> = courses.filter { it.levelId == levelId }

    fun levelName(id: String?): String? = levels.firstOrNull { it.id == id }?.name
}

/** `year_level_move()`: what moves to a level's own year. */
@Serializable
data class YearLevelMove(val leads: Int = 0, val batches: Int = 0) {
    val nothing: Boolean get() = leads == 0 && batches == 0
}
