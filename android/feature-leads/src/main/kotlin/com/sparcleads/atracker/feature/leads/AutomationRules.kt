package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Switch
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadQuery
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.AutoRule
import com.sparcleads.atracker.core.model.LeadRow
import com.sparcleads.atracker.core.model.MessageDates
import com.sparcleads.atracker.core.model.QuietHours
import com.sparcleads.atracker.core.model.RuleAction
import com.sparcleads.atracker.core.model.RuleCondition
import com.sparcleads.atracker.core.model.RuleDraft
import com.sparcleads.atracker.core.model.RuleOption
import com.sparcleads.atracker.core.model.RuleOptions
import com.sparcleads.atracker.core.model.RuleRun
import com.sparcleads.atracker.core.model.RuleRuns
import com.sparcleads.atracker.core.model.RuleStarter
import com.sparcleads.atracker.core.model.RuleStepResult
import com.sparcleads.atracker.core.model.RuleTestResult
import com.sparcleads.atracker.core.model.RuleTrigger
import com.sparcleads.atracker.core.model.RulesList
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSearchField
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.core.ui.StatTile
import com.sparcleads.atracker.core.ui.Tone
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

// Settings → Rules → Automation (D232): the rule list with ready-made rules, the editor (WHEN → ONLY IF →
// THEN → LIMITS, test on a lead) and the run history.

private fun bn() = java.util.Locale.getDefault().language == "bn"

private fun digits(s: String) = if (bn()) MessageDates.bnDigits(s) else s

private fun clock(s: String) = digits(s)

// ------------------------------------------------------------------------------------------- Sentences

@Composable
internal fun triggerText(t: RuleTrigger, o: RuleOptions?): String = when (t.type) {
    "lead_added" -> o?.source(t.sourceId)?.let { stringResource(S.string.ar_t_lead_added_src, it) }
        ?: stringResource(S.string.ar_t_lead_added)
    "stage_changed" -> o?.stage(t.to)?.let { stringResource(S.string.ar_t_stage_to, it) } ?: stringResource(S.string.ar_t_stage_changed)
    "call_saved" -> t.outcome?.let { stringResource(S.string.ar_t_call_outcome, stringResource(outcomeLabel(it))) }
        ?: stringResource(S.string.ar_t_call_saved)
    "no_contact" -> stringResource(S.string.ar_t_no_contact, t.days ?: 3)
    "overdue" -> stringResource(S.string.ar_t_overdue, t.hours ?: 4)
    "not_called" -> stringResource(S.string.ar_t_not_called, t.hours ?: 4)
    "visit" -> stringResource(
        when (t.status) {
            "planned" -> S.string.ar_t_visit_planned
            "visited" -> S.string.ar_t_visit_visited
            else -> S.string.ar_t_visit_missed
        }
    )
    "fee_paid" -> stringResource(if (t.full == true) S.string.ar_t_fee_full else S.string.ar_t_fee_paid)
    "admitted" -> stringResource(S.string.ar_t_admitted)
    "admission_cancelled" -> stringResource(S.string.ar_t_admission_cancelled)
    else -> stringResource(S.string.ar_t_referral)
}

private fun triggerTitle(type: String) = when (type) {
    "lead_added" -> S.string.ar_tt_lead_added
    "stage_changed" -> S.string.ar_tt_stage_changed
    "call_saved" -> S.string.ar_tt_call_saved
    "no_contact" -> S.string.ar_tt_no_contact
    "overdue" -> S.string.ar_tt_overdue
    "not_called" -> S.string.ar_tt_not_called
    "visit" -> S.string.ar_tt_visit
    "fee_paid" -> S.string.ar_tt_fee_paid
    "admitted" -> S.string.ar_tt_admitted
    "admission_cancelled" -> S.string.ar_tt_admission_cancelled
    else -> S.string.ar_tt_referral
}

private fun conditionTitle(type: String) = when (type) {
    "stage" -> S.string.ar_ct_stage
    "rating" -> S.string.ar_ct_rating
    "course" -> S.string.ar_ct_course
    "source" -> S.string.ar_ct_source
    "branch" -> S.string.ar_ct_branch
    "owner" -> S.string.ar_ct_owner
    "tag" -> S.string.ar_ct_tag
    "field" -> S.string.ar_ct_field
    "time" -> S.string.ar_ct_time
    "any" -> S.string.ar_ct_any
    else -> S.string.ar_ct_day
}

private fun actionTitle(type: String) = when (type) {
    "next_call" -> S.string.ar_at_next_call
    "stage" -> S.string.ar_at_stage
    "assign" -> S.string.ar_at_assign
    "tag_add" -> S.string.ar_at_tag_add
    "tag_remove" -> S.string.ar_at_tag_remove
    "field" -> S.string.ar_at_field
    "sms" -> S.string.ar_at_sms
    "email" -> S.string.ar_at_email
    "notify" -> S.string.ar_at_notify
    "self_link" -> S.string.ar_at_self_link
    "wait" -> S.string.ar_at_wait
    "branch" -> S.string.ar_at_branch
    else -> S.string.ar_at_escalate
}

@Composable
private fun names(ids: List<String>, items: List<RuleOption>): String {
    val n = ids.mapNotNull { id -> items.firstOrNull { it.id == id }?.name }
    return if (n.isEmpty()) stringResource(S.string.ar_pick) else n.joinToString(", ")
}

@Composable
private fun fieldLabel(key: String?, o: RuleOptions?): String {
    if (key == "rating") return stringResource(S.string.ar_ct_rating)
    val f = o?.field(key) ?: return key ?: stringResource(S.string.ar_pick)
    return if (bn()) f.labelBn else f.labelEn
}

@Composable
internal fun conditionText(c: RuleCondition, o: RuleOptions?): String = when (c.type) {
    "stage", "course", "source", "branch", "owner" ->
        stringResource(S.string.ar_c_is, stringResource(conditionTitle(c.type)), names(c.ids, o?.forCondition(c.type).orEmpty()))
    "rating" -> stringResource(
        S.string.ar_c_is,
        stringResource(S.string.ar_ct_rating),
        if (c.values.isEmpty()) stringResource(S.string.ar_pick) else c.values.map { stringResource(ratingText(it)) }.joinToString(", ")
    )
    "tag" -> stringResource(if (c.has) S.string.ar_c_tag_has else S.string.ar_c_tag_not, o?.tag(c.id) ?: stringResource(S.string.ar_pick))
    "field" -> when (c.op) {
        "empty" -> stringResource(S.string.ar_c_field_empty, fieldLabel(c.key, o))
        "not_empty" -> stringResource(S.string.ar_c_field_filled, fieldLabel(c.key, o))
        else -> stringResource(S.string.ar_c_is, fieldLabel(c.key, o), c.value ?: stringResource(S.string.ar_pick))
    }
    "time" -> stringResource(S.string.ar_c_time, clock(c.from), clock(c.to))
    else -> stringResource(if (c.working) S.string.ar_c_working else S.string.ar_c_holiday)
}

/** Conditions joined by "and" (all must match) or "or" (any one is enough). */
@Composable
internal fun conditionsText(l: List<RuleCondition>, match: String, o: RuleOptions?): String {
    if (l.isEmpty()) return stringResource(S.string.ar_pick)
    val w = stringResource(if (match == "any") S.string.ar_or else S.string.ar_and)
    return l.map { conditionText(it, o) }.joinToString(" $w ")
}

