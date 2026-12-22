package com.sparcleads.atracker.feature.leads

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.FilterLists
import com.sparcleads.atracker.core.model.LeadFilters
import com.sparcleads.atracker.core.model.LeadFiltersConfig
import com.sparcleads.atracker.core.model.ListViews
import com.sparcleads.atracker.core.model.Lookups
import kotlinx.coroutines.launch

/** The Leads list's filter sheet for the SMS Center (D312): the same filters and saved views; the count is who would get the SMS. */
@Composable
internal fun SmsFilterSheet(
    repo: LeadRepository,
    start: LeadFilters,
    countFor: suspend (LeadFilters) -> Int?,
    onApply: (LeadFilters) -> Unit,
    onBack: () -> Unit
) {
    val scope = rememberCoroutineScope()
    var lookups by remember { mutableStateOf(Lookups()) }
    var lists by remember { mutableStateOf(FilterLists()) }
    var views by remember { mutableStateOf(ListViews()) }
    var order by remember { mutableStateOf(LeadFiltersConfig.DEFAULT) }
    var aiChance by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    LaunchedEffect(Unit) {
        launch { repo.lookups().onSuccess { lookups = it }.onFailure { error = it.message } }
        launch { repo.filterLists().onSuccess { lists = it } }
        launch { repo.leadFilterSettings().onSuccess { order = LeadFiltersConfig.from(it.value).fields } }
        launch { repo.aiChanceCanView().onSuccess { aiChance = it } }
    }
    LaunchedEffect(reload) { repo.listViews().onSuccess { views = it } }
    LeadFilterBody(
        start = start,
        order = order,
        lookups = lookups,
        lists = lists,
        aiChance = aiChance,
        saved = views.views,
        me = repo.currentUserId(),
        canShare = views.canShare,
        error = error,
        countFor = countFor,
        onApply = onApply,
        roles = views.roles,
        onApplyView = { onApply(LeadFilters.from(it.filters)) },
        onSave = { e ->
            error = null
            scope.launch {
                repo.savedFilterSave(e.id, e.name.trim(), e.filters.toJson(), e.shared, e.roles, e.sort, e.group)
                    .onSuccess { reload++ }
                    .onFailure { error = it.message }
            }
        },
        onDeleteSaved = { v ->
            error = null
            scope.launch { repo.savedFilterDelete(v.id).onSuccess { reload++ }.onFailure { error = it.message } }
        },
        applyText = S.string.smsc_filter_apply_n to S.string.smsc_filter_apply,
        onBack = onBack
    )
}
