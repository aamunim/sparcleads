package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ApplicantFeedbackConfig
import com.sparcleads.atracker.core.model.ApplicantFeedbackInfo
import com.sparcleads.atracker.core.model.FeedbackAnswer
import com.sparcleads.atracker.core.model.FeedbackSummary
import com.sparcleads.atracker.core.model.MessageDates
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.RowGroup
import kotlinx.coroutines.launch

// Settings → Applicant feedback (§2.59 D, decisions D241): on/off, when and how to ask, the SMS and
// the question, the low-rating alert, and the last 30 days of answers.

private fun bnUi() = java.util.Locale.getDefault().language == "bn"

private fun num(n: Int): String = if (bnUi()) MessageDates.bnDigits(n.toString()) else n.toString()

private fun avgText(v: Double): String {
    val s = String.format(java.util.Locale.ROOT, "%.1f", v)
    return if (bnUi()) MessageDates.bnDigits(s) else s
}

private fun delayLabel(d: String) = when (d) {
    "1h" -> S.string.af_delay_1h
    "next_morning" -> S.string.af_delay_morning
    else -> S.string.af_delay_3h
}

private fun channelLabel(v: String) = when (v) {
    ApplicantFeedbackConfig.EMAIL -> S.string.af_ch_email
    ApplicantFeedbackConfig.EMAIL_SMS -> S.string.af_ch_email_sms
    else -> S.string.af_ch_sms
}

private fun lowLabel(v: Int) = when (v) {
    2 -> S.string.af_low_2
    1 -> S.string.af_low_1
    else -> S.string.af_low_off
}

private fun problemText(p: ApplicantFeedbackConfig.Problem) = when (p) {
    ApplicantFeedbackConfig.Problem.NO_LINK -> S.string.af_p_link
    ApplicantFeedbackConfig.Problem.MESSAGE_LONG -> S.string.af_p_message_long
    ApplicantFeedbackConfig.Problem.QUESTION_EMPTY -> S.string.af_p_question_empty
    ApplicantFeedbackConfig.Problem.QUESTION_LONG -> S.string.af_p_question_long
    ApplicantFeedbackConfig.Problem.NO_ASK -> S.string.af_p_ask
}

