package com.sparcleads.atracker.core.data

import android.content.Context
import com.sparcleads.atracker.core.model.LeadFilters
import com.sparcleads.atracker.core.model.LeadGroup
import com.sparcleads.atracker.core.model.LeadSort
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

/** The 📌 "keep in place" pin of the Leads list (D278): its sort, chips and filters, kept on this phone per institution. */
object LeadsPinStore {
    private const val FILE = "leads_pin"

    private fun prefs(context: Context) = context.applicationContext.getSharedPreferences(FILE, Context.MODE_PRIVATE)

    /** The kept list settings, or null when nothing is pinned. The search is never kept. */
    fun load(context: Context, institutionId: String?): LeadQuery? {
        val text = prefs(context).getString(key(institutionId), null) ?: return null
        return runCatching { decode(Json.parseToJsonElement(text).jsonObject) }.getOrNull()
    }

    fun save(context: Context, institutionId: String?, query: LeadQuery?) {
        val e = prefs(context).edit()
        if (query == null) e.remove(key(institutionId)) else e.putString(key(institutionId), encode(query).toString())
        e.apply()
    }

    private fun key(institutionId: String?) = "q-" + (institutionId ?: "none")

    fun encode(q: LeadQuery): JsonObject = buildJsonObject {
        put("sort", q.sort.key)
        put("mine", q.mine)
        put("starred", q.starred)
        put("closed", q.includeClosed)
        put("ai_hot", q.aiHot)
        put("filters", q.filters.toJson())
        q.group?.let { put("group", it.key) }
    }

    fun decode(o: JsonObject): LeadQuery {
        fun flag(k: String) = o[k]?.jsonPrimitive?.booleanOrNull ?: false
        val sortKey = o["sort"]?.jsonPrimitive?.contentOrNull
        return LeadQuery(
            sort = LeadSort.entries.firstOrNull { it.key == sortKey } ?: LeadSort.NEXT_CALL,
            mine = flag("mine"),
            starred = flag("starred"),
            includeClosed = flag("closed"),
            aiHot = flag("ai_hot"),
            filters = (o["filters"] as? JsonObject)?.let { LeadFilters.from(it) } ?: LeadFilters(),
            group = LeadGroup.of(o["group"]?.jsonPrimitive?.contentOrNull)
        )
    }
}
