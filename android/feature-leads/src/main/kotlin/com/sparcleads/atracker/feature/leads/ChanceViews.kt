package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ChanceAnswer
import com.sparcleads.atracker.core.model.ChanceLevels
import com.sparcleads.atracker.core.model.ChanceToday
import com.sparcleads.atracker.core.model.LeadChance
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.Tone
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

@Composable
internal fun chanceTone(level: String?): Tone = when (level) {
    "hot" -> At.colors.danger
    "warm" -> At.colors.warn
    else -> At.colors.info
}

@Composable
private fun levelLabel(level: String?): String = stringResource(
    when (level) {
        "hot" -> S.string.chance_hot
        "warm" -> S.string.chance_warm
        else -> S.string.chance_cold
    }
)

private fun objectionLabel(kind: String) = when (kind) {
    "fee" -> S.string.chance_obj_fee
    "family" -> S.string.chance_obj_family
    "distance" -> S.string.chance_obj_distance
    "time" -> S.string.chance_obj_time
    "other_college" -> S.string.chance_obj_other_college
    "job" -> S.string.chance_obj_job
    "doubt" -> S.string.chance_obj_doubt
    "documents" -> S.string.chance_obj_documents
    else -> S.string.chance_obj_other
}

/**
 * 🔮 Chance of admission on the lead page (§7.1 6.4): the chance, its level and change, why, doubts, next steps
 * and what to say, which AI answered (tabs when both did), and 🔄 Check now. Hidden for people who may not see it.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun ChanceCard(repo: LeadRepository, leadId: String, closed: Boolean) {
    var data by remember(leadId) { mutableStateOf<LeadChance?>(null) }
    var hidden by remember(leadId) { mutableStateOf(false) }
    var error by remember(leadId) { mutableStateOf<String?>(null) }
    var askAgain by remember { mutableStateOf(false) }
    var tab by remember(leadId) { mutableStateOf<String?>(null) }
    var polls by remember(leadId) { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(leadId, polls) {
        repo.aiChanceGet(leadId).onSuccess { data = it }.onFailure { hidden = true }
    }
    // while the look is waiting or running, look again a few times
    LaunchedEffect(data?.queued, polls) {
        if (data?.queued == true && polls < 20) {
            delay(5000)
            polls++
        }
    }
    val d = data
    if (hidden || d == null) return
    if (!d.ready && d.chance == null) return
    fun request(force: Boolean) {
        error = null
        scope.launch {
            repo.aiChanceRequest(leadId, force).onSuccess {
                if (it.asked == false) askAgain = true else data = it
                polls = 0
            }.onFailure { error = it.message }
        }
    }
    val c = At.colors
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                CapText(stringResource(S.string.chance_title), Modifier.weight(1f))
                if (d.queued) CircularProgressIndicator(Modifier.padding(2.dp), strokeWidth = 2.dp)
            }
            val answers = d.answers
            val shown: ChanceAnswer? = if (answers.size > 1) answers.firstOrNull { it.provider == (tab ?: d.provider) } else null
            if (answers.size > 1) {
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    answers.forEach { a ->
                        FilterPill(
                            providerName(a.provider) + " · ${a.chance}%",
                            selected = (tab ?: d.provider) == a.provider,
                            onClick = { tab = a.provider }
                        )
                    }
                }
            }
            val chance = shown?.chance ?: d.chance
            val level = shown?.level ?: d.level
            if (chance == null) {
                Text(
                    stringResource(if (d.queued) S.string.chance_waiting else S.string.chance_none),
                    style = At.type.body,
                    color = c.textMuted
                )
            } else {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text("${ChanceLevels.icon(level)} $chance%", style = At.type.heading, color = chanceTone(level).fg)
                    Pill(levelLabel(level), chanceTone(level))
                    if (shown == null) {
                        d.change?.takeIf { it != 0 }?.let { ch ->
                            Text(
                                if (ch >
                                    0
                                ) {
                                    "▲ $ch"
                                } else {
                                    "▼ ${-ch}"
                                },
                                style = At.type.bodySmall,
                                color = if (ch > 0) c.ok.fg else c.danger.fg
                            )
                        }
                    }
                }
                ChanceBody(
                    summary = shown?.summary ?: d.summary,
                    good = shown?.good ?: d.good,
                    risks = shown?.risks ?: d.risks,
                    objections = (shown?.objections ?: d.objections).map { stringResource(objectionLabel(it.kind)) + ": " + it.detail },
                    actions = (shown?.actions ?: d.actions).map { it.action + if (it.why.isNotBlank()) " — ${it.why}" else "" },
                    script = (shown?.script ?: d.script).map { it.situation to it.lines },
                    bestTime = shown?.bestTime ?: d.bestTime,
                    nextCall = (shown?.nextCallDays ?: d.nextCallDays)?.let { days ->
                        stringResource(S.string.chance_next_call, days.toString()) +
                            ((shown?.nextCallWhy ?: d.nextCallWhy)?.let { " — $it" } ?: "")
                    }
                )
                Text(
                    providerName(shown?.provider ?: d.provider) +
                        ((shown?.doneAt ?: d.doneAt)?.let { " · " + (LeadTime.dayTime(it, ZoneId.systemDefault()) ?: "") } ?: ""),
                    style = At.type.bodySmall,
                    color = c.textFaint
                )
            }
            d.sideNote?.let { Text(it, style = At.type.bodySmall, color = c.warn.fg) }
            if (d.status == "failed") d.error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            if (!closed && d.ready) {
                OutlinedButton(onClick = { request(false) }, enabled = !d.queued) { Text(stringResource(S.string.chance_check_now)) }
            }
        }
    }
    if (askAgain) {
        AlertDialog(
            onDismissRequest = { askAgain = false },
            text = { Text(stringResource(S.string.chance_same_today)) },
            confirmButton = {
                TextButton(onClick = {
                    askAgain = false
                    request(true)
                }) { Text(stringResource(S.string.chance_check_anyway)) }
            },
            dismissButton = { TextButton(onClick = { askAgain = false }) { Text(stringResource(S.string.common_close)) } }
        )
    }
}

@Composable
private fun providerName(p: String?): String = when (p) {
    "gemini" -> stringResource(S.string.ai_gemini)
    "claude" -> stringResource(S.string.ai_claude)
    else -> "AI"
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ChanceBody(
    summary: String?,
    good: List<String>,
    risks: List<String>,
    objections: List<String>,
    actions: List<String>,
    script: List<Pair<String, List<String>>>,
    bestTime: String?,
    nextCall: String?
) {
    val c = At.colors
    val clip = LocalClipboardManager.current
    summary?.takeIf { it.isNotBlank() }?.let { Text(it, style = At.type.body, color = c.text) }
    @Composable
    fun list(title: Int, items: List<String>, mark: String) {
        if (items.isEmpty()) return
        CapText(stringResource(title))
        items.forEach { Text("$mark $it", style = At.type.bodySmall, color = c.text) }
    }
    list(S.string.chance_good, good, "✓")
    list(S.string.chance_risks, risks, "!")
    list(S.string.chance_objections, objections, "•")
    list(S.string.chance_actions, actions, "→")
    bestTime?.takeIf {
        it.isNotBlank()
    }?.let { Text(stringResource(S.string.chance_best_time, it), style = At.type.bodySmall, color = c.textMuted) }
    nextCall?.let { Text(it, style = At.type.bodySmall, color = c.textMuted) }
    if (script.isNotEmpty()) {
        CapText(stringResource(S.string.chance_script))
        script.forEach { (situation, lines) ->
            Text(situation, style = At.type.name, color = c.text)
            lines.forEach { line ->
                // long-press a line to copy it
                Text(
                    "“$line”",
                    style = At.type.bodySmall,
                    color = c.text,
                    modifier = Modifier.combinedClickable(onClick = {}, onLongClick = { clip.setText(AnnotatedString(line)) })
                )
            }
        }
        Text(stringResource(S.string.chance_copy_hint), style = At.type.bodySmall, color = c.textFaint)
    }
}

/** Home "Call these first" (§7.1 6.4): my open leads with a good chance, not talked to today. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ChanceTodayCard(repo: LeadRepository, onOpen: (String) -> Unit, onCall: ((String) -> Unit)? = null) {
    var rows by remember { mutableStateOf<List<ChanceToday>>(emptyList()) }
    LaunchedEffect(Unit) {
        repo.aiChanceToday(5).onSuccess { rows = it }
    }
    if (rows.isEmpty()) return
    val c = At.colors
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            CapText(stringResource(S.string.chance_call_first))
            rows.forEach { r ->
                Row(
                    Modifier.fillMaxWidth().combinedClickableOpen { onOpen(r.leadId) },
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Pill("${ChanceLevels.icon(r.level)} ${r.chance}%", chanceTone(r.level))
                    Column(Modifier.weight(1f)) {
                        Text(r.name, style = At.type.name, color = c.text, maxLines = 1)
                        val sub = listOfNotNull(r.action, r.bestTime?.let { stringResource(S.string.chance_best_time, it) })
                        if (sub.isNotEmpty()) Text(sub.joinToString(" · "), style = At.type.bodySmall, color = c.textMuted, maxLines = 2)
                    }
                    if (r.phone != null && onCall != null) {
                        TextButton(onClick = { onCall(r.leadId) }) { Text(stringResource(S.string.chance_call)) }
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
private fun Modifier.combinedClickableOpen(onClick: () -> Unit): Modifier = this.combinedClickable(onClick = onClick)
