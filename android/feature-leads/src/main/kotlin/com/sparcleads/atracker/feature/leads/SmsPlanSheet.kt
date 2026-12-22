package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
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
import com.sparcleads.atracker.core.model.SmsAiGroup
import com.sparcleads.atracker.core.model.SmsAiResult
import com.sparcleads.atracker.core.model.SmsLength
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.Segmented
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** What was asked and what came back; kept while the SMS Center is open. [used] is the group in use below. */
internal data class SmsPlan(
    val question: String = "any",
    val language: String = "bn",
    val skip: Boolean = true,
    /** Whether the groups on the screen were counted without those who got an SMS lately. */
    val askedSkip: Boolean = true,
    val result: SmsAiResult? = null,
    val used: String? = null
)

/** "What should we SMS today?" at the top of the SMS Center (D332, §5.2 8.6). */
@Composable
internal fun SmsPlanCard(onOpen: () -> Unit) {
    AtCard(Modifier.fillMaxWidth()) {
        ListLine(
            stringResource(S.string.smsplan_title),
            stringResource(S.string.smsplan_sub),
            onClick = onOpen
        ) { Pill("AI", At.colors.info) }
    }
}

@Composable
internal fun smsPlanGroup(key: String): String = stringResource(smsPlanGroupRes(key))

internal fun smsPlanGroupRes(key: String): Int = when (key) {
    "call_today" -> S.string.smsplan_g_call_today
    "call_late" -> S.string.smsplan_g_call_late
    "new_not_called" -> S.string.smsplan_g_new_not_called
    "quiet_14" -> S.string.smsplan_g_quiet_14
    "visit_soon" -> S.string.smsplan_g_visit_soon
    "hot" -> S.string.smsplan_g_hot
    "papers_missing" -> S.string.smsplan_g_papers_missing
    "new_students" -> S.string.smsplan_g_new_students
    else -> S.string.smsplan_g_not_now
}

@Composable
internal fun SmsPlanSheet(
    repo: LeadRepository,
    plan: SmsPlan,
    onChange: (SmsPlan) -> Unit,
    onUse: (SmsAiGroup, String, List<String>) -> Unit,
    onDismiss: () -> Unit
) {
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val failed = stringResource(S.string.smsplan_failed)
    AtSheet(title = stringResource(S.string.smsplan_title), subtitle = stringResource(S.string.smsplan_note), onDismiss = onDismiss) {
        SmsPlanBody(
            plan = plan,
            busy = busy,
            error = error,
            onChange = onChange,
            onAsk = {
                busy = true
                error = null
                scope.launch {
                    repo.smsAiPlanAsk(plan.question, plan.language, plan.skip).onFailure { error = it.message }.onSuccess { id ->
                        var r = SmsAiResult()
                        var tries = 0
                        while (r.waiting && tries++ < 45) {
                            delay(2_000)
                            repo.smsAiResult(id).onSuccess { r = it }
                        }
                        if (r.suggestions.isEmpty()) error = failed
                        // the groups are worth showing also when the AI did not answer
                        onChange(plan.copy(result = r, askedSkip = plan.skip, used = null))
                    }
                    busy = false
                }
            },
            onUse = { g ->
                busy = true
                error = null
                scope.launch {
                    repo.smsAiGroupIds(g.key, plan.askedSkip)
                        .onSuccess { onUse(g, context.getString(smsPlanGroupRes(g.key)), it) }
                        .onFailure { error = it.message }
                    busy = false
                }
            }
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun SmsPlanBody(
    plan: SmsPlan,
    busy: Boolean,
    error: String?,
    onChange: (SmsPlan) -> Unit,
    onAsk: () -> Unit,
    onUse: (SmsAiGroup) -> Unit
) {
    val c = At.colors
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf(
                "any" to S.string.smsplan_q_any,
                "more_admissions" to S.string.smsplan_q_more,
                "admitted" to S.string.smsplan_q_admitted
            ).forEach { (k, res) ->
                FilterPill(stringResource(res), selected = plan.question == k, onClick = { onChange(plan.copy(question = k)) })
            }
        }
        Segmented(listOf("bn" to "বাংলা", "en" to "English"), plan.language, { onChange(plan.copy(language = it)) })
        FilterPill(
            stringResource(S.string.smsplan_skip),
            selected = plan.skip,
            onClick = { onChange(plan.copy(skip = !plan.skip)) }
        )
        error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
        AtButton(
            stringResource(
                if (busy) {
                    S.string.smsai_writing
                } else if (plan.result == null) {
                    S.string.smsplan_ask
                } else {
                    S.string.smsplan_again
                }
            ),
            onAsk,
            enabled = !busy,
            modifier = Modifier.fillMaxWidth()
        )
        plan.result?.suggestions?.forEach { g ->
            AtCard(Modifier.fillMaxWidth()) {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(smsPlanGroup(g.key), style = At.type.name, color = c.text)
                    if (g.why.isNotBlank()) Text(g.why, style = At.type.bodySmall, color = c.textMuted)
                    Text(g.message, style = At.type.body, color = c.text)
                    Text(
                        stringResource(S.string.smsai_draft_size, g.message.length, SmsLength.parts(g.message)),
                        style = At.type.bodySmall,
                        color = c.textMuted
                    )
                    if (plan.used == g.key) Pill(stringResource(S.string.smsplan_used), c.ok)
                    AtButton(
                        stringResource(S.string.smsplan_use, g.count),
                        { onUse(g) },
                        enabled = !busy,
                        kind = ButtonKind.Tonal,
                        compact = true
                    )
                }
            }
        }
        val others = plan.result?.others.orEmpty()
        if (others.isNotEmpty()) {
            CapText(stringResource(S.string.smsplan_others))
            others.forEach { g ->
                ListLine(smsPlanGroup(g.key), stringResource(S.string.share_n_leads, g.count), onClick = { if (!busy) onUse(g) })
            }
        }
    }
}
