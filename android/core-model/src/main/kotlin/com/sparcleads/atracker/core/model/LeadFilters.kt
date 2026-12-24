package com.sparcleads.atracker.core.model

import com.sparcleads.atracker.shared.BdMobile
import java.time.LocalDate
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

// The Leads filter sheet (§2.5, D236): what is picked, in the shape `leads_list` and `saved_filters` use.

/** The choices of the filter sheet. Lists are "any of"; empty means not filtered. */
data class LeadFilters(
    val nextCall: String? = null,
    val ratings: List<String> = emptyList(),
    val aiLevels: List<String> = emptyList(),
    val stageIds: List<String> = emptyList(),
    val tagIds: List<String> = emptyList(),
    val assignedTo: List<String> = emptyList(),
    val sourceIds: List<String> = emptyList(),
    val branchIds: List<String> = emptyList(),
    val departmentIds: List<String> = emptyList(),
    val courseIds: List<String> = emptyList(),
    val campaignIds: List<String> = emptyList(),
    val leadTypeIds: List<String> = emptyList(),
    val added: String? = null,
    val lastContacted: String? = null,
    val contactBy: String? = null,
    val admitted: String? = null,
    val lostReasonIds: List<String> = emptyList(),
    val papers: String? = null,
    val visit: String? = null,
    val batchIds: List<String> = emptyList(),
    val activity: ActivityFilter? = null,
    val fee: String? = null,
    /** The institution's own fields (D382), by their key. */
    val fields: Map<String, OwnPick> = emptyMap(),
    /** Only leads in their stage at least this many days (D297); the board's own count, not a filter chip. */
    val stuckDays: Int? = null
) {
    /** How many filter groups are in use (the number on the Filters chip). */
    val count: Int get() = active().size

    val isEmpty: Boolean get() = count == 0

    /** The `lead_filters` keys in use. */
    fun active(): List<String> = buildList {
        if (nextCall != null) add("next_call")
        if (activity != null) add("activity")
        if (ratings.isNotEmpty()) add("rating")
        if (aiLevels.isNotEmpty()) add("ai_chance")
        if (stageIds.isNotEmpty()) add("stage")
        if (tagIds.isNotEmpty()) add("tags")
        if (assignedTo.isNotEmpty()) add("assigned_to")
        if (sourceIds.isNotEmpty()) add("source")
        if (branchIds.isNotEmpty()) add("branch")
        if (departmentIds.isNotEmpty()) add("department")
        if (courseIds.isNotEmpty()) add("course")
        if (campaignIds.isNotEmpty()) add("campaign")
        if (leadTypeIds.isNotEmpty()) add("lead_type")
        if (added != null) add("added")
        if (lastContacted != null) add("last_contacted")
        if (contactBy != null) add("contact_by")
        if (admitted != null) add("admitted")
        if (lostReasonIds.isNotEmpty()) add("not_now_reason")
        if (papers != null) add("papers")
        if (visit != null) add("visit")
        if (fee != null) add("fee")
        if (batchIds.isNotEmpty()) add("batch")
        if (fields.values.any { !it.isEmpty }) add("own_fields")
    }

    /** Clears one group (by its `lead_filters` key). */
    fun without(key: String): LeadFilters = when (key) {
        "next_call" -> copy(nextCall = null)
        "activity" -> copy(activity = null)
        "fee" -> copy(fee = null)
        "rating" -> copy(ratings = emptyList())
        "ai_chance" -> copy(aiLevels = emptyList())
        "stage" -> copy(stageIds = emptyList())
        "tags" -> copy(tagIds = emptyList())
        "assigned_to" -> copy(assignedTo = emptyList())
        "source" -> copy(sourceIds = emptyList())
        "branch" -> copy(branchIds = emptyList())
        "department" -> copy(departmentIds = emptyList())
        "course" -> copy(courseIds = emptyList())
        "campaign" -> copy(campaignIds = emptyList())
        "lead_type" -> copy(leadTypeIds = emptyList())
        "added" -> copy(added = null)
        "last_contacted" -> copy(lastContacted = null)
        "contact_by" -> copy(contactBy = null)
        "admitted" -> copy(admitted = null)
        "not_now_reason" -> copy(lostReasonIds = emptyList())
        "papers" -> copy(papers = null)
        "visit" -> copy(visit = null)
        "batch" -> copy(batchIds = emptyList())
        "own_fields" -> copy(fields = emptyMap())
        else -> this
    }

    /** The `leads_list` argument keys (also what a saved filter stores). */
    fun toJson(): JsonObject = JsonObject(
        buildMap {
            fun list(k: String, v: List<String>) {
                if (v.isNotEmpty()) put(k, JsonArray(v.map { JsonPrimitive(it) }))
            }
            nextCall?.let { put("next_call", DayRange.json(it)) }
            stuckDays?.let { put("stuck_days", JsonPrimitive(it)) }
            list("ratings", ratings)
            list("ai_levels", aiLevels)
            list("stage_ids", stageIds)
            list("tag_ids", tagIds)
            list("assigned_to", assignedTo)
            list("source_ids", sourceIds)
            list("branch_ids", branchIds)
            list("department_ids", departmentIds)
            list("course_ids", courseIds)
            list("campaign_ids", campaignIds)
            list("lead_type_ids", leadTypeIds)
            added?.let { put("added", DayRange.json(it)) }
            lastContacted?.let { put("last_contacted", DayRange.json(it)) }
            contactBy?.let { put("contact_by", JsonPrimitive(it)) }
            admitted?.let { put("admitted", DayRange.json(it)) }
            list("lost_reason_ids", lostReasonIds)
            papers?.let { put("papers", JsonPrimitive(it)) }
            visit?.let { put("visit", DayRange.json(it)) }
            list("batch_ids", batchIds)
            activity?.let { put("activity", it.toJson()) }
            fee?.let { put("fee", JsonPrimitive(it)) }
            fields.mapNotNull { (k, v) ->
                v.toJson()?.let { k to it }
            }.toMap().takeIf { it.isNotEmpty() }?.let { put("fields", JsonObject(it)) }
        }
    )

    companion object {
        /** The filters this version of the app can show, as `lead_filters` keys. */
        val SUPPORTED = setOf(
            "next_call", "rating", "ai_chance", "stage", "tags", "assigned_to", "source", "branch", "department", "course", "campaign",
            "lead_type", "added", "last_contacted", "contact_by", "admitted", "not_now_reason", "papers", "visit", "batch",
            "activity", "fee", "own_fields"
        )
        val NEXT_CALL = listOf("overdue", "today", "tomorrow", "week", "not_set")
        val RATINGS = listOf("hot", "warm", "cold", "none")
        val AI_LEVELS = listOf("hot", "warm", "cold")
        val ADDED = listOf("today", "7d", "30d", "month")
        val LAST_CONTACTED = listOf("never", "today", "7d", "no_7d", "no_30d")
        val CONTACT_BY = listOf("has_phone", "wa_only", "wa_number", "wa_username")
        val ADMITTED = listOf("this_month", "last_month", "30d", "year")
        val PAPERS = listOf("all", "missing", "none", "originals", "no_place")
        val VISIT = listOf("planned", "today", "overdue", "visited", "missed", "never")

        /** Fee / payment (§2.5); payment due and installment late are out of scope (product boundary). */
        val FEE = listOf("negotiating", "discount_waiting", "discount_given", "final", "none", "paid")

        /** Reads a saved filter; unknown keys and values are ignored, a broken date range is dropped. */
        fun from(o: JsonObject): LeadFilters {
            fun list(k: String) = (o[k] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.orEmpty()
            fun one(k: String, allowed: List<String>) =
                (o[k] as? JsonPrimitive)?.contentOrNull?.takeIf { it in allowed } ?: (o[k] as? JsonObject)?.let { DayRange.from(it) }
            return LeadFilters(
                nextCall = one("next_call", NEXT_CALL),
                ratings = list("ratings").filter { it in RATINGS },
                aiLevels = list("ai_levels").filter { it in AI_LEVELS },
                stageIds = list("stage_ids"),
                tagIds = list("tag_ids"),
                assignedTo = list("assigned_to"),
                sourceIds = list("source_ids"),
                branchIds = list("branch_ids"),
                departmentIds = list("department_ids"),
                courseIds = list("course_ids"),
                campaignIds = list("campaign_ids"),
                leadTypeIds = list("lead_type_ids"),
                added = one("added", ADDED),
                lastContacted = one("last_contacted", LAST_CONTACTED),
                contactBy = one("contact_by", CONTACT_BY),
                admitted = one("admitted", ADMITTED),
                lostReasonIds = list("lost_reason_ids"),
                papers = one("papers", PAPERS),
                visit = one("visit", VISIT),
                batchIds = list("batch_ids"),
                activity = (o["activity"] as? JsonObject)?.let { ActivityFilter.from(it) },
                fee = one("fee", FEE),
                fields = (o["fields"] as? JsonObject).orEmpty().mapNotNull { (k, v) -> OwnPick.from(v)?.let { k to it } }.toMap()
            )
        }

        /** Adds or removes one value of a list filter. */
        fun toggle(list: List<String>, v: String) = if (v in list) list - v else list + v
    }
}

/**
 * What is picked for one own field (D382): some of its choices ([values], also [FILLED] and [EMPTY]), a number from
 * [min] to [max] as typed, or a range of [days].
 */
data class OwnPick(val values: List<String> = emptyList(), val min: String = "", val max: String = "", val days: String? = null) {
    val isEmpty: Boolean get() = toJson() == null

    fun toJson(): JsonElement? = when {
        values.isNotEmpty() -> JsonArray(values.map { JsonPrimitive(it) })
        days != null -> DayRange.json(days)
        else -> buildMap<String, JsonElement> {
            number(min)?.let { put("min", JsonPrimitive(it)) }
            number(max)?.let { put("max", JsonPrimitive(it)) }
        }.takeIf { it.isNotEmpty() }?.let { JsonObject(it) }
    }

    companion object {
        const val FILLED = "*"
        const val EMPTY = "-"
        val NUMBERS = setOf("integer", "decimal", "currency")
        val DAYS = setOf("date", "datetime")

        private fun number(s: String) = BdMobile.toAsciiDigits(s.trim()).takeIf {
            Regex("-?\\d{1,12}(\\.\\d{1,4})?").matches(it)
        }?.toBigDecimal()

        /** The choices of a field to pick from, besides filled in and left empty. */
        fun choices(f: FieldDef): List<String> = when (f.type) {
            "yes_no" -> listOf("true", "false")
            "rating" -> listOf("5", "4", "3", "2", "1")
            in CustomFields.CHOICE_TYPES -> f.options.map { it.key }
            else -> emptyList()
        }

        fun from(e: JsonElement): OwnPick? = when (e) {
            is JsonArray -> OwnPick(values = e.mapNotNull { (it as? JsonPrimitive)?.contentOrNull })
            is JsonObject -> {
                fun side(k: String) = (e[k] as? JsonPrimitive)?.takeIf { !it.isString }?.contentOrNull.orEmpty()
                DayRange.from(e)?.let { OwnPick(days = it) } ?: OwnPick(min = side("min"), max = side("max"))
            }
            else -> null
        }?.takeIf { !it.isEmpty }
    }
}

/**
 * The ⚡ Activity filter (§6.4): what happened ([kind], a call [outcome], a stage move [from] → [to],
 * [words] in a note), [whenSel] (today, yesterday, 7d, 30d), [by] whom, at least [min] times, or
 * [not] happened.
 */
data class ActivityFilter(
    val kind: String,
    val outcome: String? = null,
    val from: String? = null,
    val to: String? = null,
    val words: String? = null,
    val whenSel: String = "30d",
    val by: String? = null,
    val min: Int = 1,
    val not: Boolean = false,
    /** With [whenSel] "custom": the first and last local day (YYYY-MM-DD). */
    val fromDay: String? = null,
    val toDay: String? = null
) {
    fun toJson(): JsonObject = JsonObject(
        buildMap {
            put("kind", JsonPrimitive(kind))
            outcome?.takeIf { it in outcomesFor(kind) }?.let { put("outcome", JsonPrimitive(it)) }
            if (kind == "stage") {
                from?.let { put("from", JsonPrimitive(it)) }
                to?.let { put("to", JsonPrimitive(it)) }
            }
            if (kind == "note") words?.trim()?.takeIf { it.length >= 2 }?.let { put("words", JsonPrimitive(it)) }
            put("when", JsonPrimitive(whenSel))
            if (whenSel == CUSTOM) {
                fromDay?.let { put("from_day", JsonPrimitive(it)) }
                toDay?.let { put("to_day", JsonPrimitive(it)) }
            }
            by?.let { put("by", JsonPrimitive(it)) }
            if (min > 1) put("min", JsonPrimitive(min))
            if (not) put("not", JsonPrimitive(true))
        }
    )

    companion object {
        val KINDS = listOf("call", "note", "stage", "visit", "handover", "whatsapp", "wa_open", "fee", "payment", "papers")
        val OUTCOMES = listOf("connected", "no_answer", "busy", "missed")

        /** WhatsApp opens from the app (D242): sent, opened but not sent, the lead replied after an open. */
        val WA_OUTCOMES = listOf("sent", "unsent", "replied")

        fun outcomesFor(kind: String): List<String> = when (kind) {
            "call" -> OUTCOMES
            "wa_open" -> WA_OUTCOMES
            else -> emptyList()
        }
        val WHEN = listOf("today", "yesterday", "7d", "30d")
        const val CUSTOM = "custom"
        val MINS = listOf(1, 2, 3, 5, 10)

        /** ⚡ Quick chips of the Leads list (§6.4). */
        val QUICK = listOf(
            "called_today" to ActivityFilter("call", whenSel = "today"),
            "notes_today" to ActivityFilter("note", whenSel = "today"),
            "no_answer_3" to ActivityFilter("call", outcome = "no_answer", min = 3),
            "moved_week" to ActivityFilter("stage", whenSel = "7d")
        )

        /** Reads a saved filter; an unknown kind is no filter, broken values fall back to the defaults. */
        fun from(o: JsonObject): ActivityFilter? {
            fun s(k: String) = (o[k] as? JsonPrimitive)?.contentOrNull?.takeIf { it.isNotBlank() }
            val kind = s("kind")?.takeIf { it in KINDS } ?: return null
            return ActivityFilter(
                kind = kind,
                outcome = s("outcome")?.takeIf { it in outcomesFor(kind) },
                from = s("from"),
                to = s("to"),
                words = s("words"),
                whenSel = s("when")?.takeIf { it in WHEN || (it == CUSTOM && DayRange.day(s("from_day") ?: s("to_day")) != null) } ?: "30d",
                by = s("by"),
                min = s("min")?.toIntOrNull()?.coerceIn(1, 100) ?: 1,
                not = s("not") == "true",
                fromDay = DayRange.day(s("from_day"))?.toString(),
                toDay = DayRange.day(s("to_day"))?.toString()
            ).let { if (it.whenSel == CUSTOM) it else it.copy(fromDay = null, toDay = null) }
        }
    }
}

/**
 * A custom range of local days in a filter (§2.5 📅), kept in the filter's string as
 * "2026-12-01..2026-12-10" and sent to `leads_list` as {from, to}. Both ends count.
 */
object DayRange {
    private const val SEP = ".."

    fun day(s: String?): LocalDate? = s?.takeIf {
        Regex("\\d{4}-\\d{2}-\\d{2}").matches(it)
    }?.let { runCatching { LocalDate.parse(it) }.getOrNull() }

    /** The range string for two days, in order; one day when [to] is null. */
    fun of(from: LocalDate, to: LocalDate? = null): String {
        val b = to ?: from
        return if (b < from) "$b$SEP$from" else "$from$SEP$b"
    }

    /** The two days of a range string, or null for a plain choice such as "today". */
    fun parse(v: String?): Pair<LocalDate, LocalDate>? {
        val parts = v?.split(SEP)?.takeIf { it.size == 2 } ?: return null
        val a = day(parts[0]) ?: return null
        val b = day(parts[1]) ?: return null
        return a to b
    }

    fun json(v: String): kotlinx.serialization.json.JsonElement = parse(v)?.let { (a, b) ->
        JsonObject(mapOf("from" to JsonPrimitive(a.toString()), "to" to JsonPrimitive(b.toString())))
    } ?: JsonPrimitive(v)

    /** Reads {from, to}; a missing side copies the other, broken values give null. */
    fun from(o: JsonObject): String? {
        val a = day((o["from"] as? JsonPrimitive)?.contentOrNull)
        val b = day((o["to"] as? JsonPrimitive)?.contentOrNull)
        val first = a ?: b ?: return null
        return of(first, b ?: a)
    }
}

/** What the ⚡ Activity filter found on one lead (`leads_list` row `activity`): count, last time, by whom. */
@Serializable
data class ActivityHit(val n: Int = 0, val at: String? = null, val by: String? = null, val info: String? = null)

/** A saved view (D306): the person's own, or shared with everyone or some roles. */
@Serializable
data class SavedFilter(
    val id: String,
    val name: String,
    val filters: JsonObject = JsonObject(emptyMap()),
    @SerialName("is_shared") val isShared: Boolean = false,
    @SerialName("owner_id") val ownerId: String? = null,
    /** The sort's key (`LeadSort.key`); null keeps the list's sort. */
    val sort: String? = null,
    /** The grouping's key (`LeadGroup.key`); null keeps the list's grouping. */
    @SerialName("group_by") val groupBy: String? = null,
    /** For a shared view: the roles it is for; null = everyone. */
    @SerialName("role_keys") val roleKeys: List<String>? = null,
    /** Meant for me, so it gets a chip on the list. */
    val chip: Boolean = true,
    @SerialName("can_edit") val canEdit: Boolean = false
) {
    /** The list shows exactly this view. */
    fun matches(current: LeadFilters, currentSort: String, currentGroup: String? = null): Boolean =
        LeadFilters.from(filters) == current && (sort == null || sort == currentSort) && (groupBy == null || groupBy == currentGroup)
}

@Serializable
data class ViewRole(val key: String, @SerialName("name_en") val nameEn: String, @SerialName("name_bn") val nameBn: String? = null)

/** `list_views`: the views I see, and whether I may share mine. */
@Serializable
data class ListViews(
    val views: List<SavedFilter> = emptyList(),
    @SerialName("can_share") val canShare: Boolean = false,
    val roles: List<ViewRole> = emptyList()
)

/** The pick lists of the filter sheet that are not in [Lookups]. */
data class FilterLists(
    val tags: List<TagItem> = emptyList(),
    val campaigns: List<LookupItem> = emptyList(),
    val leadTypes: List<LookupItem> = emptyList(),
    val people: List<HandoverPerson> = emptyList(),
    val batches: List<BatchChoice> = emptyList(),
    /** Open branches and departments for the Branch and Department filters (D289); empty hides them. */
    val branches: List<StructBranch> = emptyList(),
    val departments: List<Department> = emptyList(),
    /** The institution's own fields in use (D382); empty hides their filter. */
    val ownFields: List<FieldDef> = emptyList()
)

/** An open batch, for the Batch filter ("course · batch"). */
@Serializable
data class BatchChoice(
    val id: String,
    val name: String,
    @SerialName("course_id") val courseId: String? = null,
    @SerialName("is_active") val isActive: Boolean = true,
    @SerialName("sort_order") val sortOrder: Int = 0
)

/**
 * Whether the 📄 papers badge shows on a lead's card (§2.4, `lead_cards.papers_from`): on admitted
 * leads, and on open leads from the start stage onward ("all" = every stage; "auto" = the stage
 * named Partial…, or every stage when there is none).
 */
fun papersBadgeShown(stage: Stage?, admitted: Boolean, papersFrom: String, stages: List<Stage>): Boolean {
    if (admitted) return true
    if (stage == null || !stage.isOpen) return false
    val start = when (papersFrom) {
        LeadCardsConfig.ALL -> null
        LeadCardsConfig.AUTO -> LeadCardsConfig.autoStage(stages)
        else -> stages.firstOrNull { it.id == papersFrom } ?: LeadCardsConfig.autoStage(stages)
    } ?: return true
    return stage.sortOrder >= start.sortOrder
}

/**
 * `leads_next_call_counts()`: open leads I can see, by next-call day (D274). The filter sheet shows
 * them on its Next call chips; "week" is today to seven days on, like the filter.
 */
@Serializable
data class NextCallCounts(
    val overdue: Int = 0,
    val today: Int = 0,
    val tomorrow: Int = 0,
    @SerialName("this_week") val thisWeek: Int = 0,
    val later: Int = 0,
    @SerialName("not_set") val notSet: Int = 0
) {
    fun forChip(key: String): Int? = when (key) {
        "overdue" -> overdue
        "today" -> today
        "tomorrow" -> tomorrow
        "week" -> today + tomorrow + thisWeek
        "not_set" -> notSet
        else -> null
    }
}