@Composable
fun ApplicantFeedbackSettingsScreen(repo: LeadRepository, onOpenLead: (String) -> Unit, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val scope = rememberCoroutineScope()
    var info by remember { mutableStateOf<ApplicantFeedbackInfo?>(null) }
    var draft by remember { mutableStateOf<ApplicantFeedbackConfig?>(null) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var tries by remember { mutableIntStateOf(0) }
    fun take(i: ApplicantFeedbackInfo) {
        info = i
        draft = ApplicantFeedbackConfig.from(i.value)
        loadError = null
    }
    LaunchedEffect(tries) { repo.applicantFeedbackSettings().onSuccess { take(it) }.onFailure { loadError = it.message } }
    val loaded = info?.let { ApplicantFeedbackConfig.from(it.value) }
    ApplicantFeedbackBody(
        info = info,
        cfg = draft,
        changed = draft != null && draft != loaded,
        loadError = loadError,
        error = error,
        saved = saved,
        busy = busy,
        onChange = {
            draft = it
            saved = false
            error = null
        },
        onSave = {
            val d = draft
            val i = info
            if (d != null && i != null) {
                busy = true
                scope.launch {
                    repo.applicantFeedbackSave(d.toJson(), i.version).onSuccess {
                        take(it)
                        saved = true
                    }.onFailure { error = it.message }
                    busy = false
                }
            }
        },
        onOpenLead = onOpenLead,
        onRetry = { tries++ },
        onBack = onBack
    )
}

@Composable
fun ApplicantFeedbackBody(
    info: ApplicantFeedbackInfo?,
    cfg: ApplicantFeedbackConfig?,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    onChange: (ApplicantFeedbackConfig) -> Unit,
    onSave: () -> Unit,
    onOpenLead: (String) -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    val canEdit = info?.canEdit == true
    val problem = cfg?.problem()
    AtScreen(
        stringResource(S.string.af_title),
        onBack = onBack,
        subtitle = stringResource(S.string.af_sub),
        bottomBar = if (cfg != null && canEdit) {
            {
                BottomActionBar {
                    Text(
                        stringResource(
                            when {
                                saved -> S.string.ls_saved
                                problem != null -> problemText(problem)
                                else -> S.string.is_save_hint
                            }
                        ),
                        style = At.type.bodySmall,
                        color = when {
                            saved -> c.ok.fg
                            problem != null -> c.danger.fg
                            else -> c.textMuted
                        },
                        modifier = Modifier.weight(1f)
                    )
                    AtButton(stringResource(S.string.common_save), onSave, enabled = changed && !busy && problem == null)
                }
            }
        } else {
            null
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) LoadFailed(loadError, onRetry)
            if (cfg == null && loadError == null) Loading()
            if (cfg != null && info != null) {
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
                if (cfg.bySms && !info.smsReady) Banner(stringResource(S.string.af_sms_off), c.warn, icon = AtIcons.TriangleAlert)
                if (cfg.byEmail && !info.emailReady) Banner(stringResource(S.string.af_email_off), c.warn, icon = AtIcons.TriangleAlert)
                if (!info.linkReady) Banner(stringResource(S.string.af_link_off), c.warn, icon = AtIcons.TriangleAlert)

                SummaryCard(info.summary, info.latest, onOpenLead)

                RowGroup(
                    rows = listOf {
                        SwitchLine(
                            stringResource(S.string.af_on),
                            stringResource(if (cfg.enabled) S.string.af_on_yes else S.string.af_on_no),
                            cfg.enabled
                        ) { if (canEdit) onChange(cfg.copy(enabled = it)) }
                    }
                )

                CapText(stringResource(S.string.af_when_cap))
                RowGroup(
                    rows = listOf(
                        {
                            SwitchLine(
                                stringResource(S.string.af_after_visit),
                                stringResource(S.string.af_after_visit_sub),
                                cfg.afterVisit
                            ) {
                                if (canEdit) onChange(cfg.withVisit(it))
                            }
                        },
                        {
                            SwitchLine(stringResource(S.string.af_after_test), stringResource(S.string.af_after_test_sub), cfg.afterTest) {
                                if (canEdit) onChange(cfg.withTest(it))
                            }
                        }
                    )
                )
                Text(stringResource(S.string.af_after_note), style = At.type.bodySmall, color = c.textMuted)

                CapText(stringResource(S.string.af_delay_cap))
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    ApplicantFeedbackConfig.DELAYS.forEach { d ->
                        FilterPill(stringResource(delayLabel(d)), cfg.delay == d, { if (canEdit) onChange(cfg.copy(delay = d)) })
                    }
                }

                CapText(stringResource(S.string.af_channel_cap))
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    ApplicantFeedbackConfig.CHANNELS.forEach { v ->
                        FilterPill(stringResource(channelLabel(v)), cfg.channel == v, { if (canEdit) onChange(cfg.copy(channel = v)) })
                    }
                }

                CapText(stringResource(S.string.af_message_cap))
                TextBox(stringResource(S.string.af_message_bn), cfg.messageBn, ApplicantFeedbackConfig.MESSAGE_MAX, canEdit, 3) {
                    onChange(cfg.copy(messageBn = it))
                }
                TextBox(stringResource(S.string.af_message_en), cfg.messageEn, ApplicantFeedbackConfig.MESSAGE_MAX, canEdit, 3) {
                    onChange(cfg.copy(messageEn = it))
                }
                Text(stringResource(S.string.af_message_note), style = At.type.bodySmall, color = c.textMuted)

                CapText(stringResource(S.string.af_question_cap))
                TextBox(stringResource(S.string.af_question_bn), cfg.questionBn, ApplicantFeedbackConfig.QUESTION_MAX, canEdit, 1) {
                    onChange(cfg.copy(questionBn = it))
                }
                TextBox(stringResource(S.string.af_question_en), cfg.questionEn, ApplicantFeedbackConfig.QUESTION_MAX, canEdit, 1) {
                    onChange(cfg.copy(questionEn = it))
                }
                if (cfg.afterTest) {
                    CapText(stringResource(S.string.af_test_cap))
                    TextBox(stringResource(S.string.af_message_bn), cfg.testMessageBn, ApplicantFeedbackConfig.MESSAGE_MAX, canEdit, 3) {
                        onChange(cfg.copy(testMessageBn = it))
                    }
                    TextBox(stringResource(S.string.af_message_en), cfg.testMessageEn, ApplicantFeedbackConfig.MESSAGE_MAX, canEdit, 3) {
                        onChange(cfg.copy(testMessageEn = it))
                    }
                    TextBox(stringResource(S.string.af_question_bn), cfg.testQuestionBn, ApplicantFeedbackConfig.QUESTION_MAX, canEdit, 1) {
                        onChange(cfg.copy(testQuestionBn = it))
                    }
                    TextBox(stringResource(S.string.af_question_en), cfg.testQuestionEn, ApplicantFeedbackConfig.QUESTION_MAX, canEdit, 1) {
                        onChange(cfg.copy(testQuestionEn = it))
                    }
                }
                RowGroup(
                    rows = listOf {
                        SwitchLine(stringResource(S.string.af_comment), stringResource(S.string.af_comment_sub), cfg.askComment) {
                            if (canEdit) onChange(cfg.copy(askComment = it))
                        }
                    }
                )

                CapText(stringResource(S.string.af_low_cap))
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    ApplicantFeedbackConfig.LOW_ALERTS.forEach { v ->
                        FilterPill(stringResource(lowLabel(v)), cfg.lowAlert == v, { if (canEdit) onChange(cfg.copy(lowAlert = v)) })
                    }
                }
                Text(stringResource(S.string.af_low_note), style = At.type.bodySmall, color = c.textMuted)

                CapText(stringResource(S.string.af_cap_cap))
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    ApplicantFeedbackConfig.CAPS.forEach { d ->
                        FilterPill(stringResource(S.string.af_cap_days, num(d)), cfg.capDays == d, {
                            if (canEdit) onChange(cfg.copy(capDays = d))
                        })
                    }
                }
                Text(stringResource(S.string.af_privacy), style = At.type.bodySmall, color = c.textMuted)
            }
        }
    }
}

