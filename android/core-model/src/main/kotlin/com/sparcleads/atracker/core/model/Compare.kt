package com.sparcleads.atracker.core.model

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.temporal.IsoFields
import java.time.temporal.TemporalAdjusters
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

/** One period of the comparative report (`compare_report`, §4.8). */
@Serializable
data class ComparePeriod(val from: String = "", val to: String = "", val days: Int = 0, @SerialName("work_days") val workDays: Int = 0)

@Serializable
data class CompareRow(
    val id: String,
    val kind: String = "person",
    val name: String = "",
    @SerialName("user_id") val userId: String? = null,
    val members: Int = 1,
    val a: Map<String, Double?> = emptyMap(),
    val b: Map<String, Double?> = emptyMap(),
    @SerialName("rank_a") val rankA: Map<String, Int>? = null,
    @SerialName("rank_b") val rankB: Map<String, Int>? = null,
    @SerialName("overall_a") val overallA: Int? = null,
    @SerialName("overall_b") val overallB: Int? = null,
    @SerialName("avg_a") val avgA: Map<String, Double?>? = null,
    @SerialName("avg_b") val avgB: Map<String, Double?>? = null
) {
    val isGroup get() = kind == "group"
}

@Serializable
data class CompareTotals(val a: Map<String, Double?> = emptyMap(), val b: Map<String, Double?> = emptyMap())

@Serializable
data class CompareMover(val name: String, val pct: Double = 0.0)

@Serializable
data class CompareResult(
    val metrics: List<String> = emptyList(),
    val lower: List<String> = emptyList(),
    val money: Boolean = false,
    val a: ComparePeriod = ComparePeriod(),
    val b: ComparePeriod = ComparePeriod(),
    @SerialName("people_count") val peopleCount: Int = 0,
    val hidden: Int = 0,
    val rows: List<CompareRow> = emptyList(),
    val total: CompareTotals = CompareTotals(),
    val up: List<CompareMover> = emptyList(),
    val down: List<CompareMover> = emptyList(),
    /** Activities the lead filters do not narrow (app time, active days). */
    val unfiltered: List<String> = emptyList()
) {
    val unequal get() = a.days != b.days || a.workDays != b.workDays
}

@Serializable
data class DrillItem(
    @SerialName("lead_id") val leadId: String,
    val name: String = "",
    val at: String? = null,
    val detail: String? = null,
    val amount: Double? = null
)

@Serializable
data class Drill(val count: Int = 0, val items: List<DrillItem> = emptyList(), val more: Boolean = false)

@Serializable
data class SavedReport(
    val id: String,
    val name: String = "",
    val kind: String = "compare",
    val config: JsonObject = JsonObject(emptyMap()),
    val shared: Boolean = false,
    val mine: Boolean = true
)

/** A group row: everyone I may see, a Team Leader with their team, or a team (Settings → Teams). */
data class CompareGroup(val name: String, val kind: String, val leaderId: String? = null, val teamId: String? = null)

