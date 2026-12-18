package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.MessageDates
import com.sparcleads.atracker.core.model.MessagingInbound
import com.sparcleads.atracker.core.model.MessagingPolicy
import com.sparcleads.atracker.core.model.MessagingRulesInfo
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.LinkText
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.core.ui.StatTile
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.launch

// Settings → Communication → Messaging rules (D233, §1.25.7 item 2): who may get promotional
// messages, stop words, sending hours, limits per person and the STOP link.

private fun bn() = java.util.Locale.getDefault().language == "bn"

private fun num(n: Int): String = if (bn()) MessageDates.bnDigits(n.toString()) else n.toString()

private fun channelLabel(ch: String) = when (ch) {
    "sms" -> S.string.mr_ch_sms
    "whatsapp" -> S.string.mr_ch_wa
    else -> S.string.mr_ch_email
}

private fun listLabel(list: String) = when (list) {
    "stop" -> S.string.mr_words_stop
    "stop_all" -> S.string.mr_words_stop_all
    else -> S.string.mr_words_start
}

private fun dayLabel(d: String) = when (d) {
    "sat" -> S.string.mr_day_sat
    "sun" -> S.string.mr_day_sun
    "mon" -> S.string.mr_day_mon
    "tue" -> S.string.mr_day_tue
    "wed" -> S.string.mr_day_wed
    "thu" -> S.string.mr_day_thu
    else -> S.string.mr_day_fri
}

private fun capLabel(key: String) = when (key) {
    "sms_promo_day" -> S.string.mr_cap_sms_day
    "sms_promo_7d" -> S.string.mr_cap_sms_7d
    "sms_promo_30d" -> S.string.mr_cap_sms_30d
    "wa_promo_day" -> S.string.mr_cap_wa_day
    "wa_promo_7d" -> S.string.mr_cap_wa_7d
    "all_day" -> S.string.mr_cap_all_day
    else -> S.string.mr_cap_tx_day
}

private fun problemText(key: String) = when (key) {
    "order" -> S.string.mr_p_order
    "short" -> S.string.mr_p_short
    "days" -> S.string.mr_p_days
    "nostop" -> S.string.mr_p_nostop
    "noconfirm" -> S.string.mr_p_noconfirm
    else -> S.string.mr_p_longconfirm
}

private fun wordProblemText(key: String) = when (key) {
    "long" -> S.string.mr_w_long
    "many" -> S.string.mr_w_many
    "have" -> S.string.mr_w_have
    else -> S.string.mr_w_other
}

@Composable
private fun lastReply(at: String?, now: Instant): String {
    val t = at?.let { runCatching { Instant.parse(it) }.getOrNull() } ?: return stringResource(S.string.mr_reply_none)
    val m = Duration.between(t, now).toMinutes().coerceAtLeast(0)
    return when {
        m < 60 -> stringResource(S.string.mr_reply_min, num(m.toInt()))
        m < 48 * 60 -> stringResource(S.string.mr_reply_hours, num((m / 60).toInt()))
        else -> stringResource(S.string.mr_reply_days, num((m / (24 * 60)).toInt()))
    }
}

