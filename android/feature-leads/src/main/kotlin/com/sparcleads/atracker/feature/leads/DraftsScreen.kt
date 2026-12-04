package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.LeadDraft
import com.sparcleads.atracker.core.model.LeadDrafts
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Avatar
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.RowGroup
import java.time.Instant
import java.time.ZoneId

/** "Unsaved leads (N)": continue or discard each draft (§2.55 item 3). */
@Composable
fun DraftsScreen(hook: DraftHook?, zone: ZoneId, onContinue: (String) -> Unit, onDiscarded: (LeadDraft) -> Unit, onBack: () -> Unit) {
    var drafts by remember { mutableStateOf(hook?.let { it.store.list(it.userId, it.institutionId) }.orEmpty()) }
    BackHandler(onBack = onBack)
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(
            stringResource(S.string.draft_list_title, drafts.size),
            onBack = onBack,
            subtitle = stringResource(S.string.draft_list_hint)
        )
        LazyColumn(
            Modifier.fillMaxSize(),
            contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 24.dp)
        ) {
            if (drafts.isEmpty()) {
                item { EmptyState(stringResource(S.string.draft_none), icon = AtIcons.FileText) }
            } else {
                item {
                    RowGroup(
                        rows = drafts.map<LeadDraft, @Composable () -> Unit> { d ->
                            {
                                ListLine(
                                    title = LeadDrafts.label(d),
                                    sub = LeadTime.dayTime(Instant.ofEpochMilli(d.updatedAt).toString(), zone),
                                    leading = { Avatar(LeadDrafts.label(d), size = 40.dp, letters = 2) },
                                    onClick = { onContinue(d.id) }
                                ) {
                                    AtButton(
                                        stringResource(S.string.draft_discard),
                                        {
                                            hook?.let { h -> h.store.remove(h.userId, h.institutionId, d.id) }
                                            drafts = drafts.filter { it.id != d.id }
                                            onDiscarded(d)
                                        },
                                        kind = ButtonKind.DangerOutline,
                                        compact = true
                                    )
                                }
                            }
                        }
                    )
                }
            }
        }
    }
}
