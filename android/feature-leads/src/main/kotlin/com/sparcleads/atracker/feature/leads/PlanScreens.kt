package com.sparcleads.atracker.feature.leads

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.BillingQuote
import com.sparcleads.atracker.core.model.BillingStatus
import com.sparcleads.atracker.core.model.CreditWallets
import com.sparcleads.atracker.core.model.Invoice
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
import com.sparcleads.atracker.core.ui.OptionTile
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.core.ui.TextButton
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlinx.coroutines.launch

// More → Plan and usage (§8.2 item 4, §8.5.2) and More → Support access (§8.4.6).

@Composable
fun PlanScreen(repo: LeadRepository, zone: ZoneId, webBase: String? = null, onBack: () -> Unit) {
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
            CreditsSection(repo, zone, webBase)
            BillingSection(repo, zone, webBase)
        }
    }
}

/** SMS and AI credit balances and buying a top-up pack (§8.5.6). A pack makes an invoice paid like any other. */
@Composable
private fun CreditsSection(repo: LeadRepository, zone: ZoneId, webBase: String?) {
    var credits by remember { mutableStateOf<CreditWallets?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    LaunchedEffect(Unit) { repo.creditsStatus().onSuccess { credits = it }.onFailure { credits = null } }
    val cs = credits ?: return
    val c = At.colors
    val bangla = Locale.getDefault().language == "bn"
    val fmt = remember { DateTimeFormatter.ofPattern("d MMM yyyy") }
    CapText(stringResource(S.string.credit_title))
    error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
    cs.wallets.forEach { w ->
        AtCard(Modifier.fillMaxWidth()) {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        stringResource(if (w.kind == "ai") S.string.credit_ai else S.string.credit_sms),
                        style = At.type.name,
                        color = c.text,
                        modifier = Modifier.weight(1f)
                    )
                    Text("%,d".format(w.balance), style = At.type.heading, color = if (w.balance <= 0) c.danger.fg else c.text)
                }
                if (w.reference > 0) LinearProgressIndicator(progress = { w.left() }, modifier = Modifier.fillMaxWidth())
                w.included?.takeIf { it > 0 }?.let {
                    Text(stringResource(S.string.credit_included, "%,d".format(it)), style = At.type.bodySmall, color = c.textMuted)
                }
                SupportText.instant(w.nextExpiry)?.let {
                    Text(
                        stringResource(S.string.credit_expires, it.atZone(zone).format(fmt)),
                        style = At.type.bodySmall,
                        color = c.textMuted
                    )
                }
            }
        }
    }
    if (cs.canManage && cs.packs.isNotEmpty()) {
        CapText(stringResource(S.string.credit_buy))
        cs.packs.forEach { p ->
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(p.name(bangla), style = At.type.label, color = c.text)
                    Text(
                        stringResource(if (p.kind == "ai") S.string.credit_pack_ai else S.string.credit_pack_sms, "%,d".format(p.credits)),
                        style = At.type.bodySmall,
                        color = c.textMuted
                    )
                }
                OutlinedButton(onClick = {
                    busy = true
                    error = null
                    scope.launch {
                        repo.creditTopupCheckout(p.key).onSuccess { inv ->
                            val url = inv.payUrl(webBase)
                            if (url != null) {
                                try {
                                    context.startActivity(
                                        Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    )
                                } catch (_: ActivityNotFoundException) {
                                    error = url
                                }
                            }
                        }.onFailure { error = it.message }
                        busy = false
                    }
                }, enabled = !busy) { Text("৳" + "%,.0f".format(p.price)) }
            }
        }
    }
}

