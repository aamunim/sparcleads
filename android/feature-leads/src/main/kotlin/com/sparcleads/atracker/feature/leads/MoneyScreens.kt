package com.sparcleads.atracker.feature.leads

import android.content.Intent
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.CollectionGroup
import com.sparcleads.atracker.core.model.CollectionReport
import com.sparcleads.atracker.core.model.LeadPaymentLinks
import com.sparcleads.atracker.core.model.PaymentLink
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.launch

private fun linkStatusText(s: String) = when (s) {
    "paid" -> S.string.plink_paid
    "expired" -> S.string.plink_expired
    "cancelled" -> S.string.plink_cancelled
    "review" -> S.string.plink_review
    else -> S.string.plink_open
}

// ---------------------------------------------------------------- the lead page: 🔗 Payment links (§3.18)

/** Shown only once online payment is set up; a link's message goes out through the share sheet. */
@Composable
internal fun PaymentLinksCard(
    repo: LeadRepository,
    leadId: String,
    refreshKey: Any?,
    zone: ZoneId,
    payBase: String?,
    onChanged: () -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var data by remember { mutableStateOf<LeadPaymentLinks?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(leadId, refreshKey, reload) { repo.paymentLinks(leadId).onSuccess { data = it } }
    val d = data ?: return
    if (!d.online || payBase == null) return
    val c = At.colors
    val chooser = stringResource(S.string.plink_share)
    fun share(k: PaymentLink) {
        val text = context.getString(S.string.plink_message, k.head, taka(k.amount), payBase + k.token)
        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
        runCatching { context.startActivity(Intent.createChooser(send, chooser).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
    }
    AtCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(AtIcons.Link, null, Modifier.size(20.dp), tint = c.textMuted)
            Text(stringResource(S.string.plink_title, d.gateway.orEmpty()), style = At.type.name, modifier = Modifier.weight(1f))
            if (d.canCreate) {
                AtButton(stringResource(S.string.plink_new), {
                    busy = true
                    error = null
                    scope.launch {
                        repo.createPaymentLink(leadId, null).onSuccess {
                            share(it)
                            reload++
                            onChanged()
                        }.onFailure { error = it.message }
                        busy = false
                    }
                }, kind = ButtonKind.Outline, enabled = !busy, compact = true)
            }
        }
        error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
        d.rows.forEach { k ->
            ListLine(
                title = k.head + " · " + taka(k.amount),
                sub = listOfNotNull(
                    stringResource(linkStatusText(k.status)),
                    k.receiptNo,
                    if (k.status == "open") LeadTime.dayTime(k.expiresAt, zone)?.let { stringResource(S.string.plink_until, it) } else null,
                    k.createdBy
                ).joinToString(" · "),
                onClick = if (k.status == "open") ({ share(k) }) else null
            ) {
                when (k.status) {
                    "paid" -> Pill(stringResource(S.string.plink_paid), c.ok)
                    "review" -> Pill(stringResource(S.string.plink_review), c.warn)
                    "open" -> if (d.canCreate) {
                        IconAction(AtIcons.Ban, stringResource(S.string.plink_cancel), {
                            scope.launch { repo.cancelPaymentLink(k.id).onSuccess { reload++ }.onFailure { error = it.message } }
                        })
                    }
                }
            }
        }
    }
}

// ---------------------------------------------------------------- 💵 Collection (§3.10 8.7)

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun CollectionScreen(repo: LeadRepository, zone: ZoneId, onOpen: (String) -> Unit, onBack: () -> Unit) {
    var range by rememberSaveable { mutableStateOf("today") }
    var data by remember { mutableStateOf<CollectionReport?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var exporting by remember { mutableStateOf(false) }
    var exportNote by remember { mutableStateOf<String?>(null) }
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    BackHandler(onBack = onBack)
    val today = LocalDate.now(zone)
    val (from, to) = when (range) {
        "week" -> today.minusDays(6) to today
        "month" -> today.withDayOfMonth(1) to today
        "last_month" -> today.minusMonths(1).withDayOfMonth(1) to today.withDayOfMonth(1).minusDays(1)
        else -> today to today
    }
    LaunchedEffect(from, to) {
        data = null
        error = null
        repo.collectionReport(from.toString(), to.toString()).onSuccess { data = it }.onFailure { error = it.message }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.coll_title), onBack = onBack) {
            // every payment of the range as a table (D261)
            if ((data?.let { it.payments + it.refunds + it.voided } ?: 0) > 0) {
                IconAction(AtIcons.Download, stringResource(S.string.coll_export), onClick = { exporting = true })
            }
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(
                    "today" to S.string.coll_today,
                    "week" to S.string.coll_week,
                    "month" to S.string.coll_month,
                    "last_month" to S.string.coll_last_month
                ).forEach { (k, t) -> FilterPill(stringResource(t), selected = range == k, onClick = { range = k }) }
            }
            Text(stringResource(S.string.coll_hint), style = At.type.bodySmall, color = c.textMuted)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            exportNote?.let { Banner(it, c.warn, icon = AtIcons.Info) }
            val d = data
            if (d == null) {
                if (error == null) {
                    Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                }
                return@Column
            }
            AtCard {
                CapText(stringResource(S.string.coll_net))
                Text(taka(d.net), style = At.type.title)
                Text(
                    stringResource(S.string.coll_summary, taka(d.received), d.payments, taka(d.refunded), d.refunds),
                    style = At.type.bodySmall,
                    color = c.textMuted
                )
                if (d.voided > 0) {
                    Text(
                        stringResource(S.string.coll_voided, d.voided, taka(d.voidedAmount)),
                        style = At.type.bodySmall,
                        color = c.textMuted
                    )
                }
            }
            Groups(stringResource(S.string.coll_by_method), d.byMethod) { it.method.orEmpty() }
            Groups(stringResource(S.string.coll_by_person), d.byPerson) {
                if (it.name == "Online") stringResource(S.string.coll_online) else it.name.orEmpty()
            }
            Groups(stringResource(S.string.coll_by_course), d.byCourse) { localName(it.name.orEmpty(), it.nameBn) }
            if (d.byDay.size > 1) Groups(stringResource(S.string.coll_by_day), d.byDay) { it.day.orEmpty() }
            if (d.latest.isNotEmpty()) {
                CapText(stringResource(S.string.coll_latest))
                RowGroup(
                    rows = d.latest.map<com.sparcleads.atracker.core.model.CollectionLine, @Composable () -> Unit> { x ->
                        {
                            ListLine(
                                title = x.lead,
                                sub = listOfNotNull(x.receiptNo, x.method, LeadTime.dayTime(x.paidAt, zone)).joinToString(" · "),
                                onClick = { onOpen(x.leadId) }
                            ) {
                                if (x.voided) Pill(stringResource(S.string.doc_void), c.danger)
                                Text(
                                    (if (x.kind == "refund") "−" else "") + taka(x.amount),
                                    style = At.type.name,
                                    color = if (x.kind == "refund") c.danger.fg else c.text
                                )
                            }
                        }
                    }
                )
            }
            if (d.payments == 0 && d.refunds == 0) Text(stringResource(S.string.coll_none), style = At.type.bodySmall, color = c.textMuted)
        }
    }
    if (exporting) {
        val header = listOf(
            S.string.coll_h_when, S.string.coll_h_receipt, S.string.coll_h_lead, S.string.coll_h_phone, S.string.coll_h_kind,
            S.string.coll_h_amount, S.string.coll_h_method, S.string.coll_h_txn, S.string.coll_h_college, S.string.coll_h_course,
            S.string.coll_h_by, S.string.coll_h_void, S.string.coll_h_note
        ).map { stringResource(it) }
        val title = stringResource(S.string.coll_export_title, from.toString(), to.toString())
        val tooMany = stringResource(S.string.coll_export_more)
        val bn = java.util.Locale.getDefault().language == "bn"
        ExportDialog(onDismiss = { exporting = false }) { fmt ->
            exporting = false
            scope.launch {
                repo.collectionPayments(from.toString(), to.toString()).onSuccess { t ->
                    exportNote = if (t.more) tooMany else null
                    val own = t.columns.map { (en, b) -> if (bn) b.ifBlank { en } else en }
                    ReportExport.share(context, ReportTable(title, "", header + own, t.rows), "payments-$from-$to", fmt)
                }.onFailure { error = it.message }
            }
        }
    }
}

@Composable
private fun Groups(title: String, rows: List<CollectionGroup>, label: @Composable (CollectionGroup) -> String) {
    if (rows.isEmpty()) return
    CapText(title)
    RowGroup(
        rows = rows.map<CollectionGroup, @Composable () -> Unit> { g ->
            {
                ListLine(title = label(g), sub = stringResource(S.string.coll_count, g.count)) {
                    Text(taka(g.net), style = At.type.name)
                }
            }
        }
    )
}
