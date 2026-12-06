package com.sparcleads.atracker.feature.leads

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.LeadDraft
import com.sparcleads.atracker.core.model.PhoneNumbers
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Avatar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.CircleIconButton
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.PillLink
import java.time.Instant
import java.time.ZoneId

/**
 * Drafts (§2.55, D224): half-filled Add lead forms and numbers kept from the call log or the
 * phonebook. Each can be finished, called or discarded (Undo is shown by the caller).
 */
@Composable
fun DraftsScreen(
    hook: DraftHook?,
    zone: ZoneId,
    onContinue: (String) -> Unit,
    onDiscarded: (LeadDraft) -> Unit,
    onBack: () -> Unit,
    onImport: (() -> Unit)? = null,
    /** Screenshot tests pass the drafts in; the app reads them from [hook]. */
    initial: List<LeadDraft>? = null
) {
    var drafts by remember { mutableStateOf(initial ?: hook?.let { it.store.list(it.userId, it.institutionId) }.orEmpty()) }
    BackHandler(onBack = onBack)
    val c = At.colors
    val context = LocalContext.current
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(
            stringResource(S.string.draft_list_title, drafts.size),
            onBack = onBack,
            subtitle = stringResource(S.string.draft_list_hint)
        ) {
            if (onImport != null) CircleIconButton(AtIcons.Plus, stringResource(S.string.phn_title), onImport)
        }
        LazyColumn(
            Modifier.fillMaxSize(),
            contentPadding = PaddingValues(16.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            item { Banner(stringResource(S.string.draft_info), c.info, icon = AtIcons.Info) }
            if (drafts.isEmpty()) {
                item { EmptyState(stringResource(S.string.draft_none), icon = AtIcons.FileText) }
            }
            items(drafts, key = { it.id }) { d ->
                DraftCard(
                    d,
                    zone,
                    onOpen = { onContinue(d.id) },
                    onCall = {
                        runCatching { context.startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:" + d.form.phone.trim()))) }
                    },
                    onDiscard = {
                        hook?.let { h -> h.store.remove(h.userId, h.institutionId, d.id) }
                        drafts = drafts.filter { it.id != d.id }
                        onDiscarded(d)
                    }
                )
            }
        }
    }
}

@Composable
private fun DraftCard(d: LeadDraft, zone: ZoneId, onOpen: () -> Unit, onCall: () -> Unit, onDiscard: () -> Unit) {
    val c = At.colors
    val f = d.form
    val missed = d.origin == LeadDraft.ORIGIN_CALL_LOG && PhoneNumbers.isMissed(d.callType)
    AtCard(onClick = onOpen, padding = PaddingValues(14.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            when {
                f.name.isNotBlank() -> Avatar(f.name, size = 40.dp)
                else -> Box(
                    Modifier.size(40.dp).clip(CircleShape).background(if (missed) c.danger.bg else c.surfaceMuted),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        if (missed) AtIcons.PhoneMissed else AtIcons.Phone,
                        null,
                        Modifier.size(18.dp),
                        tint = if (missed) c.danger.fg else c.textMuted
                    )
                }
            }
            Column(Modifier.weight(1f)) {
                Text(f.name.ifBlank { f.phone }, style = At.type.name.copy(fontSize = 15.5.sp), color = c.text, maxLines = 1)
                val sub = when {
                    d.origin == LeadDraft.ORIGIN_CALL_LOG && d.callAt != null -> listOfNotNull(
                        f.phone.takeIf { f.name.isNotBlank() },
                        stringResource(
                            when {
                                missed -> S.string.phn_missed
                                d.callType == PhoneNumbers.OUTGOING -> S.string.phn_outgoing
                                else -> S.string.phn_incoming
                            }
                        ),
                        stringResource(S.string.phn_times, d.calls).takeIf { d.calls > 1 },
                        LeadTime.dayTime(Instant.ofEpochMilli(d.callAt ?: 0L).toString(), zone)
                    ).joinToString(" · ")
                    f.name.isNotBlank() -> f.phone
                    else -> ""
                }
                if (sub.isNotBlank()) {
                    Text(
                        sub,
                        style = At.type.bodySmall.copy(fontSize = 12.5.sp),
                        color = if (missed) c.danger.fg else c.textMuted,
                        maxLines = 1
                    )
                }
            }
            when (d.origin) {
                LeadDraft.ORIGIN_CALL_LOG -> Pill(stringResource(S.string.draft_from_calls), c.sky, bold = true)
                LeadDraft.ORIGIN_CONTACTS -> Pill(stringResource(S.string.draft_from_contacts), c.teal, bold = true)
                else -> Pill(stringResource(S.string.draft_half), c.warn, bold = true)
            }
        }
        if (f.phoneIntro.isNotBlank()) IntroLine(f.phoneIntro)
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(
                LeadTime.dayTime(Instant.ofEpochMilli(d.updatedAt).toString(), zone).orEmpty(),
                style = At.type.bodySmall.copy(fontSize = 12.sp),
                color = c.textFaint,
                modifier = Modifier.weight(1f)
            )
            CircleIconButton(AtIcons.Trash2, stringResource(S.string.draft_discard), onDiscard)
            if (d.origin != LeadDraft.ORIGIN_FORM && f.phone.isNotBlank()) {
                PillLink(stringResource(S.string.draft_call), onCall, tone = c.ok, chevron = false)
            }
            PillLink(
                stringResource(if (d.origin == LeadDraft.ORIGIN_FORM) S.string.draft_finish else S.string.draft_make_lead),
                onOpen,
                filled = true
            )
        }
    }
}
