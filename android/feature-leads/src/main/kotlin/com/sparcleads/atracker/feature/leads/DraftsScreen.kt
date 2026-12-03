package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.LeadDraft
import com.sparcleads.atracker.core.model.LeadDrafts
import com.sparcleads.atracker.core.ui.BackButton
import com.sparcleads.atracker.core.ui.TextButton
import java.time.Instant
import java.time.ZoneId

/** "Unsaved leads (N)": continue or discard each draft (§2.55 item 3). */
@Composable
fun DraftsScreen(hook: DraftHook?, zone: ZoneId, onContinue: (String) -> Unit, onDiscarded: (LeadDraft) -> Unit, onBack: () -> Unit) {
    var drafts by remember { mutableStateOf(hook?.let { it.store.list(it.userId, it.institutionId) }.orEmpty()) }
    BackHandler(onBack = onBack)
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize()) {
            Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                BackButton(onBack)
                Text(stringResource(S.string.draft_list_title, drafts.size), style = MaterialTheme.typography.titleLarge)
            }
            if (drafts.isEmpty()) Text(stringResource(S.string.draft_none), Modifier.padding(16.dp))
            Text(
                stringResource(S.string.draft_list_hint),
                style = MaterialTheme.typography.bodySmall,
                modifier = Modifier.padding(horizontal = 16.dp)
            )
            LazyColumn(Modifier.fillMaxSize()) {
                items(drafts, key = { it.id }) { d ->
                    Row(
                        Modifier.fillMaxWidth().clickable { onContinue(d.id) }.padding(horizontal = 16.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Column(Modifier.weight(1f)) {
                            Text(LeadDrafts.label(d), style = MaterialTheme.typography.titleSmall)
                            Text(
                                LeadTime.dayTime(Instant.ofEpochMilli(d.updatedAt).toString(), zone).orEmpty(),
                                style = MaterialTheme.typography.bodySmall
                            )
                        }
                        TextButton(onClick = {
                            hook?.let { h -> h.store.remove(h.userId, h.institutionId, d.id) }
                            drafts = drafts.filter { it.id != d.id }
                            onDiscarded(d)
                        }) { Text(stringResource(S.string.draft_discard)) }
                    }
                    HorizontalDivider()
                }
            }
        }
    }
}
