package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** What the Report Builder (`builder_report`, §4.7) can count, and what each source can measure and group by. */
object BuilderSpec {
    val sources = listOf("leads", "admissions", "payments", "calls", "followups")

    fun measures(source: String): List<String> = when (source) {
        "leads" -> listOf("count", "rate", "median_days")
        "admissions" -> listOf("count", "median_days", "avg_days")
        "payments" -> listOf("count", "sum", "avg")
        "calls" -> listOf("count", "rate", "sum", "avg")
        else -> listOf("count", "rate", "avg_days")
    }

    /** "department" (D296) is offered only where departments are on; see [shownDims]. */
    fun dims(source: String): List<String> = listOf("stage", "course", "source", "campaign", "branch", "department", "person") +
        (if (source in listOf("payments", "calls", "followups")) listOf("detail") else emptyList()) +
        listOf("day", "week", "month", "weekday", "hour")

    val timeDims = setOf("day", "week", "month", "weekday", "hour")

    /** The groupings to offer: department only when the institution uses departments. */
    fun shownDims(source: String, departments: Boolean): List<String> = dims(source).filter { departments || it != "department" }

    /**
     * Whether an own-field grouping (`field:<record>.<key>`, D262) fits [source]: lead fields every source,
     * student fields admissions and payments, payment fields payments.
     */
    fun fieldFits(dim: String, source: String): Boolean {
        if (!dim.startsWith("field:")) return false
        return when (dim.removePrefix("field:").substringBefore('.')) {
            "lead" -> true
            "student" -> source in setOf("admissions", "payments")
            "payment" -> source == "payments"
            else -> false
        }
    }

    /** The charts that fit a result grouped by [groupBy]: a line needs time first; two groups make a heatmap. */
    fun charts(groupBy: List<String>): List<String> = when {
        groupBy.isEmpty() -> listOf("table")
        groupBy.size == 2 -> listOf("table", "heatmap")
        groupBy.first() in timeDims -> listOf("table", "bar", "line")
        else -> listOf("table", "bar", "pie", "funnel")
    }
}

/** A builder report as chosen on screen; saved as `saved_reports.config` (kind "builder"). */
data class BuilderConfig(
    val source: String = "leads",
    val measure: String = "count",
    val groupBy: List<String> = listOf("course"),
    val period: String = "month",
    val prevYear: Boolean = false,
    val chart: String = "table",
    val courseIds: List<String> = emptyList(),
    val sourceIds: List<String> = emptyList(),
    val branchIds: List<String> = emptyList(),
    val departmentIds: List<String> = emptyList(),
    val stageIds: List<String> = emptyList(),
    /** Leads met at one of these events (D366). */
    val eventIds: List<String> = emptyList(),
    /** Own-field filters (D269): `field:<record>.<key>` → the picked option keys, or "true" / "false". */
    val fieldFilters: Map<String, List<String>> = emptyMap()
) {
    val filterCount get() = courseIds.size + sourceIds.size + branchIds.size + departmentIds.size + stageIds.size + eventIds.size +
        fieldFilters.values.sumOf { it.size }

    /** Picks or unpicks [value] of the own field [dim]; a field with nothing picked is dropped. */
    fun toggleField(dim: String, value: String): BuilderConfig {
        val now = fieldFilters[dim].orEmpty()
        val next = if (value in now) now - value else now + value
        return copy(fieldFilters = if (next.isEmpty()) fieldFilters - dim else fieldFilters + (dim to next))
    }

    /** Changing the source keeps only what still fits it. */
    fun withSource(s: String): BuilderConfig = copy(
        source = s,
        measure = if (measure in BuilderSpec.measures(s)) measure else "count",
        groupBy = groupBy.filter { it in BuilderSpec.dims(s) || BuilderSpec.fieldFits(it, s) },
        fieldFilters = fieldFilters.filterKeys { BuilderSpec.fieldFits(it, s) }
    )

    private fun filters(): JsonObject = buildJsonObject {
        fun arr(k: String, v: List<String>) {
            if (v.isNotEmpty()) put(k, JsonArray(v.map { JsonPrimitive(it) }))
        }
        arr("course_ids", courseIds)
        arr("source_ids", sourceIds)
        arr("branch_ids", branchIds)
        arr("department_ids", departmentIds)
        arr("stage_ids", stageIds)
        arr("event_ids", eventIds)
        val own = fieldFilters.filterValues { it.isNotEmpty() }
        if (own.isNotEmpty()) {
            put("fields", JsonObject(own.mapValues { (_, v) -> JsonArray(v.map { JsonPrimitive(it) }) }))
        }
    }

    fun request(from: String, to: String): JsonObject = buildJsonObject {
        put("source", source)
        put("measure", measure)
        put("group_by", JsonArray(groupBy.map { JsonPrimitive(it) }))
        put("from", from)
        put("to", to)
        put("prev_year", prevYear)
        put("filters", filters())
    }

    fun toJson(): JsonObject = buildJsonObject {
        put("source", source)
        put("measure", measure)
        put("group_by", JsonArray(groupBy.map { JsonPrimitive(it) }))
        put("period", period)
        put("prev_year", prevYear)
        put("chart", chart)
        put("filters", filters())
    }

    companion object {
        fun fromJson(o: JsonObject): BuilderConfig {
            fun str(k: String) = (o[k] as? JsonPrimitive)?.content
            fun strings(a: Any?) = (a as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.content } ?: emptyList()
            val f = o["filters"] as? JsonObject
            val source = str("source")?.takeIf { it in BuilderSpec.sources } ?: "leads"
            return BuilderConfig(
                period = str("period") ?: "month",
                prevYear = str("prev_year") == "true",
                measure = str("measure") ?: "count",
                chart = str("chart") ?: "table",
                groupBy = strings(o["group_by"]).take(2),
                courseIds = strings(f?.get("course_ids")),
                sourceIds = strings(f?.get("source_ids")),
                branchIds = strings(f?.get("branch_ids")),
                departmentIds = strings(f?.get("department_ids")),
                stageIds = strings(f?.get("stage_ids")),
                eventIds = strings(f?.get("event_ids")),
                fieldFilters = (f?.get("fields") as? JsonObject)
                    ?.mapValues { (_, v) -> strings(v) }
                    ?.filterValues { it.isNotEmpty() }
                    .orEmpty()
            ).withSource(source)
        }
    }
}

