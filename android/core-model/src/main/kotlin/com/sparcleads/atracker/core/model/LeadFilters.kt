package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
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
    val courseIds: List<String> = emptyList(),
    val campaignIds: List<String> = emptyList(),
    val leadTypeIds: List<String> = emptyList(),
    val added: String? = null,
    val lastContacted: String? = null,
    val contactBy: String? = null
) {
    /** How many filter groups are in use (the number on the Filters chip). */
    val count: Int get() = active().size

    val isEmpty: Boolean get() = count == 0

    /** The `lead_filters` keys in use. */
    fun active(): List<String> = buildList {
        if (nextCall != null) add("next_call")
        if (ratings.isNotEmpty()) add("rating")
        if (aiLevels.isNotEmpty()) add("ai_chance")
        if (stageIds.isNotEmpty()) add("stage")
        if (tagIds.isNotEmpty()) add("tags")
        if (assignedTo.isNotEmpty()) add("assigned_to")
        if (sourceIds.isNotEmpty()) add("source")
        if (courseIds.isNotEmpty()) add("course")
        if (campaignIds.isNotEmpty()) add("campaign")
        if (leadTypeIds.isNotEmpty()) add("lead_type")
        if (added != null) add("added")
        if (lastContacted != null) add("last_contacted")
        if (contactBy != null) add("contact_by")
    }

    /** Clears one group (by its `lead_filters` key). */
    fun without(key: String): LeadFilters = when (key) {
        "next_call" -> copy(nextCall = null)
        "rating" -> copy(ratings = emptyList())
        "ai_chance" -> copy(aiLevels = emptyList())
        "stage" -> copy(stageIds = emptyList())
        "tags" -> copy(tagIds = emptyList())
        "assigned_to" -> copy(assignedTo = emptyList())
        "source" -> copy(sourceIds = emptyList())
        "course" -> copy(courseIds = emptyList())
        "campaign" -> copy(campaignIds = emptyList())
        "lead_type" -> copy(leadTypeIds = emptyList())
        "added" -> copy(added = null)
        "last_contacted" -> copy(lastContacted = null)
        "contact_by" -> copy(contactBy = null)
        else -> this
    }

    /** The `leads_list` argument keys (also what a saved filter stores). */
    fun toJson(): JsonObject = JsonObject(
        buildMap {
            fun list(k: String, v: List<String>) {
                if (v.isNotEmpty()) put(k, JsonArray(v.map { JsonPrimitive(it) }))
            }
            nextCall?.let { put("next_call", JsonPrimitive(it)) }
            list("ratings", ratings)
            list("ai_levels", aiLevels)
            list("stage_ids", stageIds)
            list("tag_ids", tagIds)
            list("assigned_to", assignedTo)
            list("source_ids", sourceIds)
            list("course_ids", courseIds)
            list("campaign_ids", campaignIds)
            list("lead_type_ids", leadTypeIds)
            added?.let { put("added", JsonPrimitive(it)) }
            lastContacted?.let { put("last_contacted", JsonPrimitive(it)) }
            contactBy?.let { put("contact_by", JsonPrimitive(it)) }
        }
    )

    companion object {
        /** The filters this version of the app can show, as `lead_filters` keys. */
        val SUPPORTED = setOf(
            "next_call", "rating", "ai_chance", "stage", "tags", "assigned_to", "source", "course", "campaign",
            "lead_type", "added", "last_contacted", "contact_by"
        )
        val NEXT_CALL = listOf("overdue", "today", "tomorrow", "week", "not_set")
        val RATINGS = listOf("hot", "warm", "cold", "none")
        val AI_LEVELS = listOf("hot", "warm", "cold")
        val ADDED = listOf("today", "7d", "30d", "month")
        val LAST_CONTACTED = listOf("never", "today", "7d", "no_7d", "no_30d")
        val CONTACT_BY = listOf("has_phone", "wa_only", "wa_number", "wa_username")

        /** Reads a saved filter; unknown keys and values are ignored, date ranges are not kept. */
        fun from(o: JsonObject): LeadFilters {
            fun list(k: String) = (o[k] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.orEmpty()
            fun one(k: String, allowed: List<String>) = (o[k] as? JsonPrimitive)?.contentOrNull?.takeIf { it in allowed }
            return LeadFilters(
                nextCall = one("next_call", NEXT_CALL),
                ratings = list("ratings").filter { it in RATINGS },
                aiLevels = list("ai_levels").filter { it in AI_LEVELS },
                stageIds = list("stage_ids"),
                tagIds = list("tag_ids"),
                assignedTo = list("assigned_to"),
                sourceIds = list("source_ids"),
                courseIds = list("course_ids"),
                campaignIds = list("campaign_ids"),
                leadTypeIds = list("lead_type_ids"),
                added = one("added", ADDED),
                lastContacted = one("last_contacted", LAST_CONTACTED),
                contactBy = one("contact_by", CONTACT_BY)
            )
        }

        /** Adds or removes one value of a list filter. */
        fun toggle(list: List<String>, v: String) = if (v in list) list - v else list + v
    }
}

/** A row of `saved_filters`: the person's own and the ones shared with everyone. */
@Serializable
data class SavedFilter(
    val id: String,
    val name: String,
    val filters: JsonObject = JsonObject(emptyMap()),
    @SerialName("is_shared") val isShared: Boolean = false,
    @SerialName("owner_id") val ownerId: String? = null,
    @SerialName("sort_order") val sortOrder: Int = 0
)

/** The pick lists of the filter sheet that are not in [Lookups]. */
data class FilterLists(
    val tags: List<TagItem> = emptyList(),
    val campaigns: List<LookupItem> = emptyList(),
    val leadTypes: List<LookupItem> = emptyList(),
    val people: List<HandoverPerson> = emptyList()
)
