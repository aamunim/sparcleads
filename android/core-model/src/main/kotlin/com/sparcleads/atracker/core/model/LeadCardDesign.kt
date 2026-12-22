package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/** A badge of the lead card (D307): shows [text] in [color] while [on] is [value]. */
data class CardBadge(val on: String, val value: String, val color: String, val text: String) {
    fun shows(row: LeadRow, facts: CardFacts?, daysInStage: Int?): Boolean = when (on) {
        "rating" -> row.rating == value
        "source" -> row.sourceId == value
        "course" -> value in row.courseIds
        "fee" -> facts?.fee == value
        "stage_days" -> row.closedAt == null && value.toIntOrNull()?.let { (daysInStage ?: 0) >= it } == true
        "not_called" -> row.closedAt == null && row.lastContactedAt == null
        else -> when (val v = facts?.custom?.get(on.removePrefix(LeadCardDesign.FIELD))) {
            is JsonPrimitive -> v.contentOrNull == value
            is JsonArray -> v.any { (it as? JsonPrimitive)?.contentOrNull == value }
            else -> false
        }
    }
}

/** `app_settings.lead_card_design` (D307): what a card of the Leads list shows, for everyone. */
data class LeadCardDesign(
    val facts: List<String> = listOf("course", "source"),
    val badges: List<CardBadge> = emptyList(),
    /** The buttons, left to right. */
    val actions: List<String> = listOf("whatsapp", "call")
) {
    /** `lead_card_facts` has to be asked: the list's own rows do not carry these. */
    val needsFacts: Boolean get() = (facts + badges.map { it.on }).any { it in ASKED || it.startsWith(FIELD) }
    val usesFields: Boolean get() = (facts + badges.map { it.on }).any { it.startsWith(FIELD) }

    fun toggleFact(key: String) = copy(facts = toggle(facts, key, MAX_FACTS))
    fun toggleAction(key: String) = copy(actions = toggle(actions, key, MAX_ACTIONS))

    /** Without own fields that are gone or no longer "show on card". */
    fun onlyFields(keys: Set<String>): LeadCardDesign {
        fun ok(k: String) = !k.startsWith(FIELD) || k.removePrefix(FIELD) in keys
        return copy(facts = facts.filter(::ok), badges = badges.filter { ok(it.on) })
    }

    fun toJson(): JsonObject = JsonObject(
        mapOf(
            "facts" to JsonArray(facts.map(::JsonPrimitive)),
            "badges" to JsonArray(
                badges.map {
                    JsonObject(
                        mapOf(
                            "when" to JsonPrimitive(it.on),
                            "is" to JsonPrimitive(it.value),
                            "color" to JsonPrimitive(it.color),
                            "text" to JsonPrimitive(it.text)
                        )
                    )
                }
            ),
            "actions" to JsonArray(actions.map(::JsonPrimitive))
        )
    )

    companion object {
        const val FIELD = "field:"
        const val MAX_FACTS = 4
        const val MAX_BADGES = 5
        const val MAX_ACTIONS = 3
        val FACTS = listOf("course", "source", "phone", "assigned_to", "guardian", "stage_days", "fee", "added")
        val ACTIONS = listOf("call", "whatsapp", "sms", "note", "next_call")
        val COLORS = listOf("red", "amber", "green", "blue", "purple", "grey")
        val CONDITIONS = listOf("rating", "source", "course", "fee", "stage_days", "not_called")
        val STAGE_DAYS = listOf("3", "5", "7", "10", "15", "30")
        private val ASKED = setOf("assigned_to", "guardian", "fee")

        private fun toggle(list: List<String>, key: String, max: Int) = when {
            key in list -> list - key
            list.size < max -> list + key
            else -> list
        }

        private fun strings(e: JsonElement?) = (e as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }

        /** Parts this app does not know are left out; a missing part keeps its default. */
        fun from(o: JsonObject): LeadCardDesign {
            val d = LeadCardDesign()
            return LeadCardDesign(
                facts = strings(o["facts"])?.filter { it in FACTS || it.startsWith(FIELD) }?.distinct()?.take(MAX_FACTS) ?: d.facts,
                badges = (o["badges"] as? JsonArray).orEmpty().mapNotNull { e ->
                    val b = e as? JsonObject ?: return@mapNotNull null
                    fun s(k: String) = (b[k] as? JsonPrimitive)?.contentOrNull
                    val on = s("when")?.takeIf { it in CONDITIONS || it.startsWith(FIELD) } ?: return@mapNotNull null
                    CardBadge(on, s("is").orEmpty(), s("color") ?: "grey", s("text") ?: return@mapNotNull null)
                }.take(MAX_BADGES),
                actions = strings(o["actions"])?.filter { it in ACTIONS }?.distinct()?.take(MAX_ACTIONS) ?: d.actions
            )
        }
    }
}

/** A row of `lead_card_facts`. */
@Serializable
data class CardFacts(
    @SerialName("lead_id") val leadId: String,
    val assignee: String? = null,
    val guardian: String? = null,
    /** negotiating, discount_waiting, discount_given, final or paid. */
    val fee: String? = null,
    val custom: JsonObject = JsonObject(emptyMap())
)
