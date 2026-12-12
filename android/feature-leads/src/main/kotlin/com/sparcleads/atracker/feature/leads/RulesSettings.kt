package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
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
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.MessageDates
import com.sparcleads.atracker.core.model.NoContactConfig
import com.sparcleads.atracker.core.model.QuietHours
import com.sparcleads.atracker.core.model.ScoreBandCounts
import com.sparcleads.atracker.core.model.ScoreConfig
import com.sparcleads.atracker.core.model.SlaSettings
import com.sparcleads.atracker.core.model.SpeedConfig
import com.sparcleads.atracker.core.model.Stage
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.RowGroup
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

// Settings → Rules, first part (D231): the scoring points with a preview of the chance bands, and
// Reminders & SLA (speed to lead, days without contact per stage, quiet hours).

private fun bangla() = java.util.Locale.getDefault().language == "bn"

private fun stageLabel(s: Stage) = if (bangla() && !s.nameBn.isNullOrBlank()) s.nameBn!! else s.name

@Composable
internal fun Loading() {
    Box(Modifier.fillMaxWidth().padding(32.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
}

@Composable
internal fun LoadFailed(error: String, onRetry: () -> Unit) {
    Banner(error, At.colors.danger, icon = AtIcons.TriangleAlert, action = stringResource(S.string.common_retry), onAction = onRetry)
}

/** A row with a title, a line under it and − value + buttons. */
@Composable
internal fun RuleStep(
    title: String,
    sub: String?,
    shown: String,
    value: Int,
    range: IntRange,
    step: Int,
    inCard: Boolean = false,
    color: Color = At.colors.text,
    onChange: (Int) -> Unit
) {
    val c = At.colors
    Row(
        Modifier.fillMaxWidth().padding(start = if (inCard) 0.dp else 14.dp, end = if (inCard) 0.dp else 6.dp, top = 2.dp, bottom = 2.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = At.type.name, color = c.text)
            if (sub != null) Text(sub, style = At.type.caption, color = c.textMuted)
        }
        IconButton(onClick = { onChange((value - step).coerceIn(range)) }, enabled = value > range.first) {
            Icon(AtIcons.Minus, stringResource(S.string.rs_less), tint = if (value > range.first) c.text else c.outline)
        }
        Text(
            shown,
            style = At.type.name.copy(fontSize = 15.sp),
            color = color,
            textAlign = TextAlign.Center,
            modifier = Modifier.width(64.dp)
        )
        IconButton(onClick = { onChange((value + step).coerceIn(range)) }, enabled = value < range.last) {
            Icon(AtIcons.Plus, stringResource(S.string.rs_more), tint = if (value < range.last) c.text else c.outline)
        }
    }
}

@Composable
internal fun SwitchLine(title: String, sub: String?, on: Boolean, onChange: (Boolean) -> Unit) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = At.type.name, color = At.colors.text)
            if (sub != null) Text(sub, style = At.type.bodySmall, color = At.colors.textMuted)
        }
        Switch(on, onCheckedChange = onChange)
    }
}

@Composable
private fun SaveBar(
    note: String?,
    noteOk: Boolean,
    enabled: Boolean,
    busy: Boolean,
    left: (@Composable RowScope.() -> Unit)? = null,
    onSave: () -> Unit
) {
    val c = At.colors
    BottomActionBar {
        if (left != null) {
            left()
        } else {
            Text(
                note ?: stringResource(S.string.is_save_hint),
                style = At.type.bodySmall,
                color = if (noteOk) c.ok.fg else c.textMuted,
                modifier = Modifier.weight(1f)
            )
        }
        AtButton(stringResource(S.string.common_save), onSave, enabled = enabled && !busy)
    }
}

// ------------------------------------------------------------------------------------------- Scoring