/** What the comparative report is asked for; periods are kept relative (preset keys) so saved reports stay current. */
data class CompareConfig(
    val people: List<String> = emptyList(),
    val names: Map<String, String> = emptyMap(),
    val groups: List<CompareGroup> = emptyList(),
    val periodA: String = "thismonth",
    val periodB: String = "previous",
    val metrics: List<String> = CompareMath.defaultMetrics,
    /** "then": a person's work counts for the team they were in at the time; "current": for today's team. */
    val teamHistory: String = "then",
    /** Lead filters (§4.8.1 4): only work on leads of these courses, sources and branches. */
    val courseIds: List<String> = emptyList(),
    val sourceIds: List<String> = emptyList(),
    val branchIds: List<String> = emptyList()
) {
    val filterCount get() = courseIds.size + sourceIds.size + branchIds.size

    /** The `filters` argument of `compare_report` and `compare_drilldown`. */
    fun filters(): JsonObject = buildJsonObject {
        if (courseIds.isNotEmpty()) put("course_ids", JsonArray(courseIds.map { JsonPrimitive(it) }))
        if (sourceIds.isNotEmpty()) put("source_ids", JsonArray(sourceIds.map { JsonPrimitive(it) }))
        if (branchIds.isNotEmpty()) put("branch_ids", JsonArray(branchIds.map { JsonPrimitive(it) }))
    }

    /** The `compare_report` argument for today's dates. */
    fun request(today: LocalDate): JsonObject {
        val (a0, a1) = CompareMath.period(periodA, today)
        val (b0, b1) = CompareMath.periodB(periodB, a0, a1, today)
        return buildJsonObject {
            put("people", JsonArray(people.map { JsonPrimitive(it) }))
            put(
                "groups",
                JsonArray(
                    groups.map { g ->
                        buildJsonObject {
                            put("name", g.name)
                            put("kind", g.kind)
                            g.leaderId?.let { put("leader_id", it) }
                            g.teamId?.let { put("team_id", it) }
                        }
                    }
                )
            )
            put("metrics", JsonArray(metrics.map { JsonPrimitive(it) }))
            put("team_history", teamHistory)
            put("filters", filters())
            put(
                "a",
                buildJsonObject {
                    put("from", a0.toString())
                    put("to", a1.toString())
                }
            )
            put(
                "b",
                buildJsonObject {
                    put("from", b0.toString())
                    put("to", b1.toString())
                }
            )
        }
    }

    /** What is saved: the choices, not the dates. */
    fun toJson(): JsonObject = buildJsonObject {
        put("people", JsonArray(people.map { JsonPrimitive(it) }))
        put("names", JsonObject(names.mapValues { JsonPrimitive(it.value) }))
        put(
            "groups",
            JsonArray(
                groups.map { g ->
                    buildJsonObject {
                        put("name", g.name)
                        put("kind", g.kind)
                        g.leaderId?.let { put("leader_id", it) }
                        g.teamId?.let { put("team_id", it) }
                    }
                }
            )
        )
        put("period_a", periodA)
        put("period_b", periodB)
        put("metrics", JsonArray(metrics.map { JsonPrimitive(it) }))
        put("team_history", teamHistory)
        put("filters", filters())
    }

    companion object {
        private fun sub(o: JsonObject, k: String) =
            ((o["filters"] as? JsonObject)?.get(k) as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.content } ?: emptyList()

        fun fromJson(o: JsonObject): CompareConfig {
            fun strings(k: String) = (o[k] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.content } ?: emptyList()
            return CompareConfig(
                people = strings("people"),
                names = (o["names"] as? JsonObject)?.mapValues { it.value.jsonPrimitive.content } ?: emptyMap(),
                groups = (o["groups"] as? JsonArray)?.mapNotNull { e ->
                    val g = e.jsonObject
                    val kind = g["kind"]?.jsonPrimitive?.content ?: return@mapNotNull null
                    CompareGroup(
                        g["name"]?.jsonPrimitive?.content ?: "",
                        kind,
                        g["leader_id"]?.jsonPrimitive?.content,
                        g["team_id"]?.jsonPrimitive?.content
                    )
                } ?: emptyList(),
                periodA = (o["period_a"] as? JsonPrimitive)?.content ?: "thismonth",
                periodB = (o["period_b"] as? JsonPrimitive)?.content ?: "previous",
                metrics = strings("metrics").ifEmpty { CompareMath.defaultMetrics },
                teamHistory = (o["team_history"] as? JsonPrimitive)?.content ?: "then",
                courseIds = sub(o, "course_ids"),
                sourceIds = sub(o, "source_ids"),
                branchIds = sub(o, "branch_ids")
            )
        }
    }
}

object CompareMath {
    /** The activities in the order the screen offers them (§4.8.1 3). */
    val allMetrics = listOf(
        "calls", "connected", "talk_sec", "avg_call_sec", "wa_calls", "wa_messages", "leads_added", "stage_moves", "notes",
        "followups_done", "visits_done", "admitted", "not_now", "fees", "app_sec", "active_days", "calls_per_admission",
        "response_min"
    )
    val defaultMetrics = listOf("calls", "talk_sec", "leads_added", "followups_done", "admitted")

    /** Period A presets (§4.8.1 2); weeks start on Saturday, quarters are calendar quarters. */
    val presets = listOf(
        "today", "yesterday", "thisweek", "lastweek", "thismonth", "lastmonth", "thisquarter", "lastquarter",
        "thisyear", "lastyear", "last7", "last30", "last90"
    )

    fun period(key: String, today: LocalDate): Pair<LocalDate, LocalDate> {
        val weekStart = today.with(TemporalAdjusters.previousOrSame(DayOfWeek.SATURDAY))
        val qStart = today.withMonth((today.get(IsoFields.QUARTER_OF_YEAR) - 1) * 3 + 1).withDayOfMonth(1)
        return when (key) {
            "today" -> today to today
            "yesterday" -> today.minusDays(1) to today.minusDays(1)
            "thisweek" -> weekStart to today
            "lastweek" -> weekStart.minusDays(7) to weekStart.minusDays(1)
            "lastmonth" -> today.minusMonths(1).withDayOfMonth(1).let { it to it.with(TemporalAdjusters.lastDayOfMonth()) }
            "thisquarter" -> qStart to today
            "lastquarter" -> qStart.minusMonths(3) to qStart.minusDays(1)
            "thisyear" -> today.withDayOfYear(1) to today
            "lastyear" -> today.minusYears(1).withDayOfYear(1).let { it to it.with(TemporalAdjusters.lastDayOfYear()) }
            "last7" -> today.minusDays(6) to today
            "last30" -> today.minusDays(29) to today
            "last90" -> today.minusDays(89) to today
            else -> today.withDayOfMonth(1) to today
        }
    }