/** An own choice, many-choice or yes/no field the builder can group and filter by (D262, D269). */
@Serializable
data class BuilderField(
    val dim: String,
    val entity: String = "lead",
    val type: String = "dropdown",
    @SerialName("label_en") val labelEn: String = "",
    @SerialName("label_bn") val labelBn: String = "",
    val options: List<BuilderOption> = emptyList()
) {
    fun label(bangla: Boolean) = if (bangla && labelBn.isNotBlank()) labelBn else labelEn

    /** A many-choice field puts a row under each of its choices, so groups can add up to more than the total. */
    val many get() = type == "multi_select"
}

/** One choice of an own field. */
@Serializable
data class BuilderOption(
    val key: String,
    @SerialName("label_en") val labelEn: String = "",
    @SerialName("label_bn") val labelBn: String = ""
) {
    fun label(bangla: Boolean) = if (bangla && labelBn.isNotBlank()) labelBn else labelEn.ifBlank { key }
}

@Serializable
data class BuilderLabel(val name: String = "—", @SerialName("name_bn") val nameBn: String? = null) {
    fun display(bangla: Boolean) = if (bangla && !nameBn.isNullOrBlank()) nameBn else name
}

@Serializable
data class BuilderRow(
    val k1: String? = null,
    val l1: BuilderLabel? = null,
    val k2: String? = null,
    val l2: BuilderLabel? = null,
    val n: Int = 0,
    val v: Double? = null,
    val pn: Int? = null,
    val pv: Double? = null
)

@Serializable
data class BuilderTotal(val n: Int = 0, val v: Double? = null, val pn: Int? = null, val pv: Double? = null)

@Serializable
data class BuilderResult(
    val source: String = "leads",
    val measure: String = "count",
    @SerialName("group_by") val groupBy: List<String> = emptyList(),
    val from: String = "",
    val to: String = "",
    @SerialName("prev_year") val prevYear: Boolean = false,
    val total: BuilderTotal = BuilderTotal(),
    val rows: List<BuilderRow> = emptyList(),
    val truncated: Boolean = false
)

/** A person who gets a scheduled report. */
@Serializable
data class ScheduleRecipient(@SerialName("user_id") val userId: String, val name: String = "")

/**
 * A saved builder report sent at an hour, daily, on one weekday (0 = Sunday … 6 = Saturday) or on
 * one day of the month (31 = the last day), `report_schedules`.
 */
@Serializable
data class ReportSchedule(
    val id: String,
    @SerialName("report_id") val reportId: String,
    val report: String = "",
    val frequency: String = "daily",
    val weekday: Int? = null,
    @SerialName("month_day") val monthDay: Int? = null,
    @SerialName("by_email") val byEmail: Boolean = false,
    /** "xlsx" and "pdf": the files that go with the email. */
    val files: List<String> = emptyList(),
    val hour: Int = 21,
    val active: Boolean = true,
    @SerialName("last_sent_at") val lastSentAt: String? = null,
    val mine: Boolean = true,
    val recipients: List<ScheduleRecipient> = emptyList()
)