@Composable
fun ScoringScreen(repo: LeadRepository, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    var loaded by remember { mutableStateOf<Pair<ScoreConfig, Int>?>(null) }
    var defaults by remember { mutableStateOf<ScoreConfig?>(null) }
    var cfg by remember { mutableStateOf<ScoreConfig?>(null) }
    var current by remember { mutableStateOf<ScoreBandCounts?>(null) }
    var preview by remember { mutableStateOf<ScoreBandCounts?>(null) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf<Int?>(null) }
    var busy by remember { mutableStateOf(false) }
    var tries by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tries) {
        repo.scoreSettings().onSuccess {
            val c = ScoreConfig.from(it.config)
            loaded = c to it.version
            defaults = ScoreConfig.from(it.defaults)
            cfg = c
            current = it.bands ?: ScoreBandCounts()
            preview = it.bands ?: ScoreBandCounts()
            loadError = null
        }.onFailure { loadError = it.message }
    }
    val draft = cfg
    LaunchedEffect(draft) {
        if (draft == null || draft == loaded?.first) return@LaunchedEffect
        delay(600)
        repo.scorePreview(draft.toJson()).onSuccess { preview = it }
    }
    ScoringBody(
        cfg = draft,
        current = current,
        preview = preview,
        changed = draft != null && draft != loaded?.first,
        loadError = loadError,
        error = error,
        saved = saved,
        busy = busy,
        onChange = {
            cfg = it
            saved = null
            error = null
        },
        onReset = { defaults?.let { cfg = it } },
        onSave = {
            val c = cfg ?: return@ScoringBody
            val v = loaded?.second ?: 0
            busy = true
            scope.launch {
                repo.setSetting("lead_score", c.toJson(), v)
                    .onSuccess {
                        val n = repo.recalcLeadScores().getOrDefault(0)
                        saved = n
                        tries++
                    }.onFailure { error = it.message }
                busy = false
            }
        },
        onRetry = { tries++ },
        onBack = onBack
    )
}