    /** Period B: "previous" is the same length just before A; "sameyear" the same dates a year back; else a preset of its own. */
    fun periodB(key: String, a0: LocalDate, a1: LocalDate, today: LocalDate): Pair<LocalDate, LocalDate> = when (key) {
        "previous" -> {
            val len = a1.toEpochDay() - a0.toEpochDay()
            a0.minusDays(len + 1) to a0.minusDays(1)
        }
        "sameyear" -> a0.minusYears(1) to a1.minusYears(1)
        else -> period(key, today)
    }

    /** Value per day or per working day, for fair comparison of unequal periods. */
    fun per(v: Double?, days: Int): Double? = if (v == null || days <= 0) null else v / days

    /** Averages and rates are already fair; only counts and sums are divided by the days. */
    private val ratios = setOf("avg_call_sec", "calls_per_admission", "response_min")

    /** A value as the chosen view shows it: "total", "day" (per day) or "work" (per working day). */
    fun scaled(metric: String, v: Double?, view: String, p: ComparePeriod): Double? = when {
        metric in ratios || view == "total" -> v
        view == "work" -> per(v, p.workDays)
        else -> per(v, p.days)
    }

    fun delta(a: Double?, b: Double?): Double? = if (a == null || b == null) null else a - b

    /** Change in percent; null when B is zero or missing. */
    fun pct(a: Double?, b: Double?): Int? = if (a == null || b == null ||
        b == 0.0
    ) {
        null
    } else {
        Math.round((a - b) * 100 / kotlin.math.abs(b)).toInt()
    }

    /** Whether the change is good: up for most, down for "lower is better" ones. */
    fun better(a: Double?, b: Double?, lowerIsBetter: Boolean): Boolean? {
        if (a == null || b == null || a == b) return null
        return if (lowerIsBetter) a < b else a > b
    }

    /** "↑3" when the rank moved up from B to A, "↓1" when down. */
    fun rankMove(rankA: Int?, rankB: Int?): String? {
        if (rankA == null || rankB == null || rankA == rankB) return null
        return if (rankA < rankB) "↑${rankB - rankA}" else "↓${rankA - rankB}"
    }

    /** How a value is shown: seconds as minutes, money rounded, averages with one decimal. */
    fun show(metric: String, v: Double?): String {
        if (v == null) return "—"
        return when (metric) {
            "talk_sec", "app_sec" -> "${Math.round(v / 60)}m"
            "avg_call_sec" -> "${Math.round(v)}s"
            "fees" -> "৳" + ReportMath.shortTaka(v)
            else -> if (v == Math.floor(v)) v.toLong().toString() else String.format(java.util.Locale.ROOT, "%.1f", v)
        }
    }

    /** The main table as CSV rows: name, then A, B, Δ, Δ% per activity. */
    fun csv(r: CompareResult, label: (String) -> String): Pair<List<String>, List<List<String?>>> {
        val header = listOf("Name") + r.metrics.flatMap { m -> listOf("${label(m)} A", "${label(m)} B", "${label(m)} Δ", "${label(m)} Δ%") }
        val rows = (r.rows + CompareRow("total", "total", "Total", a = r.total.a, b = r.total.b)).map { row ->
            listOf<String?>(row.name) + r.metrics.flatMap { m ->
                val a = row.a[m]
                val b = row.b[m]
                listOf(a?.toString(), b?.toString(), delta(a, b)?.toString(), pct(a, b)?.toString())
            }
        }
        return header to rows
    }
}

/** One activity per bucket for the comparative report's charts (`compare_trend`, §4.8.5). */
@Serializable
data class TrendPeriod(val from: String = "", val to: String = "", val buckets: List<String> = emptyList())

@Serializable
data class TrendPerson(
    @SerialName("user_id") val userId: String,
    val name: String = "",
    val a: List<Double?> = emptyList(),
    val b: List<Double?> = emptyList()
)

@Serializable
data class TrendHour(val dow: Int, val hour: Int, val n: Int = 0)

@Serializable
data class CompareTrend(
    val metric: String = "",
    val lower: Boolean = false,
    /** 1 = a bucket per day, 7 = per week. */
    val step: Int = 1,
    val a: TrendPeriod = TrendPeriod(),
    val b: TrendPeriod = TrendPeriod(),
    val people: List<TrendPerson> = emptyList(),
    val total: CompareTrendTotals = CompareTrendTotals(),
    /** Phone calls of these people in Period A by ISO weekday (1 = Monday) and hour. */
    val hours: List<TrendHour> = emptyList(),
    val more: Boolean = false
)

@Serializable
data class CompareTrendTotals(val a: List<Double?>? = null, val b: List<Double?>? = null)