@Composable
private fun TextBox(label: String, value: String, max: Int, enabled: Boolean, lines: Int, onChange: (String) -> Unit) {
    OutlinedTextField(
        value,
        { onChange(it.take(max + 20)) },
        Modifier.fillMaxWidth(),
        enabled = enabled,
        label = { Text(label) },
        minLines = lines,
        isError = value.length > max,
        supportingText = { Text("${num(value.length)}/${num(max)}") }
    )
}

@Composable
private fun SummaryCard(s: FeedbackSummary, latest: List<FeedbackAnswer>, onOpenLead: (String) -> Unit) {
    val c = At.colors
    Column(
        Modifier.fillMaxWidth().clip(AtShape.card).background(c.surface).border(1.dp, c.outline, AtShape.card).padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        CapText(stringResource(S.string.af_sum_cap))
        if (s.sent == 0) {
            Text(stringResource(S.string.af_sum_empty), style = At.type.body, color = c.textMuted)
            return@Column
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Stat(num(s.sent), stringResource(S.string.af_sum_sent), Modifier.weight(1f))
            Stat("${num(s.responseRate ?: 0)}%", stringResource(S.string.af_sum_rate), Modifier.weight(1f))
            Stat(s.average?.let { "★ " + avgText(it) } ?: "—", stringResource(S.string.af_sum_avg), Modifier.weight(1f))
        }
        val most = (1..5).maxOf { s.count(it) }.coerceAtLeast(1)
        (5 downTo 1).forEach { stars ->
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("${num(stars)} ★", style = At.type.bodySmall, color = c.textBody, modifier = Modifier.width(36.dp))
                Box(Modifier.weight(1f).height(8.dp).clip(AtShape.chip).background(c.divider)) {
                    Box(
                        Modifier.fillMaxHeight().fillMaxWidth(s.count(stars).toFloat() / most)
                            .clip(AtShape.chip).background(if (stars <= 2) c.danger.fg else c.ok.fg)
                    )
                }
                Text(num(s.count(stars)), style = At.type.bodySmall, color = c.textMuted, modifier = Modifier.width(28.dp))
            }
        }
        if (latest.isNotEmpty()) {
            HorizontalDivider(color = c.divider)
            CapText(stringResource(S.string.af_latest))
            latest.forEach { a ->
                Column(
                    Modifier.fillMaxWidth()
                        .clickable(enabled = a.leadId.isNotEmpty()) { onOpenLead(a.leadId) }
                        .padding(vertical = 4.dp),
                    verticalArrangement = Arrangement.spacedBy(2.dp)
                ) {
                    Text(
                        "★".repeat(a.rating.coerceIn(0, 5)) + "☆".repeat((5 - a.rating).coerceIn(0, 5)) + "  " + (a.lead ?: "—"),
                        style = At.type.name,
                        color = if (a.rating <= 2) c.danger.fg else c.text
                    )
                    if (!a.comment.isNullOrBlank()) Text(a.comment!!, style = At.type.bodySmall, color = c.textBody)
                    if (a.contactOk) Text(stringResource(S.string.af_contact_ok), style = At.type.caption, color = c.info.fg)
                }
            }
        }
    }
}

@Composable
private fun Stat(value: String, label: String, modifier: Modifier) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(value, style = At.type.heading, color = At.colors.text)
        Text(label, style = At.type.caption, color = At.colors.textMuted)
    }
}
