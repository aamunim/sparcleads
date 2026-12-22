package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** One person's part of an admission (§4.3). [share] is 0–1. */
@Serializable
data class Share(@SerialName("user_id") val userId: String, val name: String = "", val share: Double = 0.0, val reason: String? = null)

/** "auto" (worked out from the work), "manual" (set by hand), "ai" or "none" (no work recorded). */
@Serializable
data class Shares(val method: String = "none", val shares: List<Share> = emptyList())

@Serializable
data class ContribPersonRow(
    @SerialName("user_id") val userId: String,
    val name: String = "",
    val worth: Double = 0.0,
    @SerialName("took_part") val tookPart: Int = 0
)

@Serializable
data class ContribLeader(
    val name: String = "",
    @SerialName("name_bn") val nameBn: String? = null,
    val count: Int = 0,
    val leader: String? = null
)

@Serializable
data class ContribSummary(
    val admissions: Int = 0,
    @SerialName("worked_out") val workedOut: Int = 0,
    @SerialName("by_hand") val byHand: Int = 0,
    val waiting: Int = 0,
    val people: List<ContribPersonRow> = emptyList(),
    @SerialName("by_source") val bySource: List<ContribLeader> = emptyList(),
    @SerialName("by_course") val byCourse: List<ContribLeader> = emptyList()
)

@Serializable
data class ContribStudentRow(
    @SerialName("lead_id") val leadId: String,
    val name: String = "",
    @SerialName("student_ref") val studentRef: String? = null,
    val course: String? = null,
    @SerialName("course_bn") val courseBn: String? = null,
    @SerialName("admitted_at") val admittedAt: String = "",
    val method: String = "none",
    val shares: List<Share> = emptyList()
)

@Serializable
data class ContribWork(
    @SerialName("user_id") val userId: String,
    val name: String = "",
    val points: Double = 0.0,
    val calls: Int = 0,
    val talked: Int = 0,
    @SerialName("talk_min") val talkMin: Int = 0,
    val notes: Int = 0,
    val moves: Int = 0,
    val visits: Int = 0,
    val pressed: Boolean = false
)

@Serializable
data class ContribEvent(
    val at: String = "",
    val kind: String = "",
    val who: String = "",
    val outcome: String? = null,
    val sec: Int? = null,
    val channel: String? = null
)

@Serializable
data class ContribStudent(
    @SerialName("lead_id") val leadId: String,
    val name: String = "",
    @SerialName("student_ref") val studentRef: String? = null,
    @SerialName("admitted_at") val admittedAt: String = "",
    val course: String? = null,
    @SerialName("can_set") val canSet: Boolean = false,
    val shares: Shares = Shares(),
    val work: List<ContribWork> = emptyList(),
    val timeline: List<ContribEvent> = emptyList()
)

@Serializable
data class ContribMonth(val month: String, val worth: Double = 0.0)

@Serializable
data class ContribPersonAdmission(
    @SerialName("lead_id") val leadId: String,
    val name: String = "",
    @SerialName("student_ref") val studentRef: String? = null,
    @SerialName("admitted_at") val admittedAt: String = "",
    val share: Double = 0.0,
    val place: Int = 1,
    val people: Int = 1
)

@Serializable
data class ContribPerson(
    @SerialName("user_id") val userId: String,
    val name: String? = null,
    val worth: Double = 0.0,
    @SerialName("took_part") val tookPart: Int = 0,
    val biggest: Int = 0,
    @SerialName("avg_share") val avgShare: Double = 0.0,
    val months: List<ContribMonth> = emptyList(),
    val rows: List<ContribPersonAdmission> = emptyList()
)

/** One week of one person in the scorecard (§4.4). */
@Serializable
data class ScoreWeek(
    val leads: Int = 0,
    val calls: Int = 0,
    val connected: Int = 0,
    val admitted: Int = 0,
    val taken: Double = 0.0,
    @SerialName("first_call_min") val firstCallMin: Int? = null,
    @SerialName("fu_due") val fuDue: Int = 0,
    @SerialName("fu_missed") val fuMissed: Int = 0
)

@Serializable
data class ScorePerson(
    @SerialName("user_id") val userId: String,
    val name: String = "",
    val now: ScoreWeek = ScoreWeek(),
    val before: ScoreWeek = ScoreWeek()
)

@Serializable
data class ScoreTotal(val now: ScoreWeek = ScoreWeek(), val before: ScoreWeek = ScoreWeek())

@Serializable
data class Scorecard(
    val week: String,
    @SerialName("week_end") val weekEnd: String = "",
    @SerialName("this_week") val thisWeek: String = "",
    val people: List<ScorePerson> = emptyList(),
    val total: ScoreTotal = ScoreTotal()
)

object ShareText {
    /** "70%". */
    fun pct(share: Double): String = "${Math.round(share * 100)}%"

    /**
     * The students as rows of a file (D357): student, ID, course, day, how the shares were made ([how], [none] without
     * recorded work), person, share in percent. A student has a row for each person, so a sheet can be sorted by person.
     */
    fun exportRows(
        list: List<ContribStudentRow>,
        zone: java.time.ZoneId,
        bn: Boolean,
        how: Map<String, String>,
        none: String
    ): List<List<Any?>> = list.flatMap { r ->
        val day = runCatching { java.time.OffsetDateTime.parse(r.admittedAt).atZoneSameInstant(zone).toLocalDate().toString() }
        val head = listOf(r.name, r.studentRef, r.courseBn?.takeIf { bn && it.isNotBlank() } ?: r.course, day.getOrDefault(r.admittedAt))
        if (r.shares.isEmpty()) {
            listOf(head + listOf(none, null, null))
        } else {
            r.shares.map { s -> head + listOf(how[r.method] ?: r.method, s.name, Math.round(s.share * 1000) / 10.0) }
        }
    }

    /** "+3", "−2", "0". */
    fun diff(now: Int, before: Int): String = (now - before).let {
        if (it > 0) {
            "+$it"
        } else if (it < 0) {
            "−${-it}"
        } else {
            "0"
        }
    }

    /** Whole percents that add up to 100 from shares, largest remainder first (to start a by-hand edit). */
    fun percents(shares: List<Double>): List<Int> {
        if (shares.isEmpty()) return emptyList()
        val raw = shares.map { it * 100 }
        val base = raw.map { kotlin.math.floor(it).toInt() }.toMutableList()
        var left = 100 - base.sum()
        raw.indices.sortedByDescending { raw[it] - base[it] }.forEach { i ->
            if (left > 0) {
                base[i]++
                left--
            }
        }
        return base
    }
}