/** Invoices, paying them on the web page, and buying or changing the plan (§8.5). */
@Composable
private fun BillingSection(repo: LeadRepository, zone: ZoneId, webBase: String?) {
    var billing by remember { mutableStateOf<BillingStatus?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var tick by remember { mutableIntStateOf(0) }
    LaunchedEffect(tick) { repo.billingStatus().onSuccess { billing = it }.onFailure { billing = null } }
    val b = billing ?: return
    val c = At.colors
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val fmt = remember { DateTimeFormatter.ofPattern("d MMM yyyy") }
    fun open(url: String) {
        try {
            context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (_: ActivityNotFoundException) {
            error = url
        }
    }
    CapText(stringResource(S.string.bill_title))
    error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
    b.subscription?.takeIf { b.status == "active" }?.let { sub ->
        val bangla = Locale.getDefault().language == "bn"
        AtCard(Modifier.fillMaxWidth()) {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(stringResource(S.string.bill_auto_renew), style = At.type.name, color = c.text)
                        Text(
                            stringResource(if (sub.autoRenew) S.string.bill_auto_renew_on else S.string.bill_auto_renew_off),
                            style = At.type.bodySmall,
                            color = c.textMuted
                        )
                    }
                    Switch(checked = sub.autoRenew, enabled = b.canManage, onCheckedChange = { on ->
                        scope.launch { repo.billingAutoRenew(on).onSuccess { tick++ }.onFailure { error = it.message } }
                    })
                }
                val next = sub.nextName(bangla)
                val at = SupportText.instant(sub.nextAt)
                if (next != null && at != null) {
                    Text(
                        stringResource(
                            S.string.bill_change_on,
                            next + " · " + stringResource(if (sub.nextPeriod == "yearly") S.string.bill_yearly else S.string.bill_monthly),
                            at.atZone(zone).format(fmt)
                        ),
                        style = At.type.body,
                        color = c.info.fg
                    )
                    if (b.canManage) {
                        TextButton(onClick = {
                            scope.launch { repo.billingPlanScheduleCancel().onSuccess { tick++ }.onFailure { error = it.message } }
                        }) { Text(stringResource(S.string.bill_change_cancel)) }
                    }
                }
            }
        }
    }
    b.openInvoices.forEach { i ->
        AtCard(Modifier.fillMaxWidth()) {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(i.number, style = At.type.name, color = c.text, modifier = Modifier.weight(1f))
                    Pill(stringResource(S.string.bill_due), c.warn)
                }
                Text(stringResource(S.string.bill_amount, "%,.0f".format(i.total)), style = At.type.body, color = c.text)
                SupportText.instant(i.dueAt)?.let {
                    Text(stringResource(S.string.bill_due_on, it.atZone(zone).format(fmt)), style = At.type.bodySmall, color = c.textMuted)
                }
                val url = i.payUrl(webBase)
                if (i.slipSent) Text(stringResource(S.string.bill_slip_sent), style = At.type.bodySmall, color = c.info.fg)
                if (url != null) {
                    Button(onClick = { open(url) }) { Text(stringResource(S.string.bill_pay)) }
                } else {
                    Text(stringResource(S.string.bill_no_web), style = At.type.bodySmall, color = c.textMuted)
                }
            }
        }
    }
    if (b.canManage && b.plans.isNotEmpty()) {
        Checkout(repo, b, zone, onMade = { inv ->
            tick++
            inv.payUrl(webBase)?.let { open(it) }
        }, onScheduled = { tick++ })
    } else if (!b.canManage) {
        Text(stringResource(S.string.plan_change_hint), style = At.type.bodySmall, color = c.textMuted)
    }
    val past = b.invoices.filter { it.status != "open" }
    if (past.isNotEmpty()) {
        CapText(stringResource(S.string.bill_history))
        past.forEach { i ->
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(i.number, style = At.type.label, color = c.text)
                    SupportText.instant(i.paidAt ?: i.createdAt)?.let {
                        Text(it.atZone(zone).format(fmt), style = At.type.bodySmall, color = c.textMuted)
                    }
                }
                i.pageUrl(webBase)?.let { url -> TextButton(onClick = { open(url) }) { Text(stringResource(S.string.bill_view)) } }
                Text("৳" + "%,.0f".format(i.total), style = At.type.label, color = c.text)
                Pill(
                    stringResource(if (i.status == "paid") S.string.bill_paid else S.string.bill_void),
                    if (i.status == "paid") c.ok else c.neutral,
                    modifier = Modifier.padding(start = 8.dp)
                )
            }
        }
    }
}

