package com.sparcleads.atracker.core.data

import com.sparcleads.atracker.core.model.LeadFilters
import com.sparcleads.atracker.core.model.LeadSort
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Test

class LeadsPinStoreTest {
    @Test fun roundTripKeepsSortChipsAndFilters() {
        val q = LeadQuery(
            search = "rafiq",
            sort = LeadSort.RECENTLY_CONTACTED,
            mine = true,
            starred = true,
            includeClosed = true,
            filters = LeadFilters(ratings = listOf("hot"), nextCall = "today", stageIds = listOf("s1", "s2"))
        )
        val back = LeadsPinStore.decode(Json.parseToJsonElement(LeadsPinStore.encode(q).toString()).jsonObject)
        // the search is never kept
        assertEquals(q.copy(search = ""), back)
    }

    @Test fun unknownSortFallsBackToNextCall() {
        val back = LeadsPinStore.decode(Json.parseToJsonElement("""{"sort": "gone", "mine": true}""").jsonObject)
        assertEquals(LeadQuery(mine = true), back)
    }
}
