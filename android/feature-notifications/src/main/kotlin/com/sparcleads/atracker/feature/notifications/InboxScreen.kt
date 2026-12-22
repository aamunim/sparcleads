package com.sparcleads.atracker.feature.notifications

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.Notice
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.LinkText
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Tone
import java.time.Instant
import java.time.ZoneId

/** The inbox (§1.15, mockup #12): banners, then today, yesterday and earlier groups of notices. */
@Composable
fun InboxScreen(vm: InboxViewModel, notificationsAllowed: Boolean, onTurnOn: () -> Unit, onOpen: (Notice) -> Unit, onBack: () -> Unit) {
    val state by vm.state.collectAsStateWithLifecycle()
    var testMessage by remember { mutableStateOf<String?>(null) }
    val testTemplate = stringResource(S.string.inbox_test_sent)
    InboxContent(
        state = state,
        notificationsAllowed = notificationsAllowed,
        testMessage = testMessage,
        onTurnOn = onTurnOn,
        onTest = { vm.sendTest { n -> testMessage = String.format(testTemplate, n) } },
        onMarkAll = vm::markAllRead,
        onRetry = vm::refresh,
        onMore = vm::loadMore,
        onOpen = {
            vm.open(it)
            onOpen(it)
        },
        onBack = onBack
    )
}

/** The inbox without its view model, for screenshots. */
@Composable
fun InboxContent(
    state: InboxState,
    notificationsAllowed: Boolean,
    testMessage: String?,
    onTurnOn: () -> Unit,
    onTest: () -> Unit,
    onMarkAll: () -> Unit,
    onRetry: () -> Unit,
    onMore: () -> Unit,
    onOpen: (Notice) -> Unit,
    onBack: () -> Unit,
    now: Instant = remember { Instant.now() },
    zone: ZoneId = ZoneId.of("Asia/Dhaka")
) {
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.inbox_title), onBack = onBack) {
            if (state.counts.current > 0) LinkText(stringResource(S.string.inbox_mark_all), onClick = onMarkAll, underline = false)
        }
        when {
            state.error && state.notices.isEmpty() -> EmptyState(
                stringResource(S.string.inbox_load_error),
                icon = AtIcons.WifiOff,
                action = stringResource(S.string.common_retry),
                onAction = onRetry
            )
            state.loading && state.notices.isEmpty() -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = c.primary)
            }
            else -> {
                val today = now.atZone(zone).toLocalDate()
                val groups = state.notices.groupBy { n ->
                    val d = NoticeFormat.day(n.createdAt, zone)
                    when (d) {
                        today -> 0
                        today.minusDays(1) -> 1
                        else -> 2
                    }
                }
                LazyColumn(
                    Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(start = AtSpace.screen, end = AtSpace.screen, bottom = 24.dp),
                    verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
                ) {
                    if (!notificationsAllowed) {
                        item {
                            Banner(
                                stringResource(S.string.inbox_permission_off),
                                c.warn,
                                icon = AtIcons.Bell,
                                action = stringResource(S.string.inbox_permission_turn_on),
                                onAction = onTurnOn
                            )
                        }
                    }
                    state.counts.elsewhere.forEach { e ->
                        item { Banner(stringResource(S.string.inbox_elsewhere, e.unread, e.name), c.info, icon = AtIcons.Inbox) }
                    }
                    if (state.notices.isEmpty()) {
                        item { EmptyState(stringResource(S.string.inbox_empty), icon = AtIcons.Bell) }
                    }
                    listOf(0, 1, 2).forEach { g ->
                        val list = groups[g].orEmpty()
                        if (list.isNotEmpty()) {
                            item(key = "h$g") {
                                CapText(
                                    stringResource(
                                        when (g) {
                                            0 -> S.string.inbox_today
                                            1 -> S.string.inbox_yesterday
                                            else -> S.string.inbox_earlier
                                        }
                                    ),
                                    Modifier.padding(start = 4.dp, top = 4.dp)
                                )
                            }
                            item(key = "g$g") { RowGroup(rows = list.map { n -> @Composable { NoticeRow(n, now, onOpen) } }) }
                        }
                    }
                    if (!state.endReached && state.notices.isNotEmpty()) {
                        item {
                            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                                LinkText(stringResource(S.string.inbox_more), onMore)
                            }
                        }
                    }
                    item {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            LinkText(stringResource(S.string.inbox_test), onTest)
                            testMessage?.let { Text(it, style = At.type.bodySmall, color = c.textMuted) }
                        }
                    }
                }
            }
        }
    }
}

/** The icon and colour of a notice, by its kind (§1.15 kinds catalogue). */
@Composable
private fun kindLook(kind: String, urgent: Boolean): Pair<ImageVector, Tone> {
    val c = At.colors
    if (urgent) return AtIcons.TriangleAlert to c.danger
    return when (kind) {
        "assigned", "auto_assigned" -> AtIcons.UserPlus to c.info
        "handover" -> AtIcons.Handshake to c.warn
        "follow_up", "speed_to_lead" -> AtIcons.Phone to c.ok
        "no_contact" -> AtIcons.Clock to c.warn
        "rule_notify", "rule_paused" -> AtIcons.Settings to c.warn
        "missed_call" -> AtIcons.PhoneMissed to c.danger
        "visit", "event" -> AtIcons.MapPin to c.teal
        "outcome", "lead_admitted" -> AtIcons.CircleCheck to c.ok
        "admission_steps", "admission_to_check" -> AtIcons.ListChecks to c.info
        "lead_merged" -> AtIcons.GitMerge to c.sky
        "discount", "billing" -> AtIcons.Landmark to c.info
        "security" -> AtIcons.TriangleAlert to c.danger
        "sync_nudge" -> AtIcons.Smartphone to c.ok
        "opt_out" -> AtIcons.Ban to c.neutral
        "export" -> AtIcons.FileText to c.neutral
        else -> AtIcons.Bell to c.neutral
    }
}

@Composable
private fun NoticeRow(n: Notice, now: Instant, onOpen: (Notice) -> Unit) {
    val c = At.colors
    val unread = n.readAt == null
    val time = when (val t = NoticeFormat.time(n.createdAt, now)) {
        NoticeTime.Now -> stringResource(S.string.inbox_time_now)
        is NoticeTime.Minutes -> stringResource(S.string.inbox_time_minutes, t.n)
        is NoticeTime.Hours -> stringResource(S.string.inbox_time_hours, t.n)
        is NoticeTime.Date -> t.text
    }
    val (icon, tone) = kindLook(n.kind, n.urgent)
    Row(
        Modifier
            .fillMaxWidth()
            .background(if (n.urgent && unread) c.danger.bg.copy(alpha = 0.45f) else c.surface)
            .clickable(role = Role.Button) { onOpen(n) }
            .padding(horizontal = 14.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Box(Modifier.size(32.dp).clip(CircleShape).background(tone.bg), contentAlignment = Alignment.Center) {
            Icon(icon, null, Modifier.size(16.dp), tint = tone.fg)
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(NoticeFormat.title(n.title), style = At.type.name, color = c.text)
            Text(
                listOf(n.body, time).filter { it.isNotBlank() }.joinToString(" · "),
                style = At.type.bodySmall.copy(fontSize = 13.5.sp),
                color = c.textMuted,
                maxLines = 4,
                overflow = TextOverflow.Ellipsis
            )
        }
        if (unread) Box(Modifier.padding(top = 6.dp).size(8.dp).clip(CircleShape).background(c.primary))
    }
}
