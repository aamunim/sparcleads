package com.sparcleads.atracker.feature.notifications

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.Notice
import com.sparcleads.atracker.core.ui.BackButton
import com.sparcleads.atracker.core.ui.TextButton
import java.time.Instant

@Composable
fun InboxScreen(vm: InboxViewModel, notificationsAllowed: Boolean, onTurnOn: () -> Unit, onOpen: (Notice) -> Unit, onBack: () -> Unit) {
    val state by vm.state.collectAsStateWithLifecycle()
    var testMessage by remember { mutableStateOf<String?>(null) }
    val testTemplate = stringResource(S.string.inbox_test_sent)
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding()) {
            Row(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                BackButton(onBack)
                Text(stringResource(S.string.inbox_title), style = MaterialTheme.typography.titleLarge, modifier = Modifier.weight(1f))
                if (state.counts.current > 0) {
                    TextButton(onClick = vm::markAllRead) { Text(stringResource(S.string.inbox_mark_all)) }
                }
            }
            if (!notificationsAllowed) {
                Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(S.string.inbox_permission_off), modifier = Modifier.weight(1f))
                    TextButton(onClick = onTurnOn) { Text(stringResource(S.string.inbox_permission_turn_on)) }
                }
            }
            state.counts.elsewhere.forEach { e ->
                Text(
                    stringResource(S.string.inbox_elsewhere, e.unread, e.name),
                    style = MaterialTheme.typography.bodySmall,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 2.dp)
                )
            }
            Row(Modifier.padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                TextButton(onClick = { vm.sendTest { n -> testMessage = String.format(testTemplate, n) } }) {
                    Text(stringResource(S.string.inbox_test))
                }
                testMessage?.let { Text(it, style = MaterialTheme.typography.bodySmall) }
            }
            HorizontalDivider()
            when {
                state.error && state.notices.isEmpty() -> Column(Modifier.padding(16.dp)) {
                    Text(stringResource(S.string.inbox_load_error))
                    TextButton(onClick = vm::refresh) { Text(stringResource(S.string.common_retry)) }
                }
                state.loading && state.notices.isEmpty() -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator()
                }
                state.notices.isEmpty() -> Text(stringResource(S.string.inbox_empty), modifier = Modifier.padding(16.dp))
                else -> NoticeList(state, onOpen = {
                    vm.open(it)
                    onOpen(it)
                }, onMore = vm::loadMore)
            }
        }
    }
}

@Composable
private fun NoticeList(state: InboxState, onOpen: (Notice) -> Unit, onMore: () -> Unit) {
    val now = remember { Instant.now() }
    LazyColumn(Modifier.fillMaxSize()) {
        items(state.notices, key = { it.id }) { n ->
            NoticeRow(n, now, onOpen)
            HorizontalDivider()
        }
        if (!state.endReached) {
            item {
                TextButton(onClick = onMore, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.inbox_more)) }
            }
        }
    }
}

@Composable
private fun NoticeRow(n: Notice, now: Instant, onOpen: (Notice) -> Unit) {
    val unread = n.readAt == null
    val time = when (val t = NoticeFormat.time(n.createdAt, now)) {
        NoticeTime.Now -> stringResource(S.string.inbox_time_now)
        is NoticeTime.Minutes -> stringResource(S.string.inbox_time_minutes, t.n)
        is NoticeTime.Hours -> stringResource(S.string.inbox_time_hours, t.n)
        is NoticeTime.Date -> t.text
    }
    Row(
        modifier = Modifier.fillMaxWidth().clickable { onOpen(n) }.padding(horizontal = 16.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Column(Modifier.weight(1f)) {
            Text(
                NoticeFormat.title(n.title),
                fontWeight = if (unread) FontWeight.Bold else FontWeight.Normal,
                style = MaterialTheme.typography.bodyLarge
            )
            if (n.body.isNotBlank()) {
                Text(n.body, maxLines = 4, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodyMedium)
            }
            Text(time, style = MaterialTheme.typography.labelSmall)
        }
        if (unread) {
            Box(Modifier.padding(top = 6.dp).size(8.dp).clip(CircleShape).background(MaterialTheme.colorScheme.primary))
        }
    }
}
