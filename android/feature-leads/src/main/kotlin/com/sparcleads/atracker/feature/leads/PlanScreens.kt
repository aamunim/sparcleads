package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.LinearProgressIndicator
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
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.PlanMeter
import com.sparcleads.atracker.core.model.PlanStatus
import com.sparcleads.atracker.core.model.SupportGrant
import com.sparcleads.atracker.core.model.SupportText
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.Pill
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlinx.coroutines.launch

// More → Plan and usage (§8.2 item 4, §8.5.2) and More → Support access (§8.4.6).

@Composable
fun PlanScreen(repo: LeadRepository, zone: ZoneId, onBack: () -> Unit) {
    var plan by remember { mutableStateOf<PlanStatus?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = onBack)
    LaunchedEffect(Unit) { repo.planStatus().onSuccess { plan = it }.onFailure { error = it.message } }
    val c = At.colors
    val bangla = Locale.getDefault().language == "bn"
    val fmt = remember { DateTimeFormatter.ofPattern("d MMM yyyy") }
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.plan_title), onBack = onBack)
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            val p = plan ?: return@Column
            AtCard(Modifier.fillMaxWidth()) {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(p.plan?.name(bangla) ?: stringResource(S.string.plan_none), style = At.type.heading, color = c.text)
                    p.plan?.let { pl ->
                        val price = if (pl.period == "yearly") pl.priceYearly else pl.priceMonthly
                        price?.let {
                            Text(
                                stringResource(
                                    if (pl.period == "yearly") S.string.plan_price_year else S.string.plan_price_month,
                                    "%,.0f".format(it)
                                ),
                                style = At.type.body,
                                color = c.textMuted
                            )
                        }
                        SupportText.instant(pl.renewsAt)?.let {
                            Text(
                                stringResource(S.string.plan_renews, it.atZone(zone).format(fmt)),
                                style = At.type.bodySmall,
                                color = c.textMuted
                            )
                        }
                    }
                    SupportText.instant(p.trialEndsAt)?.takeIf { p.status == "trial" }?.let {
                        Text(
                            stringResource(S.string.plan_trial_ends, it.atZone(zone).format(fmt)),
                            style = At.type.bodySmall,
                            color = c.warn.fg
                        )
                    }
                }
            }
            if (p.warnings.isNotEmpty()) Banner(stringResource(S.string.plan_warn), c.warn, icon = AtIcons.TriangleAlert)
            CapText(stringResource(S.string.plan_usage))
            p.meters.forEach { m -> MeterRow(m) }
            Text(stringResource(S.string.plan_change_hint), style = At.type.bodySmall, color = c.textMuted)
        }
    }
}

@Composable
private fun MeterRow(m: PlanMeter) {
    val c = At.colors
    val tone = when (m.level) {
        "full" -> c.danger
        "warn" -> c.warn
        else -> c.ok
    }
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(meterName(m.meter), style = At.type.name, color = c.text, modifier = Modifier.weight(1f))
                Text(
                    if (m.max == null) "${m.used} · ${stringResource(S.string.plan_unlimited)}" else "${m.used} / ${m.max}",
                    style = At.type.label,
                    color = c.text
                )
            }
            m.fraction?.let { f -> LinearProgressIndicator(progress = { f }, modifier = Modifier.fillMaxWidth(), color = tone.fg) }
            if (m.max != null && m.mode == "hard" && m.level == "full") {
                Text(stringResource(S.string.plan_hard_full), style = At.type.bodySmall, color = c.danger.fg)
            }
        }
    }
}

@Composable
private fun meterName(meter: String): String = when (meter) {
    "members" -> stringResource(S.string.plan_m_members)
    "open_leads" -> stringResource(S.string.plan_m_open_leads)
    "branches" -> stringResource(S.string.plan_m_branches)
    "levels" -> stringResource(S.string.plan_m_levels)
    "sms_month" -> stringResource(S.string.plan_m_sms)
    else -> meter
}

/** The owner answers platform support's requests and ends active access. */
@Composable
fun SupportAccessScreen(repo: LeadRepository, zone: ZoneId, onBack: () -> Unit) {
    var grants by remember { mutableStateOf<List<SupportGrant>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var tick by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    BackHandler(onBack = onBack)
    LaunchedEffect(tick) { repo.supportGrants().onSuccess { grants = it }.onFailure { error = it.message } }
    val c = At.colors
    val fmt = remember { DateTimeFormatter.ofPattern("d MMM, h:mm a") }
    fun act(block: suspend () -> Result<*>) {
        scope.launch { block().onSuccess { tick++ }.onFailure { error = it.message } }
    }
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.sa_title), onBack = onBack)
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Banner(stringResource(S.string.sa_intro), c.info, icon = AtIcons.Info)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            if (grants?.isEmpty() == true) EmptyState(stringResource(S.string.sa_empty))
            grants?.forEach { g ->
                AtCard(Modifier.fillMaxWidth()) {
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text(g.requestedBy ?: "—", style = At.type.name, color = c.text, modifier = Modifier.weight(1f))
                            Pill(stringResource(stateLabel(g.state)), stateTone(g.state))
                        }
                        Text(g.purpose, style = At.type.body, color = c.text)
                        Text(
                            stringResource(
                                S.string.sa_what,
                                stringResource(if (g.access == "fix") S.string.sa_access_fix else S.string.sa_access_view),
                                g.actAsRole,
                                g.hours
                            ),
                            style = At.type.bodySmall,
                            color = c.textMuted
                        )
                        if (g.state == "active") {
                            SupportText.instant(g.endsAt)?.let {
                                Text(
                                    stringResource(S.string.sa_until, it.atZone(zone).format(fmt)),
                                    style = At.type.bodySmall,
                                    color = c.warn.fg
                                )
                            }
                            OutlinedButton(onClick = { act { repo.supportGrantEnd(g.id) } }) { Text(stringResource(S.string.sa_end)) }
                        }
                        if (g.state == "requested") {
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                Button(onClick = {
                                    act { repo.supportGrantAnswer(g.id, true) }
                                }) { Text(stringResource(S.string.sa_allow)) }
                                OutlinedButton(onClick = {
                                    act { repo.supportGrantAnswer(g.id, false) }
                                }) { Text(stringResource(S.string.sa_deny)) }
                            }
                        }
                    }
                }
            }
        }
    }
}

private fun stateLabel(state: String): Int = when (state) {
    "requested" -> S.string.sa_st_requested
    "active" -> S.string.sa_st_active
    "denied" -> S.string.sa_st_denied
    "ended" -> S.string.sa_st_ended
    else -> S.string.sa_st_expired
}

@Composable
private fun stateTone(state: String) = when (state) {
    "requested" -> At.colors.warn
    "active" -> At.colors.danger
    else -> At.colors.neutral
}