@Composable
private fun sideText(l: List<RuleAction>, o: RuleOptions?): String =
    if (l.isEmpty()) stringResource(S.string.ar_nothing_yet) else l.map { actionText(it, o) }.joinToString(", ")

@Composable
internal fun actionText(a: RuleAction, o: RuleOptions?): String {
    val pick = stringResource(S.string.ar_pick)
    return when (a.type) {
        "wait" -> when (a.unit) {
            "minutes" -> stringResource(S.string.ar_a_wait_minutes, a.n)
            "hours" -> stringResource(S.string.ar_a_wait_hours, a.n)
            else -> stringResource(S.string.ar_a_wait_days, a.n)
        }
        "branch" -> stringResource(
            S.string.ar_a_branch,
            conditionsText(a.conditions, a.op, o),
            sideText(a.then, o),
            sideText(a.otherwise, o)
        )
        "next_call" -> when (a.unit) {
            "minutes" -> stringResource(S.string.ar_a_call_minutes, a.n)
            "hours" -> stringResource(S.string.ar_a_call_hours, a.n)
            else -> when (a.n) {
                0 -> stringResource(S.string.ar_a_call_today, clock(a.at))
                1 -> stringResource(S.string.ar_a_call_tomorrow, clock(a.at))
                else -> stringResource(S.string.ar_a_call_days, a.n, clock(a.at))
            }
        }
        "stage" -> stringResource(S.string.ar_a_stage, o?.stage(a.stageId) ?: pick)
        "assign" -> when (a.to) {
            "user" -> stringResource(S.string.ar_a_assign_user, o?.member(a.userId) ?: pick)
            "team" -> stringResource(S.string.ar_a_assign_team, o?.team(a.teamId) ?: pick)
            else -> stringResource(S.string.ar_a_assign_turns, o?.team(a.teamId) ?: pick)
        }
        "tag_add" -> stringResource(S.string.ar_a_tag_add, o?.tag(a.tagId) ?: pick)
        "tag_remove" -> stringResource(S.string.ar_a_tag_remove, o?.tag(a.tagId) ?: pick)
        "field" -> stringResource(
            S.string.ar_a_field,
            fieldLabel(a.key, o),
            a.value?.let { if (a.key == "rating") stringResource(ratingText(it)) else it } ?: pick
        )
        "sms" -> stringResource(S.string.ar_a_sms, o?.template(a.templateId) ?: pick)
        "email" -> stringResource(S.string.ar_a_email, o?.template(a.templateId) ?: pick)
        "notify" -> when (a.to) {
            "team_lead" -> stringResource(S.string.ar_a_notify_tl)
            "admins" -> stringResource(S.string.ar_a_notify_admins)
            "user" -> stringResource(S.string.ar_a_notify_user, o?.member(a.userId) ?: pick)
            else -> stringResource(S.string.ar_a_notify_owner)
        }
        "self_link" -> stringResource(S.string.ar_a_self_link)
        else -> stringResource(S.string.ar_a_escalate)
    }
}

/** The whole rule as one sentence, as on the list. */
@Composable
internal fun ruleSentence(d: RuleDraft, o: RuleOptions?): String {
    val w = triggerText(d.trigger, o)
    val then = if (d.actions.isEmpty()) stringResource(S.string.ar_nothing_yet) else d.actions.map { actionText(it, o) }.joinToString(", ")
    return if (d.conditions.isEmpty()) {
        stringResource(S.string.ar_sentence, w, then)
    } else {
        stringResource(S.string.ar_sentence_if, w, conditionsText(d.conditions, d.match, o), then)
    }
}

private fun codeText(code: String?) = when (code) {
    "closed" -> S.string.ar_code_closed
    "same" -> S.string.ar_code_same
    "stage_gone" -> S.string.ar_code_stage_gone
    "assign_off" -> S.string.ar_code_assign_off
    "nobody" -> S.string.ar_code_nobody
    "tag_gone" -> S.string.ar_code_tag_gone
    "field_gone" -> S.string.ar_code_field_gone
    "template_gone" -> S.string.ar_code_template_gone
    "day_limit" -> S.string.ar_code_day_limit
    "sms_off" -> S.string.ar_code_sms_off
    "self_off" -> S.string.ar_code_self_off
    "has_link" -> S.string.ar_code_has_link
    "no_number" -> S.string.ar_code_no_number
    "email_off" -> S.string.ar_code_email_off
    "no_email" -> S.string.ar_code_no_email
    "bounced" -> S.string.ar_code_bounced
    "opted_out" -> S.string.ar_code_opted_out
    "no_consent" -> S.string.ar_code_no_consent
    "freq_cap" -> S.string.ar_code_freq_cap
    "quiet_window" -> S.string.ar_code_quiet
    "no_owner" -> S.string.ar_code_no_owner
    "no_team_lead" -> S.string.ar_code_no_team_lead
    "condition" -> S.string.ar_why_condition
    "once" -> S.string.ar_why_once
    "chain" -> S.string.ar_why_chain
    "too_often" -> S.string.ar_why_too_often
    "nothing" -> S.string.ar_why_nothing
    else -> S.string.ar_code_failed
}

@Composable
private fun stepLine(s: RuleStepResult): String {
    if (s.type == "branch") {
        return "↳ " + stringResource(if (s.code == "yes") S.string.ar_step_branch_yes else S.string.ar_step_branch_no)
    }
    val what = stringResource(actionTitle(s.type))
    val detail = s.text?.takeIf { it.isNotBlank() }?.let { "$what: ${digits(it)}" } ?: what
    return when (s.status) {
        "done", "would" -> "✓ $detail"
        "skipped" -> "– " + stringResource(S.string.ar_step_skipped, what, stringResource(codeText(s.code)))
        else -> "✕ " + stringResource(
            S.string.ar_step_failed,
            what,
            if (s.code == "failed" && s.text != null) s.text!! else stringResource(codeText(s.code))
        )
    }
}

@Composable
private fun runLine(r: RuleRun): String = if (r.status == "skipped" && r.steps.none { it.type != "condition" }) {
    "– " + stringResource(S.string.ar_run_skipped, stringResource(codeText(r.reason)))
} else {
    r.steps.filter { it.type != "condition" }.map { stepLine(it) }.joinToString(" · ")
}

// ------------------------------------------------------------------------------------------- Screen state

@Composable
fun AutomationScreen(repo: LeadRepository, zone: ZoneId, onBack: () -> Unit) {
    var list by remember { mutableStateOf<RulesList?>(null) }
    var options by remember { mutableStateOf<RuleOptions?>(null) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var tries by remember { mutableIntStateOf(0) }
    var editing by remember { mutableStateOf<RuleDraft?>(null) }
    var runsOf by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tries) {
        repo.rulesList().onSuccess {
            list = it
            loadError = null
        }.onFailure { loadError = it.message }
        if (options == null) repo.ruleOptions().onSuccess { options = it }
    }
    val bangla = bn()
    val draft = editing
    val runs = runsOf
    when {
        runs != null -> RuleRunsScreen(
            repo = repo,
            id = runs,
            zone = zone,
            onOpen = { r ->
                runsOf = null
                editing = RuleDraft.from(r)
            },
            onBack = {
                runsOf = null
                tries++
            }
        )
        draft != null -> RuleEditorScreen(
            repo = repo,
            start = draft,
            options = options,
            onRuns = { id ->
                editing = null
                runsOf = id
            },
            onDone = {
                editing = null
                tries++
            }
        )
        else -> {
            BackHandler(onBack = onBack)
            AutomationListBody(
                data = list,
                options = options,
                loadError = loadError,
                error = error,
                busy = busy,
                onToggle = { r, on ->
                    busy = true
                    error = null
                    scope.launch {
                        repo.ruleSetOn(r.id, on).onSuccess { tries++ }.onFailure { error = it.message }
                        busy = false
                    }
                },
                onOpen = { editing = RuleDraft.from(it) },
                onRuns = { runsOf = it.id },
                onStarter = { editing = RuleDraft.from(it, bangla) },
                onNew = { editing = RuleDraft() },
                onRetry = { tries++ },
                onBack = onBack
            )
        }
    }
}