@Composable
fun MessagingRulesScreen(repo: LeadRepository, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    var info by remember { mutableStateOf<MessagingRulesInfo?>(null) }
    var draft by remember { mutableStateOf<MessagingPolicy?>(null) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var tries by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val copied = stringResource(S.string.mr_copied)
    LaunchedEffect(tries) {
        repo.messagingRules().onSuccess {
            info = it
            draft = MessagingPolicy.from(it.policy)
            loadError = null
        }.onFailure { loadError = it.message }
    }
    val base = remember { repo.smsInboundBase() }
    MessagingRulesBody(
        info = info,
        draft = draft,
        inboundBase = base,
        changed = draft != null && info != null && draft != MessagingPolicy.from(info!!.policy),
        loadError = loadError,
        error = error,
        saved = saved,
        busy = busy,
        now = Instant.now(),
        onChange = {
            draft = it
            saved = false
            error = null
        },
        onCopy = { url ->
            copyText(context, url)
            android.widget.Toast.makeText(context, copied, android.widget.Toast.LENGTH_SHORT).show()
        },
        onRotate = {
            scope.launch {
                repo.inboundLinkRotate()
                    .onSuccess { link -> info = info?.copy(inbound = link) }
                    .onFailure { error = it.message }
            }
        },
        onSave = {
            val d = draft ?: return@MessagingRulesBody
            val v = info?.version ?: 0
            busy = true
            scope.launch {
                repo.messagingRulesSave(d.toJson(), v)
                    .onSuccess {
                        info = it
                        draft = MessagingPolicy.from(it.policy)
                        saved = true
                    }.onFailure { error = it.message }
                busy = false
            }
        },
        onRetry = { tries++ },
        onBack = onBack
    )
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun MessagingRulesBody(
    info: MessagingRulesInfo?,
    draft: MessagingPolicy?,
    inboundBase: String,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    now: Instant,
    onChange: (MessagingPolicy) -> Unit,
    onCopy: (String) -> Unit,
    onRotate: () -> Unit,
    onSave: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    var confirmRotate by remember { mutableStateOf(false) }
    val problem = draft?.problem()
    AtScreen(
        stringResource(S.string.mr_title),
        onBack = onBack,
        subtitle = stringResource(S.string.mr_sub),
        bottomBar = if (draft != null && info?.canEdit == true) {
            {
                BottomActionBar {
                    Text(
                        stringResource(
                            when {
                                saved -> S.string.mr_saved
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
                    AtButton(stringResource(S.string.common_save), onSave, enabled = changed && problem == null && !busy)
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
            if (draft == null && loadError == null) Loading()
            if (draft != null && info != null) {
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    StatTile(
                        num(info.stats.optedOut),
                        stringResource(S.string.mr_stat_stopped),
                        Modifier.weight(1f),
                        valueColor = c.danger.fg
                    )
                    StatTile(num(info.stats.suppressed7d), stringResource(S.string.mr_stat_held), Modifier.weight(1f))
                    StatTile(num(info.stats.waiting), stringResource(S.string.mr_stat_waiting), Modifier.weight(1f))
                }

                CapText(stringResource(S.string.mr_who_cap))
                RowGroup(
                    rows = MessagingPolicy.CHANNELS.map<String, @Composable () -> Unit> { ch ->
                        {
                            Column(
                                Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 8.dp),
                                verticalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                Text(stringResource(channelLabel(ch)), style = At.type.name, color = c.text)
                                Segmented(
                                    listOf("all" to stringResource(S.string.mr_who_all), "optin" to stringResource(S.string.mr_who_optin)),
                                    if (draft.optInOnly[ch] == true) "optin" else "all",
                                    { onChange(draft.withOptIn(ch, it == "optin")) }
                                )
                            }
                        }
                    } + listOf<@Composable () -> Unit> {
                        SwitchLine(
                            stringResource(S.string.mr_block_tx),
                            stringResource(S.string.mr_block_tx_sub),
                            draft.blocksTransactional
                        ) {
                            onChange(draft.copy(blocksTransactional = it))
                        }
                    }
                )
                Text(stringResource(S.string.mr_who_note), style = At.type.bodySmall, color = c.textMuted)

                CapText(stringResource(S.string.mr_words_cap))
                RowGroup(
                    rows = MessagingPolicy.LISTS.map<String, @Composable () -> Unit> { list -> { WordsRow(list, draft, onChange) } } +
                        listOf<@Composable () -> Unit>(
                            {
                                ConfirmField(stringResource(S.string.mr_confirm_bn), draft.confirmBn, MessagingPolicy.BN_MAX) {
                                    onChange(draft.copy(confirmBn = it))
                                }
                            },
                            {
                                ConfirmField(stringResource(S.string.mr_confirm_en), draft.confirmEn, MessagingPolicy.EN_MAX) {
                                    onChange(draft.copy(confirmEn = it))
                                }
                            },
                            {
                                val link = info.inbound ?: MessagingInbound()
                                val url = inboundBase + link.token
                                Row(
                                    Modifier.fillMaxWidth().padding(start = 14.dp, end = 6.dp, top = 8.dp, bottom = 8.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                        Text(stringResource(S.string.mr_reply_link), style = At.type.name, color = c.text)
                                        Text(
                                            inboundBase.substringAfter("//").substringBefore("/") + "/…/" + link.token.take(6) + "…",
                                            style = At.type.bodySmall,
                                            color = c.textMuted
                                        )
                                        Text(
                                            lastReply(link.lastReceivedAt, now),
                                            style = At.type.bodySmall,
                                            color = if (link.lastReceivedAt != null) c.ok.fg else c.textMuted
                                        )
                                    }
                                    LinkText(stringResource(S.string.mr_copy), { onCopy(url) }, underline = false)
                                }
                            },
                            {
                                Row(Modifier.fillMaxWidth().padding(horizontal = 10.dp, vertical = 2.dp)) {
                                    LinkText(stringResource(S.string.mr_new_link), { confirmRotate = true }, underline = false)
                                }
                            }
                        )
                )
                Text(stringResource(S.string.mr_words_note), style = At.type.bodySmall, color = c.textMuted)

                CapText(stringResource(S.string.mr_hours_cap))
                RowGroup(
                    rows = listOf(
                        { SubHead(stringResource(S.string.mr_hours_promo)) },
                        { ClockStep(stringResource(S.string.mr_from), draft.promoStart) { onChange(draft.copy(promoStart = it)) } },
                        { ClockStep(stringResource(S.string.mr_to), draft.promoEnd) { onChange(draft.copy(promoEnd = it)) } },
                        {
                            FlowRow(
                                Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 8.dp),
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                                verticalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                MessagingPolicy.DAYS.forEach { d ->
                                    val on = d in draft.promoDays
                                    FilterPill(stringResource(dayLabel(d)), on, { onChange(draft.withDay(d, !on)) })
                                }
                            }
                        },
                        {
                            SwitchLine(
                                stringResource(S.string.mr_holidays),
                                stringResource(S.string.mr_holidays_sub),
                                draft.holdOnHolidays
                            ) {
                                onChange(draft.copy(holdOnHolidays = it))
                            }
                        },
                        { SubHead(stringResource(S.string.mr_hours_tx)) },
                        { ClockStep(stringResource(S.string.mr_from), draft.txStart) { onChange(draft.copy(txStart = it)) } },
                        { ClockStep(stringResource(S.string.mr_to), draft.txEnd) { onChange(draft.copy(txEnd = it)) } }
                    )
                )
                Text(stringResource(S.string.mr_hours_note), style = At.type.bodySmall, color = c.textMuted)

                CapText(stringResource(S.string.mr_caps_cap))
                RowGroup(
                    rows = MessagingPolicy.CAPS.map<String, @Composable () -> Unit> { k ->
                        {
                            val v = draft.cap(k)
                            RuleStep(
                                stringResource(capLabel(k)),
                                null,
                                if (v == 0) stringResource(S.string.mr_no_limit) else num(v),
                                v,
                                MessagingPolicy.CAP_RANGE,
                                1,
                                color = if (v == 0) c.textMuted else c.text
                            ) { onChange(draft.withCap(k, it)) }
                        }
                    } + listOf<@Composable () -> Unit> {
                        Column(
                            Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 8.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            Text(stringResource(S.string.mr_cap_action), style = At.type.name, color = c.text)
                            Segmented(
                                listOf("skip" to stringResource(S.string.mr_cap_skip), "defer" to stringResource(S.string.mr_cap_defer)),
                                draft.capAction,
                                { onChange(draft.copy(capAction = it)) }
                            )
                        }
                    }
                )
                Text(stringResource(S.string.mr_caps_note), style = At.type.bodySmall, color = c.textMuted)

                CapText(stringResource(S.string.mr_link_cap))
                RowGroup(
                    rows = listOf {
                        SwitchLine(
                            stringResource(S.string.mr_link_on),
                            info.stopLinkExample?.let { stringResource(S.string.mr_link_example, it) }
                                ?: stringResource(S.string.mr_link_nohost),
                            draft.stopLink
                        ) { onChange(draft.copy(stopLink = it)) }
                    }
                )
                Text(stringResource(S.string.mr_link_note), style = At.type.bodySmall, color = c.textMuted)
            }
        }
    }
    if (confirmRotate) {
        AtSheet(
            stringResource(S.string.mr_new_link_q),
            onDismiss = { confirmRotate = false },
            subtitle = stringResource(S.string.mr_new_link_sub),
            buttons = {
                AtButton(stringResource(S.string.common_cancel), { confirmRotate = false }, kind = ButtonKind.Outline)
                AtButton(stringResource(S.string.mr_new_link), {
                    confirmRotate = false
                    onRotate()
                }, kind = ButtonKind.Danger)
            }
        ) {}
    }
}

@Composable
private fun SubHead(text: String) {
    Text(text, style = At.type.label, color = At.colors.textMuted, modifier = Modifier.padding(start = 14.dp, end = 14.dp, top = 10.dp))
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun WordsRow(list: String, draft: MessagingPolicy, onChange: (MessagingPolicy) -> Unit) {
    val c = At.colors
    var adding by remember { mutableStateOf(false) }
    var text by remember { mutableStateOf("") }
    Column(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(stringResource(listLabel(list)), style = At.type.name, color = c.text)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            draft.words(list).forEach { w ->
                FilterPill(w, false, { onChange(draft.withoutWord(list, w)) }, icon = AtIcons.X)
            }
            if (!adding) FilterPill(stringResource(S.string.mr_add_word), false, { adding = true }, icon = AtIcons.Plus)
        }
        if (adding) {
            val p = draft.wordProblem(list, text)
            OutlinedTextField(
                text,
                { text = it.take(MessagingPolicy.MAX_WORD + 5) },
                Modifier.fillMaxWidth(),
                label = { Text(stringResource(S.string.mr_new_word)) },
                singleLine = true,
                isError = p != null,
                supportingText = p?.let { { Text(stringResource(wordProblemText(it))) } }
            )
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                AtButton(stringResource(S.string.common_cancel), {
                    adding = false
                    text = ""
                }, kind = ButtonKind.Outline, compact = true)
                AtButton(stringResource(S.string.mr_add), {
                    onChange(draft.withWord(list, text))
                    adding = false
                    text = ""
                }, enabled = p == null && text.isNotBlank(), compact = true)
            }
        }
    }
}

@Composable
private fun ConfirmField(title: String, value: String, max: Int, onChange: (String) -> Unit) {
    Column(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 8.dp)) {
        OutlinedTextField(
            value,
            { onChange(it.take(max + 20)) },
            Modifier.fillMaxWidth(),
            label = { Text(title) },
            isError = value.length > max,
            supportingText = { Text("${num(value.length)}/${num(max)}") }
        )
    }
}