@Composable
fun ScoringBody(
    cfg: ScoreConfig?,
    current: ScoreBandCounts?,
    preview: ScoreBandCounts?,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Int?,
    busy: Boolean,
    onChange: (ScoreConfig) -> Unit,
    onReset: () -> Unit,
    onSave: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    AtScreen(
        stringResource(S.string.rs_score_title),
        onBack = onBack,
        subtitle = stringResource(S.string.rs_score_sub),
        bottomBar = if (cfg != null) {
            {
                SaveBar(
                    note = saved?.let { n -> stringResource(S.string.rs_saved_n, n) },
                    noteOk = saved != null,
                    enabled = changed,
                    busy = busy,
                    left = if (saved == null) {
                        { AtButton(stringResource(S.string.rs_reset), onReset, Modifier.weight(1f), kind = ButtonKind.Outline) }
                    } else {
                        null
                    },
                    onSave = onSave
                )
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
            if (cfg != null) {
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
                RowGroup(
                    rows = listOf {
                        SwitchLine(stringResource(S.string.rs_on), null, cfg.enabled) { onChange(cfg.copy(enabled = it)) }
                    }
                )
                if (cfg.enabled) {
                    BandsCard(preview, current, changed)
                    RowGroup(
                        rows = listOf {
                            RuleStep(
                                stringResource(S.string.rs_base),
                                stringResource(S.string.rs_base_sub),
                                stringResource(S.string.fl_num, cfg.base),
                                cfg.base,
                                ScoreConfig.BASE,
                                5
                            ) { onChange(cfg.copy(base = it)) }
                        }
                    )
                    CapText(stringResource(S.string.rs_plus))
                    PointsGroup(cfg, ScoreConfig.PLUS, onChange)
                    CapText(stringResource(S.string.rs_minus))
                    PointsGroup(cfg, ScoreConfig.MINUS, onChange)
                    Text(stringResource(S.string.rs_score_note), style = At.type.bodySmall, color = c.textMuted)
                } else {
                    Text(stringResource(S.string.rs_off_note), style = At.type.bodySmall, color = c.textMuted)
                }
            }
        }
    }
}

@Composable
private fun PointsGroup(cfg: ScoreConfig, keys: List<String>, onChange: (ScoreConfig) -> Unit) {
    val c = At.colors
    RowGroup(
        rows = keys.map<String, @Composable () -> Unit> { k ->
            {
                val p = cfg.point(k)
                RuleStep(
                    stringResource(scoreReasonLabel(k)),
                    null,
                    stringResource(S.string.rs_pts, p),
                    p,
                    ScoreConfig.POINTS,
                    5,
                    color = when {
                        p > 0 -> c.ok.fg
                        p < 0 -> c.danger.fg
                        else -> c.textMuted
                    }
                ) { onChange(cfg.with(k, it)) }
            }
        }
    )
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun BandsCard(preview: ScoreBandCounts?, current: ScoreBandCounts?, changed: Boolean) {
    val c = At.colors
    val b = preview ?: ScoreBandCounts()
    AtCard {
        Text(stringResource(S.string.rs_bands_now), style = At.type.cap, color = c.textMuted)
        val total = (b.likely + b.maybe + b.unlikely).coerceAtLeast(1)
        Row(Modifier.fillMaxWidth().height(12.dp).clip(RoundedCornerShape(6.dp)).background(c.outline)) {
            if (b.likely > 0) Box(Modifier.weight(b.likely.toFloat() / total).fillMaxHeight().background(c.ok.strong))
            if (b.maybe > 0) Box(Modifier.weight(b.maybe.toFloat() / total).fillMaxHeight().background(c.warn.strong))
            if (b.unlikely > 0) Box(Modifier.weight(b.unlikely.toFloat() / total).fillMaxHeight().background(c.neutral.strong))
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(stringResource(S.string.rs_likely_n, b.likely), style = At.type.bodySmall, color = c.ok.fg)
            Text(stringResource(S.string.rs_maybe_n, b.maybe), style = At.type.bodySmall, color = c.warn.fg)
            Text(stringResource(S.string.rs_unlikely_n, b.unlikely), style = At.type.bodySmall, color = c.text)
        }
        if (changed && current != null) {
            Text(
                stringResource(S.string.rs_before, current.likely, current.maybe, current.unlikely),
                style = At.type.caption,
                color = c.textMuted
            )
        }
    }
}

// ------------------------------------------------------------------------------------------- Reminders & SLA

@Composable
fun SlaScreen(repo: LeadRepository, canSpeed: Boolean, canQuiet: Boolean, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    var loaded by remember { mutableStateOf<SlaSettings?>(null) }
    var form by remember { mutableStateOf<SlaSettings?>(null) }
    var stages by remember { mutableStateOf<List<Stage>>(emptyList()) }
    var counts by remember { mutableStateOf<Map<String, Int>>(emptyMap()) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var tries by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tries) {
        repo.settings().onSuccess {
            val s = SlaSettings.from(it)
            loaded = s
            form = s
            loadError = null
        }.onFailure { loadError = it.message }
        repo.lookups().onSuccess { l -> stages = l.stages.filter { it.isOpen && it.isActive }.sortedBy { it.sortOrder } }
        if (canSpeed) repo.noContactCounts().onSuccess { counts = it }
    }
    SlaBody(
        s = form,
        stages = stages,
        counts = counts,
        canSpeed = canSpeed,
        canQuiet = canQuiet,
        changed = form != null && form != loaded,
        loadError = loadError,
        error = error,
        saved = saved,
        busy = busy,
        onChange = {
            form = it
            saved = false
            error = null
        },
        onSave = {
            val f = form ?: return@SlaBody
            val l = loaded ?: return@SlaBody
            busy = true
            scope.launch {
                var r: Result<Unit> = Result.success(Unit)
                if (canSpeed && f.speed != l.speed) r = repo.setSetting("speed_to_lead", f.speed.toJson(), l.speedVersion)
                if (r.isSuccess && canSpeed && f.noContact != l.noContact) {
                    r = repo.setSetting("no_contact", f.noContact.toJson(), l.noContactVersion)
                }
                if (r.isSuccess && canQuiet && f.quiet != l.quiet) r = repo.setSetting("quiet_hours", f.quiet.toJson(), l.quietVersion)
                if (r.isSuccess && canQuiet && f.notifications != l.notifications) {
                    r = repo.setSetting("notifications", f.notifications, l.notificationsVersion)
                }
                r.onSuccess {
                    saved = true
                    tries++
                }.onFailure { error = it.message }
                busy = false
            }
        },
        onRetry = { tries++ },
        onBack = onBack
    )
}

@Composable
fun SlaBody(
    s: SlaSettings?,
    stages: List<Stage>,
    counts: Map<String, Int>,
    canSpeed: Boolean,
    canQuiet: Boolean,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    onChange: (SlaSettings) -> Unit,
    onSave: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    AtScreen(
        stringResource(S.string.rs_sla_title),
        onBack = onBack,
        subtitle = stringResource(S.string.rs_sla_sub),
        bottomBar = if (s != null) {
            {
                SaveBar(
                    note = if (saved) stringResource(S.string.acc_saved) else null,
                    noteOk = saved,
                    enabled = changed,
                    busy = busy,
                    onSave = onSave
                )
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
            if (s == null && loadError == null) Loading()
            if (s != null) {
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
                if (canSpeed) {
                    CapText(stringResource(S.string.rs_first_call))
                    SpeedGroup(s.speed) { onChange(s.copy(speed = it)) }
                    CapText(stringResource(S.string.rs_no_contact))
                    NoContactGroup(s.noContact, stages, counts) { onChange(s.copy(noContact = it)) }
                }
                if (canQuiet) {
                    CapText(stringResource(S.string.rs_quiet))
                    QuietGroup(s, onChange)
                }
            }
        }
    }
}

@Composable
private fun SpeedGroup(sp: SpeedConfig, onChange: (SpeedConfig) -> Unit) {
    val rows = mutableListOf<@Composable () -> Unit>({
        SwitchLine(stringResource(S.string.rs_speed_on), null, sp.enabled) { onChange(sp.copy(enabled = it)) }
    })
    if (sp.enabled) {
        rows += {
            RuleStep(
                stringResource(S.string.rs_owner_after),
                stringResource(S.string.rs_owner_after_sub),
                stringResource(S.string.rs_minutes, sp.minutes),
                sp.minutes,
                SpeedConfig.MINUTES,
                5
            ) { onChange(sp.copy(minutes = it)) }
        }
        rows += {
            HoursStep(
                stringResource(S.string.rs_tl_after),
                stringResource(S.string.rs_tl_after_sub),
                sp.teamLeadHours,
                SpeedConfig.TEAM_LEAD_HOURS
            ) {
                onChange(sp.copy(teamLeadHours = it))
            }
        }
        rows += {
            HoursStep(stringResource(S.string.rs_admin_after), null, sp.adminHours, SpeedConfig.ADMIN_HOURS) {
                onChange(sp.copy(adminHours = it))
            }
        }
        rows += {
            SwitchLine(stringResource(S.string.rs_working_only), stringResource(S.string.rs_working_only_sub), sp.workingHoursOnly) {
                onChange(sp.copy(workingHoursOnly = it))
            }
        }
    }
    RowGroup(rows = rows)
}

/** Hours with "off" below the first step (null = that step is off). */
@Composable
private fun HoursStep(title: String, sub: String?, hours: Int?, range: IntRange, onChange: (Int?) -> Unit) {
    val v = hours ?: (range.first - 1)
    RuleStep(
        title,
        sub,
        if (hours == null) stringResource(S.string.rs_off) else stringResource(S.string.rs_hours, hours),
        v,
        (range.first - 1)..range.last,
        1
    ) { onChange(if (it < range.first) null else it) }
}

@Composable
private fun NoContactGroup(nc: NoContactConfig, stages: List<Stage>, counts: Map<String, Int>, onChange: (NoContactConfig) -> Unit) {
    val c = At.colors
    val rows = mutableListOf<@Composable () -> Unit>({
        SwitchLine(stringResource(S.string.rs_speed_on), null, nc.enabled) { onChange(nc.copy(enabled = it)) }
    })
    if (nc.enabled) {
        stages.forEach { st ->
            rows += {
                val d = nc.days(st.key)
                RuleStep(
                    stageLabel(st),
                    counts[st.key]?.takeIf { it > 0 && d > 0 }?.let { stringResource(S.string.rs_past_n, it) },
                    if (d == 0) stringResource(S.string.rs_off) else stringResource(S.string.rs_days, d),
                    d,
                    NoContactConfig.DAYS,
                    1
                ) { onChange(nc.with(st.key, it)) }
            }
        }
    }
    RowGroup(rows = rows)
    Text(stringResource(S.string.rs_no_contact_note), style = At.type.bodySmall, color = c.textMuted)
}

internal fun clockText(minutes: Int): String = QuietHours.clock(minutes).let { if (bangla()) MessageDates.bnDigits(it) else it }

@Composable
private fun QuietGroup(s: SlaSettings, onChange: (SlaSettings) -> Unit) {
    val c = At.colors
    val q = s.quiet
    RowGroup(
        rows = listOf(
            { ClockStep(stringResource(S.string.rs_quiet_start), q.start) { onChange(s.copy(quiet = q.copy(start = it))) } },
            { ClockStep(stringResource(S.string.rs_quiet_end), q.end) { onChange(s.copy(quiet = q.copy(end = it))) } },
            {
                SwitchLine(stringResource(S.string.rs_quiet_assigned), null, s.assignedInQuiet) { onChange(s.withAssignedInQuiet(it)) }
            }
        )
    )
    Text(
        stringResource(if (q.off) S.string.rs_quiet_off else S.string.rs_quiet_note),
        style = At.type.bodySmall,
        color = if (q.off) c.warn.fg else c.textMuted
    )
}

/** A time of day moved in half-hour steps, round the clock. */
@Composable
internal fun ClockStep(title: String, minutes: Int, onChange: (Int) -> Unit) {
    val c = At.colors
    Row(
        Modifier.fillMaxWidth().padding(start = 14.dp, end = 6.dp, top = 2.dp, bottom = 2.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(title, style = At.type.name, color = c.text, modifier = Modifier.weight(1f))
        IconButton(onClick = { onChange(QuietHours.step(minutes, up = false)) }) {
            Icon(AtIcons.Minus, stringResource(S.string.rs_less), tint = c.text)
        }
        Text(
            clockText(minutes),
            style = At.type.name.copy(fontSize = 15.sp),
            color = c.text,
            textAlign = TextAlign.Center,
            modifier = Modifier.width(64.dp)
        )
        IconButton(onClick = { onChange(QuietHours.step(minutes, up = true)) }) {
            Icon(AtIcons.Plus, stringResource(S.string.rs_more), tint = c.text)
        }
    }
}