// ------------------------------------------------------------------------------------------- List

private fun statusTone(status: String, c: com.sparcleads.atracker.core.ui.AtColors): Tone = when (status) {
    "active" -> c.ok
    "auto_paused" -> c.danger
    "paused" -> c.warn
    else -> c.neutral
}

private fun statusLabel(status: String) = when (status) {
    "active" -> S.string.ar_st_active
    "auto_paused" -> S.string.ar_st_auto_paused
    "paused" -> S.string.ar_st_paused
    else -> S.string.ar_st_draft
}

@Composable
fun AutomationListBody(
    data: RulesList?,
    options: RuleOptions?,
    loadError: String?,
    error: String?,
    busy: Boolean,
    onToggle: (AutoRule, Boolean) -> Unit,
    onOpen: (AutoRule) -> Unit,
    onRuns: (AutoRule) -> Unit,
    onStarter: (RuleStarter) -> Unit,
    onNew: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    AtScreen(
        stringResource(S.string.ar_title),
        onBack = onBack,
        subtitle = stringResource(S.string.ar_sub),
        bottomBar = if (data != null) {
            { BottomActionBar { AtButton(stringResource(S.string.ar_new), onNew, Modifier.weight(1f), icon = AtIcons.Plus) } }
        } else {
            null
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) LoadFailed(loadError, onRetry)
            if (data == null && loadError == null) Loading()
            if (data != null) {
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    StatTile(digits(data.active.toString()), stringResource(S.string.ar_stat_on), Modifier.weight(1f), valueColor = c.ok.fg)
                    StatTile(digits(data.runsToday.toString()), stringResource(S.string.ar_stat_runs), Modifier.weight(1f))
                    StatTile(
                        digits(data.autoPaused.toString()),
                        stringResource(S.string.ar_stat_paused),
                        Modifier.weight(1f),
                        valueColor = if (data.autoPaused > 0) c.danger.fg else c.text
                    )
                }
                CapText(stringResource(S.string.ar_yours))
                if (data.rules.isEmpty()) {
                    Text(stringResource(S.string.ar_none), style = At.type.bodySmall, color = c.textMuted)
                } else {
                    AtCard(padding = androidx.compose.foundation.layout.PaddingValues(0.dp)) {
                        data.rules.forEachIndexed { i, r ->
                            if (i > 0) HorizontalDivider(color = c.divider)
                            RuleRow(r, options, busy, onToggle, onOpen, onRuns)
                        }
                    }
                }
                if (data.starters.isNotEmpty()) {
                    CapText(stringResource(S.string.ar_starters))
                    AtCard(padding = androidx.compose.foundation.layout.PaddingValues(0.dp)) {
                        data.starters.forEachIndexed { i, s ->
                            if (i > 0) HorizontalDivider(color = c.divider)
                            Row(
                                Modifier.fillMaxWidth().clickable { onStarter(s) }.padding(horizontal = 14.dp, vertical = 12.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(10.dp)
                            ) {
                                Text(if (bn()) s.nameBn else s.nameEn, style = At.type.name, color = c.text, modifier = Modifier.weight(1f))
                                Text(stringResource(S.string.ar_add), style = At.type.label, color = c.primary)
                            }
                        }
                    }
                }
                Text(stringResource(S.string.ar_note), style = At.type.bodySmall, color = c.textMuted)
            }
        }
    }
}

@Composable
private fun RuleRow(
    r: AutoRule,
    options: RuleOptions?,
    busy: Boolean,
    onToggle: (AutoRule, Boolean) -> Unit,
    onOpen: (AutoRule) -> Unit,
    onRuns: (AutoRule) -> Unit
) {
    val c = At.colors
    Column(
        Modifier.fillMaxWidth().clickable { onOpen(r) }.padding(horizontal = 14.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(r.name, style = At.type.name, color = c.text, modifier = Modifier.weight(1f))
            if (r.status != "active") Pill(stringResource(statusLabel(r.status)), statusTone(r.status, c))
            Switch(r.isOn, onCheckedChange = { onToggle(r, it) }, enabled = !busy && r.status != "draft")
        }
        Text(ruleSentence(RuleDraft.from(r), options), style = At.type.bodySmall, color = c.textBody)
        val meta = when {
            r.status == "auto_paused" -> stringResource(S.string.ar_meta_paused, r.lastError ?: "—")
            r.lastRunAt == null -> stringResource(S.string.ar_meta_never)
            r.errorsToday > 0 -> stringResource(S.string.ar_meta_errors, r.runsToday, r.errorsToday)
            else -> stringResource(S.string.ar_meta_today, r.runsToday)
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                meta,
                style = At.type.caption,
                color = if (r.status == "auto_paused") c.danger.fg else c.textMuted,
                modifier = Modifier.weight(1f)
            )
            if (r.lastRunAt != null) {
                Text(
                    stringResource(S.string.ar_history),
                    style = At.type.label,
                    color = c.primary,
                    modifier = Modifier.clickable { onRuns(r) }.padding(4.dp)
                )
            }
        }
    }
}

// ------------------------------------------------------------------------------------------- Editor

@Composable
private fun RuleEditorScreen(repo: LeadRepository, start: RuleDraft, options: RuleOptions?, onRuns: (String) -> Unit, onDone: () -> Unit) {
    BackHandler(onBack = onDone)
    var draft by remember(start) { mutableStateOf(start) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var test by remember { mutableStateOf<RuleTestResult?>(null) }
    var testLead by remember { mutableStateOf<LeadRow?>(null) }
    var query by remember { mutableStateOf("") }
    var found by remember { mutableStateOf<List<LeadRow>>(emptyList()) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(query) {
        if (query.trim().length < 2) {
            found = emptyList()
            return@LaunchedEffect
        }
        delay(400)
        repo.page(LeadQuery(search = query, includeClosed = true), null, 0, 6).onSuccess { found = it.rows }
    }
    fun save(status: String) {
        busy = true
        error = null
        scope.launch {
            repo.ruleSave(draft.id, draft.toJson(status), draft.version).onSuccess { onDone() }.onFailure { error = it.message }
            busy = false
        }
    }
    RuleEditorBody(
        draft = draft,
        options = options,
        error = error,
        busy = busy,
        query = query,
        found = found,
        testLead = testLead,
        test = test,
        onChange = {
            draft = it
            test = null
        },
        onQuery = { query = it },
        onTest = { lead ->
            testLead = lead
            query = ""
            test = null
            error = null
            scope.launch {
                repo.ruleTest(draft.toJson(), lead.id).onSuccess { test = it }.onFailure { error = it.message }
            }
        },
        onSaveDraft = { save(if (draft.status == "active") "active" else "draft") },
        onActivate = { save("active") },
        onDelete = {
            val id = draft.id ?: return@RuleEditorBody
            busy = true
            scope.launch {
                repo.ruleDelete(id).onSuccess { onDone() }.onFailure { error = it.message }
                busy = false
            }
        },
        onRuns = { draft.id?.let(onRuns) },
        onBack = onDone
    )
}

/** A heading tag like the mockup's coloured "WHEN" label. */
@Composable
private fun BlockHead(tag: String, sub: String, color: Color) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(
            tag,
            style = At.type.cap,
            color = Color.White,
            modifier = Modifier.clip(RoundedCornerShape(6.dp)).background(color).padding(horizontal = 8.dp, vertical = 2.dp)
        )
        Text(sub, style = At.type.cap, color = At.colors.textMuted)
    }
}

