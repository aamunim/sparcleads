package com.sparcleads.atracker.feature.leads

import android.content.Intent
import android.widget.Toast
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.SelfLink
import com.sparcleads.atracker.core.model.SelfLinkStatus
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.TextButton
import java.time.ZoneId
import kotlinx.coroutines.launch

// The lead page card "🔗 Self-service" (§6.4.2, §6.4.5): state, send a new link (shown once:
// copy or share), revoke, and the browsers unlocked with a code, which can be ended.

@Composable
internal fun SelfServiceCard(repo: LeadRepository, leadId: String, zone: ZoneId, base: String?) {
    var status by remember(leadId) { mutableStateOf<SelfLinkStatus?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var error by remember { mutableStateOf<String?>(null) }
    var fresh by remember(leadId) { mutableStateOf<String?>(null) }
    var showQr by remember { mutableStateOf(false) }
    var asking by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val c = At.colors
    LaunchedEffect(leadId, reload) { repo.selfLinkStatus(leadId).onSuccess { status = it } }
    val s = status ?: return
    if (!s.on) return
    fun act(block: suspend () -> Result<*>) {
        error = null
        scope.launch { block().onSuccess { reload++ }.onFailure { error = it.message } }
    }
    fun issue() {
        error = null
        scope.launch {
            repo.selfLinkIssue(leadId).onSuccess { r ->
                fresh = base?.let { SelfLink.url(it, r.token) }
                reload++
            }.onFailure { error = it.message }
        }
    }
    val copied = stringResource(S.string.rl_copied)
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            CapText(stringResource(S.string.ss_title))
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            if (s.active && s.fromForm) Text(stringResource(S.string.ss_from_form), style = At.type.bodySmall, color = c.textMuted)
            if (s.active) {
                Text(stringResource(S.string.ss_active_x, LeadTime.day(s.expiresAt, zone).orEmpty()), style = At.type.body, color = c.text)
                Text(
                    s.lastOpenedAt?.let { stringResource(S.string.ss_opened_x, LeadTime.dayTime(it, zone).orEmpty(), s.opens) }
                        ?: stringResource(S.string.ss_never_opened),
                    style = At.type.bodySmall,
                    color = c.textMuted
                )
            } else {
                Text(stringResource(S.string.ss_none), style = At.type.bodySmall, color = c.textMuted)
            }
            SelfFormLine(s, zone) { act { repo.selfFormReopen(leadId) } }
            fresh?.let { url ->
                Banner(stringResource(S.string.ss_once), c.warn, icon = AtIcons.TriangleAlert)
                Text(url, style = At.type.bodySmall, color = c.text)
                val message = stringResource(S.string.ss_message, url)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(onClick = {
                        copyText(context, url)
                        Toast.makeText(context, copied, Toast.LENGTH_SHORT).show()
                    }, modifier = Modifier.weight(1f)) { Text(stringResource(S.string.rl_copy)) }
                    OutlinedButton(onClick = {
                        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, message)
                        runCatching { context.startActivity(Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
                    }, modifier = Modifier.weight(1f)) { Text(stringResource(S.string.rl_share)) }
                }
                OutlinedButton(onClick = {
                    showQr = true
                }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.ev_show_qr)) }
            }
            if (s.canSend) {
                if (base == null) {
                    Text(stringResource(S.string.ss_no_web), style = At.type.bodySmall, color = c.textMuted)
                } else {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(onClick = {
                            if (s.active) asking = "new" else issue()
                        }, modifier = Modifier.weight(1f)) { Text(stringResource(if (s.active) S.string.ss_new else S.string.ss_send)) }
                        if (s.active) {
                            OutlinedButton(onClick = { asking = "revoke" }, modifier = Modifier.weight(1f)) {
                                Text(stringResource(S.string.ss_revoke))
                            }
                        }
                    }
                }
            }
            if (s.sessions.isNotEmpty()) {
                CapText(stringResource(S.string.ss_sessions))
                s.sessions.take(5).forEach { x ->
                    Text(
                        stringResource(
                            S.string.ss_session_x,
                            LeadTime.dayTime(x.at, zone).orEmpty(),
                            listOfNotNull(x.phone, SelfLink.device(x.device)).joinToString(" · ")
                        ),
                        style = At.type.bodySmall,
                        color = if (x.active) c.text else c.textMuted
                    )
                }
                if (s.canSend && s.sessions.any { it.active }) {
                    TextButton(onClick = { act { repo.selfSessionsEnd(leadId) } }) { Text(stringResource(S.string.ss_end_sessions)) }
                }
            }
        }
    }
    fresh?.takeIf { showQr }?.let { QrDialog(it, stringResource(S.string.ss_qr)) { showQr = false } }
    asking?.let { what ->
        AlertDialog(
            onDismissRequest = { asking = null },
            text = { Text(stringResource(if (what == "new") S.string.ss_new_q else S.string.ss_revoke_q)) },
            confirmButton = {
                TextButton(onClick = {
                    asking = null
                    if (what == "new") {
                        issue()
                    } else {
                        fresh = null
                        act { repo.selfLinkRevoke(leadId) }
                    }
                }) { Text(stringResource(if (what == "new") S.string.ss_new else S.string.ss_revoke)) }
            },
            dismissButton = { TextButton(onClick = { asking = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
}

/** Where the applicant's form stands and how many papers wait; a sent form can be opened again (D316). */
@Composable
internal fun SelfFormLine(s: SelfLinkStatus, zone: ZoneId, onReopen: () -> Unit) {
    val c = At.colors
    val day = LeadTime.dayTime(s.formAt, zone).orEmpty()
    when (s.form) {
        "submitted" -> Text(stringResource(S.string.ss_form_sent, day), style = At.type.body, color = c.ok.fg)
        "draft" -> Text(stringResource(S.string.ss_form_draft, day), style = At.type.bodySmall, color = c.textMuted)
        else -> if (s.active) Text(stringResource(S.string.ss_form_none), style = At.type.bodySmall, color = c.textMuted)
    }
    if (s.filesWaiting > 0) Text(stringResource(S.string.ss_files_wait, s.filesWaiting), style = At.type.bodySmall, color = c.warn.fg)
    if (s.form == "submitted" && s.canSend) TextButton(onClick = onReopen) { Text(stringResource(S.string.ss_form_reopen)) }
}
