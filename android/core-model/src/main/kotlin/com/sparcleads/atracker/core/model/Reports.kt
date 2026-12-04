package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** TodayStats on Home (`home_summary`, §4.2 5.1). */
@Serializable
data class HomeSummary(
    val scope: String = "you",
    val calls: Int = 0,
    val answered: Int = 0,
    @SerialName("talk_sec") val talkSec: Int = 0,
    @SerialName("leads_today") val leadsToday: Int = 0,
    @SerialName("admitted_today") val admittedToday: Int = 0,
    @SerialName("visits_today") val visitsToday: Int = 0,
    @SerialName("taken_today") val takenToday: Double? = null
)

/** What the caller may see in Reports (`reports_cfg`). */
@Serializable
data class ReportsCfg(
    @SerialName("can_see") val canSee: Boolean = false,
    val team: Boolean = false,
    val money: Boolean = false,
    @SerialName("home_card") val homeCard: Boolean = true,
    val parts: JsonObject = JsonObject(emptyMap())
) {
    /** A part is on unless Settings → Reports turned it off. */
    fun part(key: String): Boolean = (parts[key] as? JsonPrimitive)?.content?.toBooleanStrictOrNull() ?: true
}

@Serializable
data class ReportSummary(
    val new: Int = 0,
    val contacted: Int = 0,
    val admitted: Int = 0,
    @SerialName("cohort_admitted") val cohortAdmitted: Int = 0,
    @SerialName("not_now") val notNow: Int = 0,
    @SerialName("days_to_admit") val daysToAdmit: Double? = null,
    val calls: Int = 0,
    val connected: Int = 0,
    @SerialName("talk_sec") val talkSec: Int = 0,
    @SerialName("avg_call") val avgCall: Int = 0,
    val days: Int = 1
) {
    /** Cohort conversion: admitted among the leads added in the period, in percent. */
    val conversion: Int get() = if (new == 0) 0 else cohortAdmitted * 100 / new
}

@Serializable
data class StageCount(
    @SerialName("stage_id") val stageId: String,
    val name: String = "",
    @SerialName("name_bn") val nameBn: String? = null,
    val kind: String = "open",
    val color: String? = null,
    val all: Int = 0,
    val period: Int = 0
)

@Serializable
data class VisitNumbers(
    val visited: Int = 0,
    val missed: Int = 0,
    val planned: Int = 0,
    @SerialName("visited_admitted") val visitedAdmitted: Int = 0,
    @SerialName("not_visited") val notVisited: Int = 0,
    @SerialName("not_visited_admitted") val notVisitedAdmitted: Int = 0
)

@Serializable
data class NamedCount(
    val name: String = "",
    @SerialName("name_bn") val nameBn: String? = null,
    val leads: Int = 0,
    val admitted: Int = 0,
    val imported: Int = 0,
    val count: Int = 0
)

@Serializable
data class TeamRow(
    @SerialName("user_id") val userId: String,
    val name: String = "",
    val given: Int = 0,
    val calls: Int = 0,
    val connected: Int = 0,
    @SerialName("talk_sec") val talkSec: Int = 0,
    val admitted: Int = 0,
    val overdue: Int = 0
)

/** The Reports screen (`lead_report`). */
@Serializable
data class LeadReport(
    @SerialName("team_view") val teamView: Boolean = false,
    val summary: ReportSummary = ReportSummary(),
    val pipeline: List<StageCount> = emptyList(),
    val visits: VisitNumbers = VisitNumbers(),
    val sources: List<NamedCount> = emptyList(),
    val campaigns: List<NamedCount> = emptyList(),
    /** Per person; null unless the caller sees the team. */
    val team: List<TeamRow>? = null,
    @SerialName("added_by") val addedBy: List<NamedCount> = emptyList(),
    @SerialName("lost_reasons") val lostReasons: List<NamedCount> = emptyList(),
    @SerialName("lost_from") val lostFrom: List<NamedCount> = emptyList()
)

@Serializable
data class HeatCell(val dow: Int, val hour: Int, val calls: Int = 0, val connected: Int = 0)

@Serializable
data class TrendDay(
    val day: String,
    val leads: Int = 0,
    val admitted: Int = 0,
    val calls: Int = 0,
    val connected: Int = 0,
    val fees: Double? = null
)

@Serializable
data class TrendTotals(val leads: Int = 0, val admitted: Int = 0, val calls: Int = 0, val connected: Int = 0, val fees: Double? = null)

/** Reports → Overview (`dashboard_trend`). */
@Serializable
data class Trend(
    val money: Boolean = false,
    val days: List<TrendDay> = emptyList(),
    val now: TrendTotals = TrendTotals(),
    val before: TrendTotals = TrendTotals()
)

object ReportMath {
    /** Change in percent against the period before; null when there is nothing to compare with. */
    fun deltaPct(now: Double, before: Double): Int? = if (before == 0.0) null else Math.round((now - before) * 100 / before).toInt()

    /** Answer rate in percent, or null with no calls. */
    fun rate(ok: Int, all: Int): Int? = if (all == 0) null else ok * 100 / all

    /** ৳ short form: 950, 12.5k, 3.2L (lakh), 1.1Cr. */
    fun shortTaka(v: Double): String {
        val a = kotlin.math.abs(v)
        val s = when {
            a >= 10_000_000 -> trim(a / 10_000_000) + "Cr"
            a >= 100_000 -> trim(a / 100_000) + "L"
            a >= 1_000 -> trim(a / 1_000) + "k"
            else -> Math.round(a).toString()
        }
        return (if (v < 0) "-৳" else "৳") + s
    }

    private fun trim(x: Double): String {
        val r = Math.round(x * 10) / 10.0
        return if (r == Math.floor(r)) r.toLong().toString() else r.toString()
    }
}

/** Just the roles of `members_list`. */
@Serializable
data class RoleList(val roles: List<RoleChoice> = emptyList())