@Composable
private fun Checkout(repo: LeadRepository, b: BillingStatus, zone: ZoneId, onMade: (Invoice) -> Unit, onScheduled: () -> Unit) {
    val c = At.colors
    val bangla = Locale.getDefault().language == "bn"
    val scope = rememberCoroutineScope()
    var plan by remember { mutableStateOf(b.plans.first().key) }
    var period by remember { mutableStateOf("monthly") }
    var coupon by remember { mutableStateOf("") }
    var quote by remember { mutableStateOf<BillingQuote?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    val chosen = b.plans.firstOrNull { it.key == plan }
    val fmt = remember { DateTimeFormatter.ofPattern("d MMM yyyy") }
    LaunchedEffect(plan, period) {
        quote = null
        repo.billingQuote(plan, period, null).onSuccess { quote = it }
    }
    AtCard(Modifier.fillMaxWidth()) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(stringResource(S.string.bill_buy), style = At.type.name, color = c.text)
            b.plans.forEach { p ->
                val price = if (period == "yearly") p.yearly else p.monthly
                OptionTile(
                    p.name(bangla) + (price?.let { " · ৳" + "%,.0f".format(it) } ?: ""),
                    c.ok.fg,
                    selected = p.key == plan,
                    onClick = { plan = p.key }
                )
            }
            Segmented(
                listOf("monthly" to stringResource(S.string.bill_monthly), "yearly" to stringResource(S.string.bill_yearly)),
                selected = period,
                onSelect = { period = it }
            )
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(
                    coupon,
                    { coupon = it.uppercase().take(32) },
                    modifier = Modifier.weight(1f),
                    label = { Text(stringResource(S.string.bill_coupon)) },
                    singleLine = true
                )
                OutlinedButton(onClick = {
                    error = null
                    scope.launch { repo.billingQuote(plan, period, coupon).onSuccess { quote = it }.onFailure { error = it.message } }
                }, enabled = coupon.isNotBlank()) { Text(stringResource(S.string.bill_apply)) }
            }
            quote?.let { q ->
                q.coupon?.let { Text(it.code + " · " + it.text, style = At.type.bodySmall, color = c.ok.fg) }
                if (q.discount > 0) {
                    Text(stringResource(S.string.bill_discount, "%,.0f".format(q.discount)), style = At.type.bodySmall, color = c.textMuted)
                }
                if (q.vatAmount > 0) {
                    Text(
                        stringResource(S.string.bill_vat, "%,.0f".format(q.vatRate), "%,.0f".format(q.vatAmount)),
                        style = At.type.bodySmall,
                        color = c.textMuted
                    )
                }
                if (q.mode == "upgrade" && q.daysLeft != null) {
                    Text(stringResource(S.string.bill_upgrade_days, q.daysLeft.toString()), style = At.type.bodySmall, color = c.info.fg)
                }
                if (q.scheduled) {
                    SupportText.instant(q.effectiveAt)?.let {
                        Text(
                            stringResource(S.string.bill_starts_on, it.atZone(zone).format(fmt)),
                            style = At.type.bodySmall,
                            color = c.info.fg
                        )
                    }
                }
                Text(stringResource(S.string.bill_amount, "%,.0f".format(q.total)), style = At.type.heading, color = c.text)
            }
            error?.let { Text(it, style = At.type.bodySmall, color = c.danger.fg) }
            val price = if (period == "yearly") chosen?.yearly else chosen?.monthly
            Button(
                onClick = {
                    busy = true
                    error = null
                    scope.launch {
                        if (quote?.scheduled == true) {
                            repo.billingPlanSchedule(plan, period).onSuccess { onScheduled() }.onFailure { error = it.message }
                        } else {
                            repo.billingCheckout(plan, period, coupon).onSuccess(onMade).onFailure { error = it.message }
                        }
                        busy = false
                    }
                },
                enabled = !busy && price != null
            ) { Text(stringResource(if (quote?.scheduled == true) S.string.bill_schedule else S.string.bill_checkout)) }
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
    "voice_month" -> stringResource(S.string.plan_m_voice)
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