@Composable
private fun RuleBox(text: String, number: Int? = null, onClick: () -> Unit, trailing: @Composable (() -> Unit)? = null) {
    val c = At.colors
    Row(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .border(1.dp, c.outline, RoundedCornerShape(12.dp))
            .clickable(onClick = onClick)
            .padding(start = 12.dp, end = 4.dp, top = 6.dp, bottom = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        if (number != null) Text(digits(number.toString()), style = At.type.label, color = c.textMuted, modifier = Modifier.width(18.dp))
        Text(text, style = At.type.name, color = c.text, modifier = Modifier.weight(1f).padding(vertical = 4.dp))
        if (trailing != null) trailing()
    }
}

@Composable
private fun SmallIcon(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String, enabled: Boolean = true, onClick: () -> Unit) {
    IconButton(onClick = onClick, enabled = enabled, modifier = Modifier.size(36.dp)) {
        Icon(icon, label, Modifier.size(18.dp), tint = if (enabled) At.colors.textMuted else At.colors.outline)
    }
}

@Composable
private fun AddLink(text: String, onClick: () -> Unit) {
    Text(text, style = At.type.label, color = At.colors.primary, modifier = Modifier.clickable(onClick = onClick).padding(vertical = 4.dp))
}

/** Which condition the sheet edits: one of the rule's (branch null) or one of a branch's. */
private data class CondSpot(val branch: Int?, val j: Int)

/** Which action the sheet edits: a step of the rule (side null), or action j on one side of the branch at step i. */
private data class ActSpot(val i: Int, val side: String?, val j: Int)

private fun RuleAction.withSide(side: String, l: List<RuleAction>) = if (side == "then") copy(then = l) else copy(otherwise = l)

@Composable
private fun MatchToggle(match: String, onPick: (String) -> Unit) {
    Segmented(
        listOf("all" to stringResource(S.string.ar_match_all), "any" to stringResource(S.string.ar_match_any)),
        match,
        onPick
    )
}

/** Under a branch step: its conditions, then what happens if they match and otherwise. */
@Composable
private fun BranchBody(
    a: RuleAction,
    o: RuleOptions?,
    canAdd: Boolean,
    onChange: (RuleAction) -> Unit,
    onCond: (Int) -> Unit,
    onAddCond: () -> Unit,
    onAct: (String, Int) -> Unit,
    onAdd: (String) -> Unit
) {
    val c = At.colors
    Column(
        Modifier
            .fillMaxWidth()
            .padding(start = 26.dp)
            .border(1.dp, c.outline, RoundedCornerShape(12.dp))
            .padding(10.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        if (a.conditions.size > 1) MatchToggle(a.op) { onChange(a.copy(op = it)) }
        a.conditions.forEachIndexed { j, cond ->
            RuleBox(conditionText(cond, o), onClick = { onCond(j) }) {
                SmallIcon(AtIcons.X, stringResource(S.string.ar_remove)) {
                    onChange(a.copy(conditions = a.conditions.filterIndexed { k, _ -> k != j }))
                }
            }
        }
        if (a.conditions.size < RuleAction.MAX_BRANCH_CONDITIONS) AddLink(stringResource(S.string.ar_add_condition), onAddCond)
        listOf("then" to S.string.ar_branch_yes, "else" to S.string.ar_branch_no).forEach { (side, label) ->
            val l = if (side == "then") a.then else a.otherwise
            Text(stringResource(label), style = At.type.label, color = if (side == "then") c.ok.fg else c.textMuted)
            l.forEachIndexed { j, x ->
                RuleBox(actionText(x, o), onClick = { onAct(side, j) }) {
                    SmallIcon(AtIcons.X, stringResource(S.string.ar_remove)) {
                        onChange(a.withSide(side, l.filterIndexed { k, _ -> k != j }))
                    }
                }
            }
            if (canAdd && l.size < RuleAction.MAX_SIDE) AddLink(stringResource(S.string.ar_add_action)) { onAdd(side) }
        }
    }
}

@Composable
fun RuleEditorBody(
    draft: RuleDraft,
    options: RuleOptions?,
    error: String?,
    busy: Boolean,
    query: String,
    found: List<LeadRow>,
    testLead: LeadRow?,
    test: RuleTestResult?,
    onChange: (RuleDraft) -> Unit,
    onQuery: (String) -> Unit,
    onTest: (LeadRow) -> Unit,
    onSaveDraft: () -> Unit,
    onActivate: () -> Unit,
    onDelete: () -> Unit,
    onRuns: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    var sheet by remember { mutableStateOf<String?>(null) }
    var condAt by remember { mutableStateOf<CondSpot?>(null) }
    var actAt by remember { mutableStateOf<ActSpot?>(null) }
    // Where the add sheets put the new item: null is the rule itself, else a branch (and its side).
    var condTo by remember { mutableStateOf<Int?>(null) }
    var actTo by remember { mutableStateOf<Pair<Int, String>?>(null) }
    fun setAction(i: Int, a: RuleAction) = onChange(draft.copy(actions = draft.actions.mapIndexed { k, x -> if (k == i) a else x }))
    var confirmDelete by remember { mutableStateOf(false) }
    val title = if (draft.id == null) stringResource(S.string.ar_new_title) else draft.name
    val subtitle = if (draft.version != null) {
        stringResource(S.string.ar_version, draft.version!!, stringResource(statusLabel(draft.status)))
    } else {
        stringResource(S.string.ar_editor_sub)
    }
    AtScreen(
        title,
        onBack = onBack,
        subtitle = digits(subtitle),
        actions = {
            if (draft.id != null) {
                IconButton(onClick = onRuns) { Icon(AtIcons.History, stringResource(S.string.ar_history), tint = c.text) }
                IconButton(onClick = { confirmDelete = true }) { Icon(AtIcons.Trash2, stringResource(S.string.ar_delete), tint = c.text) }
            }
        },
        bottomBar = {
            BottomActionBar {
                AtButton(
                    stringResource(if (draft.status == "active") S.string.common_save else S.string.ar_keep_draft),
                    onSaveDraft,
                    Modifier.weight(1f),
                    kind = ButtonKind.Outline,
                    enabled = !busy && draft.name.isNotBlank()
                )
                if (draft.status != "active") {
                    AtButton(stringResource(S.string.ar_turn_on), onActivate, Modifier.weight(1f), enabled = !busy && draft.missing == null)
                }
            }
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
            OutlinedTextField(
                draft.name,
                { onChange(draft.copy(name = it.take(80))) },
                Modifier.fillMaxWidth(),
                label = { Text(stringResource(S.string.ar_name)) },
                singleLine = true
            )
            // WHEN
            AtCard {
                BlockHead(stringResource(S.string.ar_when), stringResource(S.string.ar_when_sub), c.info.strong)
                RuleBox(triggerText(draft.trigger, options), onClick = { sheet = "trigger" }) {
                    Icon(AtIcons.ChevronDown, null, Modifier.padding(end = 8.dp).size(18.dp), tint = c.textMuted)
                }
                TriggerParams(draft, options) { onChange(draft.copy(trigger = it)) }
            }
            // ONLY IF
            AtCard {
                val anyOne = draft.match == "any" && draft.conditions.size > 1
                BlockHead(
                    stringResource(S.string.ar_if),
                    stringResource(if (anyOne) S.string.ar_if_sub_any else S.string.ar_if_sub),
                    c.warn.strong
                )
                if (draft.conditions.size > 1) MatchToggle(draft.match) { onChange(draft.copy(match = it)) }
                draft.conditions.forEachIndexed { i, cond ->
                    RuleBox(conditionText(cond, options), onClick = { condAt = CondSpot(null, i) }) {
                        SmallIcon(AtIcons.X, stringResource(S.string.ar_remove)) {
                            onChange(draft.copy(conditions = draft.conditions.filterIndexed { j, _ -> j != i }))
                        }
                    }
                }
                if (draft.conditions.size <
                    RuleDraft.MAX_CONDITIONS
                ) {
                    AddLink(stringResource(S.string.ar_add_condition)) {
                        condTo = null
                        sheet = "condition"
                    }
                }
                Text(stringResource(S.string.ar_if_note), style = At.type.caption, color = c.textMuted)
            }
            // THEN
            AtCard {
                BlockHead(stringResource(S.string.ar_then), stringResource(S.string.ar_then_sub), c.ok.strong)
                draft.actions.forEachIndexed { i, a ->
                    val head = if (a.type == "branch") {
                        stringResource(S.string.ar_a_branch_head, conditionsText(a.conditions, a.op, options))
                    } else {
                        actionText(a, options)
                    }
                    RuleBox(head, number = i + 1, onClick = { if (a.type != "branch") actAt = ActSpot(i, null, 0) }) {
                        SmallIcon(AtIcons.ChevronUp, stringResource(S.string.ar_up), enabled = i > 0) { onChange(draft.move(i, -1)) }
                        SmallIcon(AtIcons.ChevronDown, stringResource(S.string.ar_down), enabled = i < draft.actions.lastIndex) {
                            onChange(draft.move(i, 1))
                        }
                        SmallIcon(AtIcons.X, stringResource(S.string.ar_remove)) {
                            onChange(draft.copy(actions = draft.actions.filterIndexed { j, _ -> j != i }))
                        }
                    }
                    if (a.type == "branch") {
                        BranchBody(
                            a,
                            options,
                            canAdd = draft.actionCount < RuleDraft.MAX_ACTIONS,
                            onChange = { setAction(i, it) },
                            onCond = { j -> condAt = CondSpot(i, j) },
                            onAddCond = {
                                condTo = i
                                sheet = "condition"
                            },
                            onAct = { side, j -> actAt = ActSpot(i, side, j) },
                            onAdd = { side ->
                                actTo = i to side
                                sheet = "action"
                            }
                        )
                    }
                }
                if (draft.actionCount < RuleDraft.MAX_ACTIONS) {
                    AddLink(stringResource(S.string.ar_add_action)) {
                        actTo = null
                        sheet = "action"
                    }
                }
                if (draft.missing == "wait") Text(stringResource(S.string.ar_wait_last), style = At.type.caption, color = c.danger.fg)
                if (draft.waits > 0) Text(stringResource(S.string.ar_wait_note), style = At.type.caption, color = c.textMuted)
                Text(stringResource(S.string.ar_then_note), style = At.type.caption, color = c.textMuted)
            }
            // LIMITS
            AtCard {
                BlockHead(stringResource(S.string.ar_limits), stringResource(S.string.ar_limits_sub), c.neutral.strong)
                RuleStep(
                    stringResource(S.string.ar_once),
                    stringResource(if (draft.onceDays == 0) S.string.ar_once_off else S.string.ar_once_sub),
                    stringResource(S.string.ar_days_n, draft.onceDays),
                    draft.onceDays,
                    RuleDraft.ONCE_DAYS,
                    1,
                    inCard = true
                ) { onChange(draft.copy(onceDays = it)) }
                if (draft.sendsMessages) {
                    RuleStep(
                        stringResource(S.string.ar_max_messages),
                        null,
                        digits(draft.maxMessages.toString()),
                        draft.maxMessages,
                        RuleDraft.MAX_MESSAGES,
                        50,
                        inCard = true
                    ) { onChange(draft.copy(maxMessages = it.coerceAtLeast(1))) }
                }
            }
            // TEST
            AtCard {
                Text(stringResource(S.string.ar_test), style = At.type.name, color = c.text)
                AtSearchField(query, onQuery, stringResource(S.string.ar_test_search))
                found.forEach { l ->
                    Text(
                        listOfNotNull(l.name, l.phone).joinToString(" · "),
                        style = At.type.body,
                        color = c.text,
                        modifier = Modifier.fillMaxWidth().clickable { onTest(l) }.padding(vertical = 6.dp)
                    )
                }
                if (testLead != null && query.isBlank()) {
                    Text(listOfNotNull(testLead.name, testLead.phone).joinToString(" · "), style = At.type.label, color = c.text)
                    if (test != null) {
                        val lines = when {
                            test.skipped == "condition" -> stringResource(
                                S.string.ar_test_condition,
                                stringResource(conditionTitle(test.condition ?: "stage"))
                            )
                            test.skipped == "once" -> stringResource(S.string.ar_why_once)
                            else -> test.steps.map { stepLine(it) }.joinToString(" · ")
                        }
                        Text(
                            stringResource(S.string.ar_test_result, lines),
                            style = At.type.bodySmall,
                            color = c.textBody,
                            modifier = Modifier.clip(RoundedCornerShape(10.dp)).background(c.ok.bg).padding(10.dp)
                        )
                    }
                }
                if (draft.missing != null) Text(stringResource(S.string.ar_test_needs), style = At.type.caption, color = c.textMuted)
            }
        }
    }
    when (sheet) {
        "trigger" -> PickSheet(
            title = stringResource(S.string.ar_when_pick),
            items = RuleTrigger.TYPES.map { it to stringResource(triggerTitle(it)) },
            selected = setOf(draft.trigger.type),
            multi = false,
            onDone = { s ->
                s.firstOrNull()?.let { if (it != draft.trigger.type) onChange(draft.copy(trigger = RuleTrigger.of(it))) }
                sheet = null
            },
            onDismiss = { sheet = null }
        )
        "condition" -> PickSheet(
            title = stringResource(S.string.ar_add_condition),
            items = RuleCondition.TYPES.map { it to stringResource(conditionTitle(it)) },
            selected = emptySet(),
            multi = false,
            onDone = { s ->
                sheet = null
                s.firstOrNull()?.let {
                    val b = condTo?.let { i -> draft.actions.getOrNull(i) }
                    if (b == null) {
                        onChange(draft.copy(conditions = draft.conditions + RuleCondition(it)))
                        condAt = CondSpot(null, draft.conditions.size)
                    } else {
                        setAction(condTo!!, b.copy(conditions = b.conditions + RuleCondition(it)))
                        condAt = CondSpot(condTo, b.conditions.size)
                    }
                }
            },
            onDismiss = { sheet = null }
        )
        "action" -> PickSheet(
            title = stringResource(S.string.ar_add_action),
            items = (if (actTo == null) RuleAction.TYPES else RuleAction.PLAIN)
                .filter { options?.allows(it) != false && (it != "wait" || draft.waits < RuleDraft.MAX_WAITS) }
                .map { it to stringResource(actionTitle(it)) },
            selected = emptySet(),
            multi = false,
            onDone = { s ->
                sheet = null
                s.firstOrNull()?.let {
                    val to = actTo
                    val b = to?.let { (i, _) -> draft.actions.getOrNull(i) }
                    if (to == null || b == null) {
                        onChange(draft.copy(actions = draft.actions + RuleAction.of(it)))
                        when (it) {
                            "escalate" -> Unit
                            "branch" -> {
                                condTo = draft.actions.size
                                sheet = "condition"
                            }
                            else -> actAt = ActSpot(draft.actions.size, null, 0)
                        }
                    } else {
                        val side = if (to.second == "then") b.then else b.otherwise
                        setAction(to.first, b.withSide(to.second, side + RuleAction.of(it)))
                        if (it != "escalate") actAt = ActSpot(to.first, to.second, side.size)
                    }
                }
            },
            onDismiss = { sheet = null }
        )
    }
    condAt?.let { spot ->
        val b = spot.branch?.let { draft.actions.getOrNull(it) }
        val list = if (spot.branch == null) draft.conditions else b?.conditions.orEmpty()
        list.getOrNull(spot.j)?.let { cond ->
            ConditionSheet(cond, options, onDone = { n ->
                val l = list.mapIndexed { j, x -> if (j == spot.j) n else x }
                if (b == null) onChange(draft.copy(conditions = l)) else setAction(spot.branch!!, b.copy(conditions = l))
                condAt = null
            }, onDismiss = { condAt = null })
        }
    }
    actAt?.let { spot ->
        val top = draft.actions.getOrNull(spot.i)
        val side = spot.side
        val a = if (side == null) top else top?.let { if (side == "then") it.then else it.otherwise }?.getOrNull(spot.j)
        if (top != null && a != null) {
            ActionSheet(a, options, onDone = { n ->
                if (side == null) {
                    setAction(spot.i, n)
                } else {
                    val l = if (side == "then") top.then else top.otherwise
                    setAction(spot.i, top.withSide(side, l.mapIndexed { j, x -> if (j == spot.j) n else x }))
                }
                actAt = null
            }, onDismiss = { actAt = null })
        }
    }
    if (confirmDelete) {
        AtSheet(
            stringResource(S.string.ar_delete_q),
            onDismiss = { confirmDelete = false },
            subtitle = stringResource(S.string.ar_delete_sub),
            buttons = {
                AtButton(stringResource(S.string.common_cancel), { confirmDelete = false }, kind = ButtonKind.Outline)
                AtButton(stringResource(S.string.ar_delete), {
                    confirmDelete = false
                    onDelete()
                }, kind = ButtonKind.Danger)
            }
        ) {}
    }
}

/** The numbers and choices a trigger takes, under the trigger box. */
@Composable
private fun TriggerParams(d: RuleDraft, o: RuleOptions?, onChange: (RuleTrigger) -> Unit) {
    val t = d.trigger
    var pick by remember { mutableStateOf(false) }
    when (t.type) {
        "no_contact" -> RuleStep(
            stringResource(S.string.ar_days),
            null,
            stringResource(S.string.ar_days_n, t.days ?: 3),
            t.days ?: 3,
            1..365,
            1,
            inCard = true
        ) { onChange(t.copy(days = it)) }
        "overdue", "not_called" -> RuleStep(
            stringResource(S.string.ar_hours),
            null,
            stringResource(S.string.ar_hours_n, t.hours ?: 4),
            t.hours ?: 4,
            1..720,
            1,
            inCard = true
        ) { onChange(t.copy(hours = it)) }
        "visit" -> Segmented(
            RuleTrigger.VISIT.map {
                it to stringResource(
                    when (it) {
                        "planned" -> S.string.ar_visit_planned
                        "visited" -> S.string.ar_visit_visited
                        else -> S.string.ar_visit_missed
                    }
                )
            },
            t.status ?: "missed",
            { onChange(t.copy(status = it)) }
        )
        "fee_paid" -> Segmented(
            listOf("any" to stringResource(S.string.ar_fee_any), "full" to stringResource(S.string.ar_fee_full)),
            if (t.full == true) "full" else "any",
            { onChange(t.copy(full = it == "full")) }
        )
        "lead_added", "stage_changed", "call_saved" -> {
            AddLink(stringResource(S.string.ar_narrow)) { pick = true }
            if (pick) {
                val any = "" to stringResource(S.string.ar_any)
                val items = when (t.type) {
                    "lead_added" -> listOf(any) + o?.sources.orEmpty().map { it.id to it.name }
                    "stage_changed" -> listOf(any) + o?.stages.orEmpty().map { it.id to it.name }
                    else -> listOf(any) + RuleTrigger.OUTCOMES.map { it to stringResource(outcomeLabel(it)) }
                }
                val cur = when (t.type) {
                    "lead_added" -> t.sourceId
                    "stage_changed" -> t.to
                    else -> t.outcome
                } ?: ""
                PickSheet(stringResource(triggerTitle(t.type)), items, setOf(cur), false, onDone = { s ->
                    val v = s.firstOrNull()?.takeIf { it.isNotEmpty() }
                    onChange(
                        when (t.type) {
                            "lead_added" -> t.copy(sourceId = v)
                            "stage_changed" -> t.copy(to = v)
                            else -> t.copy(outcome = v)
                        }
                    )
                    pick = false
                }, onDismiss = { pick = false })
            }
        }
    }
}

/** A list to pick one or more from. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun PickSheet(
    title: String,
    items: List<Pair<String, String>>,
    selected: Set<String>,
    multi: Boolean,
    onDone: (Set<String>) -> Unit,
    onDismiss: () -> Unit
) {
    var chosen by remember { mutableStateOf(selected) }
    val c = At.colors
    AtSheet(
        title,
        onDismiss = onDismiss,
        buttons = if (multi) {
            {
                AtButton(stringResource(S.string.common_cancel), onDismiss, kind = ButtonKind.Outline)
                AtButton(stringResource(S.string.ar_done), { onDone(chosen) })
            }
        } else {
            null
        }
    ) {
        if (items.isEmpty()) Text(stringResource(S.string.ar_nothing_to_pick), style = At.type.bodySmall, color = c.textMuted)
        items.forEach { (id, label) ->
            val on = id in chosen
            Row(
                Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(10.dp))
                    .background(if (on) c.ok.bg else Color.Transparent)
                    .clickable {
                        if (multi) {
                            chosen = if (on) chosen - id else chosen + id
                        } else {
                            onDone(setOf(id))
                        }
                    }
                    .padding(horizontal = 12.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(label, style = At.type.body, color = c.text, modifier = Modifier.weight(1f))
                if (on) Icon(AtIcons.Check, null, Modifier.size(18.dp), tint = c.ok.fg)
            }
        }
    }
}

@Composable
private fun ConditionSheet(start: RuleCondition, o: RuleOptions?, onDone: (RuleCondition) -> Unit, onDismiss: () -> Unit) {
    var cond by remember(start) { mutableStateOf(start) }
    when (cond.type) {
        "stage", "course", "source", "branch", "owner" -> PickSheet(
            stringResource(conditionTitle(cond.type)),
            o?.forCondition(cond.type).orEmpty().map { it.id to it.name },
            cond.ids.toSet(),
            true,
            onDone = { onDone(cond.copy(ids = it.toList())) },
            onDismiss = onDismiss
        )
        "rating" -> PickSheet(
            stringResource(S.string.ar_ct_rating),
            RuleCondition.RATINGS.map { it to stringResource(ratingText(it)) },
            cond.values.toSet(),
            true,
            onDone = { onDone(cond.copy(values = it.toList())) },
            onDismiss = onDismiss
        )
        else -> AtSheet(
            stringResource(conditionTitle(cond.type)),
            onDismiss = onDismiss,
            buttons = {
                AtButton(stringResource(S.string.common_cancel), onDismiss, kind = ButtonKind.Outline)
                AtButton(stringResource(S.string.ar_done), { onDone(cond) }, enabled = cond.complete)
            }
        ) {
            when (cond.type) {
                "tag" -> {
                    Segmented(
                        listOf("has" to stringResource(S.string.ar_has), "not" to stringResource(S.string.ar_has_not)),
                        if (cond.has) "has" else "not",
                        { cond = cond.copy(has = it == "has") }
                    )
                    Choices(o?.tags.orEmpty().map { it.id to it.name }, cond.id) { cond = cond.copy(id = it) }
                }
                "field" -> {
                    Choices(o?.fields.orEmpty().map { it.key to (if (bn()) it.labelBn else it.labelEn) }, cond.key) {
                        cond = cond.copy(key = it)
                    }
                    Segmented(
                        listOf(
                            "eq" to stringResource(S.string.ar_op_eq),
                            "empty" to stringResource(S.string.ar_op_empty),
                            "not_empty" to stringResource(S.string.ar_op_filled)
                        ),
                        cond.op,
                        { cond = cond.copy(op = it) }
                    )
                    if (cond.op == "eq") {
                        OutlinedTextField(
                            cond.value.orEmpty(),
                            { cond = cond.copy(value = it.take(200)) },
                            Modifier.fillMaxWidth(),
                            label = { Text(stringResource(S.string.ar_value)) },
                            singleLine = true
                        )
                    }
                }
                "time" -> {
                    ClockStep(stringResource(S.string.ar_from), QuietHours.parse(cond.from) ?: 540) {
                        cond = cond.copy(from = QuietHours.clock(it))
                    }
                    ClockStep(stringResource(S.string.ar_to), QuietHours.parse(cond.to) ?: 1080) {
                        cond = cond.copy(to = QuietHours.clock(it))
                    }
                }
                else -> Segmented(
                    listOf("work" to stringResource(S.string.ar_c_working), "off" to stringResource(S.string.ar_c_holiday)),
                    if (cond.working) "work" else "off",
                    { cond = cond.copy(working = it == "work") }
                )
            }
        }
    }
}

/** Chips to pick one item. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Choices(items: List<Pair<String, String>>, selected: String?, onPick: (String) -> Unit) {
    if (items.isEmpty()) {
        Text(stringResource(S.string.ar_nothing_to_pick), style = At.type.bodySmall, color = At.colors.textMuted)
        return
    }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        items.forEach { (id, label) -> FilterPill(label, id == selected, { onPick(id) }) }
    }
}

@Composable
private fun ActionSheet(start: RuleAction, o: RuleOptions?, onDone: (RuleAction) -> Unit, onDismiss: () -> Unit) {
    var a by remember(start) { mutableStateOf(start) }
    AtSheet(
        stringResource(actionTitle(a.type)),
        onDismiss = onDismiss,
        buttons = {
            AtButton(stringResource(S.string.common_cancel), onDismiss, kind = ButtonKind.Outline)
            AtButton(stringResource(S.string.ar_done), { onDone(a) }, enabled = a.complete)
        }
    ) {
        when (a.type) {
            "next_call" -> {
                Segmented(
                    listOf(
                        "minutes" to stringResource(S.string.ar_unit_minutes),
                        "hours" to stringResource(S.string.ar_unit_hours),
                        "days" to stringResource(S.string.ar_unit_days)
                    ),
                    a.unit,
                    {
                        a = a.copy(
                            unit = it,
                            n = if (it == "days") {
                                1
                            } else if (it == "hours") {
                                2
                            } else {
                                10
                            }
                        )
                    }
                )
                val range = when (a.unit) {
                    "minutes" -> 5..1440
                    "hours" -> 1..720
                    else -> 0..90
                }
                RuleStep(
                    stringResource(S.string.ar_after),
                    null,
                    digits(a.n.toString()),
                    a.n,
                    range,
                    if (a.unit == "minutes") 5 else 1,
                    inCard = true
                ) { a = a.copy(n = it) }
                if (a.unit == "days") {
                    ClockStep(stringResource(S.string.ar_at_time), QuietHours.parse(a.at) ?: 600) { a = a.copy(at = QuietHours.clock(it)) }
                }
                OutlinedTextField(
                    a.note.orEmpty(),
                    { a = a.copy(note = it.take(200)) },
                    Modifier.fillMaxWidth(),
                    label = { Text(stringResource(S.string.ar_note_opt)) }
                )
                Text(actionText(a, o), style = At.type.bodySmall, color = At.colors.textMuted)
            }
            "stage" -> Choices(o?.stages.orEmpty().filter { it.kind == "open" }.map { it.id to it.name }, a.stageId) {
                a = a.copy(stageId = it)
            }
            "assign" -> {
                Segmented(
                    listOf(
                        "user" to stringResource(S.string.ar_to_person),
                        "team" to stringResource(S.string.ar_to_team),
                        "round_robin" to stringResource(S.string.ar_to_turns)
                    ),
                    a.to,
                    { a = a.copy(to = it) }
                )
                if (a.to == "user") {
                    Choices(o?.members.orEmpty().map { it.id to it.name }, a.userId) { a = a.copy(userId = it) }
                } else {
                    Choices(o?.teams.orEmpty().map { it.id to it.name }, a.teamId) { a = a.copy(teamId = it) }
                    Text(
                        stringResource(if (a.to == "team") S.string.ar_team_least else S.string.ar_team_turns),
                        style = At.type.caption,
                        color = At.colors.textMuted
                    )
                }
            }
            "tag_add", "tag_remove" -> Choices(o?.tags.orEmpty().map { it.id to it.name }, a.tagId) { a = a.copy(tagId = it) }
            "field" -> {
                Choices(
                    listOf("rating" to stringResource(S.string.ar_ct_rating)) +
                        o?.fields.orEmpty().map { it.key to (if (bn()) it.labelBn else it.labelEn) },
                    a.key
                ) { a = a.copy(key = it, value = null) }
                if (a.key == "rating") {
                    Choices(RuleCondition.RATINGS.map { it to stringResource(ratingText(it)) }, a.value) { a = a.copy(value = it) }
                } else if (a.key != null) {
                    OutlinedTextField(
                        a.value.orEmpty(),
                        { a = a.copy(value = it.take(200)) },
                        Modifier.fillMaxWidth(),
                        label = { Text(stringResource(S.string.ar_value)) },
                        singleLine = true
                    )
                }
            }
            "sms", "email" -> {
                val ready = if (a.type == "sms") o?.can?.sms else o?.can?.email
                if (ready == false) {
                    Banner(
                        stringResource(
                            if (a.type ==
                                "sms"
                            ) {
                                S.string.ar_sms_off
                            } else {
                                S.string.ar_email_off
                            }
                        ),
                        At.colors.warn,
                        icon = AtIcons.Info
                    )
                }
                Choices(o?.templates.orEmpty().filter { a.type in it.channels }.map { it.id to it.name }, a.templateId) {
                    a = a.copy(templateId = it)
                }
                Text(stringResource(S.string.ar_consent_note), style = At.type.caption, color = At.colors.textMuted)
            }
            "notify" -> {
                Segmented(
                    listOf(
                        "owner" to stringResource(S.string.ar_who_owner),
                        "team_lead" to stringResource(S.string.ar_who_tl),
                        "user" to stringResource(S.string.ar_who_person),
                        "admins" to stringResource(S.string.ar_who_admins)
                    ),
                    a.to,
                    { a = a.copy(to = it) }
                )
                if (a.to == "user") Choices(o?.members.orEmpty().map { it.id to it.name }, a.userId) { a = a.copy(userId = it) }
                OutlinedTextField(
                    a.text.orEmpty(),
                    { a = a.copy(text = it.take(200)) },
                    Modifier.fillMaxWidth(),
                    label = { Text(stringResource(S.string.ar_notice_opt)) }
                )
            }
            "wait" -> {
                Segmented(
                    listOf(
                        "minutes" to stringResource(S.string.ar_unit_minutes),
                        "hours" to stringResource(S.string.ar_unit_hours),
                        "days" to stringResource(S.string.ar_unit_days)
                    ),
                    a.unit,
                    {
                        a = a.copy(
                            unit = it,
                            n = if (it == "minutes") {
                                30
                            } else if (it == "hours") {
                                2
                            } else {
                                1
                            }
                        )
                    }
                )
                val range = RuleAction.waitRange(a.unit).let { if (a.unit == "minutes") 5..it.last else it }
                RuleStep(
                    stringResource(S.string.ar_for),
                    null,
                    digits(a.n.toString()),
                    a.n,
                    range,
                    if (a.unit == "minutes") 5 else 1,
                    inCard = true
                ) { a = a.copy(n = it) }
                Text(actionText(a, o), style = At.type.bodySmall, color = At.colors.textMuted)
                Text(stringResource(S.string.ar_wait_note), style = At.type.caption, color = At.colors.textMuted)
            }
            "self_link" -> {
                val off = when {
                    o?.can?.selfLink == false -> S.string.ar_self_link_off
                    o?.can?.sms == false -> S.string.ar_sms_off
                    else -> null
                }
                if (off != null) Banner(stringResource(off), At.colors.warn, icon = AtIcons.Info)
                Text(stringResource(S.string.ar_self_link_note), style = At.type.bodySmall, color = At.colors.textMuted)
            }
            else -> Text(stringResource(S.string.ar_escalate_note), style = At.type.bodySmall, color = At.colors.textMuted)
        }
    }
}

// ------------------------------------------------------------------------------------------- Runs

@Composable
private fun RuleRunsScreen(repo: LeadRepository, id: String, zone: ZoneId, onOpen: (AutoRule) -> Unit, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    var filter by remember { mutableStateOf<String?>(null) }
    var data by remember { mutableStateOf<RuleRuns?>(null) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var tries by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(filter, tries) {
        repo.ruleRuns(id, filter).onSuccess {
            data = it
            loadError = null
        }.onFailure { loadError = it.message }
    }
    RuleRunsBody(
        data = data,
        filter = filter,
        zone = zone,
        loadError = loadError,
        busy = busy,
        onFilter = { filter = it },
        onOpen = { data?.rule?.let(onOpen) },
        onTurnOn = {
            busy = true
            scope.launch {
                repo.ruleSetOn(id, true).onSuccess { tries++ }.onFailure { loadError = it.message }
                busy = false
            }
        },
        onRetry = { tries++ },
        onBack = onBack
    )
}

@Composable
fun RuleRunsBody(
    data: RuleRuns?,
    filter: String?,
    zone: ZoneId,
    loadError: String?,
    busy: Boolean,
    onFilter: (String?) -> Unit,
    onOpen: () -> Unit,
    onTurnOn: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    AtScreen(
        data?.rule?.name ?: stringResource(S.string.ar_history),
        onBack = onBack,
        subtitle = stringResource(S.string.ar_runs_sub)
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) LoadFailed(loadError, onRetry)
            if (data == null && loadError == null) Loading()
            if (data != null) {
                if (data.rule.status == "auto_paused") {
                    AtCard(color = c.danger.bg, border = null) {
                        Text(stringResource(S.string.ar_paused_title), style = At.type.name, color = c.danger.fg)
                        Text(
                            stringResource(S.string.ar_paused_body, data.rule.lastError ?: "—"),
                            style = At.type.bodySmall,
                            color = c.textBody
                        )
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            AtButton(
                                stringResource(S.string.ar_open_rule),
                                onOpen,
                                Modifier.weight(1f),
                                kind = ButtonKind.Outline,
                                compact = true
                            )
                            AtButton(
                                stringResource(S.string.ar_turn_on_again),
                                onTurnOn,
                                Modifier.weight(1f),
                                enabled = !busy,
                                compact = true
                            )
                        }
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    FilterPill(stringResource(S.string.ar_f_all), filter == null, { onFilter(null) })
                    FilterPill(stringResource(S.string.ar_f_done), filter == "done", { onFilter("done") })
                    FilterPill(stringResource(S.string.ar_f_skipped), filter == "skipped", { onFilter("skipped") })
                    FilterPill(stringResource(S.string.ar_f_error), filter == "error", { onFilter("error") })
                }
                if (data.runs.isEmpty()) {
                    Text(stringResource(S.string.ar_runs_none), style = At.type.bodySmall, color = c.textMuted)
                } else {
                    AtCard(padding = androidx.compose.foundation.layout.PaddingValues(0.dp)) {
                        data.runs.forEachIndexed { i, r ->
                            if (i > 0) HorizontalDivider(color = c.divider)
                            Column(
                                Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 11.dp),
                                verticalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Text(r.lead ?: "—", style = At.type.name, color = c.text, modifier = Modifier.weight(1f))
                                    Text(LeadTime.dayTime(r.ranAt, zone) ?: r.ranAt, style = At.type.caption, color = c.textMuted)
                                }
                                Text(
                                    runLine(r),
                                    style = At.type.bodySmall,
                                    color = when (r.status) {
                                        "error" -> c.danger.fg
                                        "skipped" -> c.textMuted
                                        else -> c.textBody
                                    }
                                )
                            }
                        }
                    }
                }
                Text(stringResource(S.string.ar_runs_note), style = At.type.caption, color = c.textMuted)
            }
        }
    }
}
