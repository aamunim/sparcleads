package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/** `app_settings.student_card_design` (D309): what a card of the Students list shows, for everyone. */
data class StudentCardDesign(
    val facts: List<String> = listOf("course", "batch", "section", "admitted"),
    /** The marks beside the name; each shows only when it applies. */
    val marks: List<String> = MARKS,
    val actions: List<String> = emptyList()
) {
    fun toggleFact(key: String) = copy(facts = toggle(facts, key, MAX_FACTS))
    fun toggleMark(key: String) = copy(marks = toggle(marks, key, MARKS.size))
    fun toggleAction(key: String) = copy(actions = toggle(actions, key, ACTIONS.size))

    fun toJson(): JsonObject = JsonObject(
        mapOf("facts" to array(facts), "marks" to array(marks), "actions" to array(actions))
    )

    companion object {
        const val MAX_FACTS = 4
        val FACTS = listOf("course", "batch", "section", "admitted", "phone", "assigned_to", "guardian", "next_call")
        val MARKS = listOf("steps", "fee_due", "papers", "student_ref")
        val ACTIONS = listOf("call", "whatsapp")

        private fun array(l: List<String>) = JsonArray(l.map(::JsonPrimitive))
        private fun toggle(list: List<String>, key: String, max: Int) = when {
            key in list -> list - key
            list.size < max -> list + key
            else -> list
        }

        private fun known(e: JsonElement?, all: List<String>) =
            (e as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }?.filter { it in all }?.distinct()

        /** Parts this app does not know are left out; a missing part keeps its default. */
        fun from(o: JsonObject): StudentCardDesign {
            val d = StudentCardDesign()
            return StudentCardDesign(
                facts = known(o["facts"], FACTS)?.take(MAX_FACTS) ?: d.facts,
                marks = known(o["marks"], MARKS) ?: d.marks,
                actions = known(o["actions"], ACTIONS) ?: d.actions
            )
        }
    }
}

/** What the Students list is narrowed to, as a view keeps it (D309). The year is not part of a view. */
data class StudentPicks(val chip: String = "all", val courseId: String? = null, val sort: String = "newest") {
    val isPlain: Boolean get() = this == StudentPicks()

    fun toJson(): JsonObject = JsonObject(
        buildMap {
            if (chip != "all") put("chip", JsonPrimitive(chip))
            courseId?.let { put("course_id", JsonPrimitive(it)) }
        }
    )

    /** The picks after tapping [view]; a view without a sort keeps the list's. */
    fun with(view: SavedFilter) = StudentPicks(text(view, "chip") ?: "all", text(view, "course_id"), view.sort ?: sort)

    fun shows(view: SavedFilter): Boolean = with(view) == this

    private fun text(view: SavedFilter, key: String) = (view.filters[key] as? JsonPrimitive)?.contentOrNull
}
