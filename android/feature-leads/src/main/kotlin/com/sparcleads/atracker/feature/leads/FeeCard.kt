package com.sparcleads.atracker.feature.leads

import android.content.Context
import android.content.Intent
import android.widget.Toast
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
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
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ConcessionOption
import com.sparcleads.atracker.core.model.CustomFields
import com.sparcleads.atracker.core.model.FeeDiscount
import com.sparcleads.atracker.core.model.FeePayment
import com.sparcleads.atracker.core.model.FeeRefundInfo
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.model.FormRules
import com.sparcleads.atracker.core.model.LeadFee
import com.sparcleads.atracker.core.model.Negotiation
import com.sparcleads.atracker.core.model.NegotiationEvent
import com.sparcleads.atracker.core.model.OnlineBack
import com.sparcleads.atracker.core.model.OnlineRefund
import com.sparcleads.atracker.core.model.Receipt
import com.sparcleads.atracker.core.model.latinDigits
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.core.ui.TextButton
import java.text.NumberFormat
import java.time.Instant
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.util.Locale
import kotlin.math.roundToLong
import kotlinx.coroutines.launch
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** "৳12,500" (whole taka; paisa only when there are some). */
internal fun taka(v: Double): String {
    val f = NumberFormat.getNumberInstance(Locale.US).apply {
        maximumFractionDigits = if (v % 1.0 == 0.0) 0 else 2
        minimumFractionDigits = 0
    }
    return "৳" + f.format(v)
}

private fun parseTaka(s: String): Double? = s.latinDigits().replace(",", "").replace("৳", "").trim().toDoubleOrNull()

/**
 * The "💰 Fee & discount" card (§3.9 7.3) with the payments of the form / admission fee below it
 * (§3.10 8.3). Admission-time money only (Product boundary): no installments.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun FeeCard(vm: LeadPageViewModel, state: LeadPageState, zone: ZoneId, verifyBase: String? = null) {
    val f = state.fee ?: return
    val lead = state.detail?.lead ?: return
    if (lead.deletedAt != null || !f.enabled) return
    val c = At.colors
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var tab by rememberSaveable { mutableIntStateOf(0) }
    var sheet by remember { mutableStateOf<String?>(null) }
    var cancelling by remember { mutableStateOf<FeeDiscount?>(null) }
    var voiding by remember { mutableStateOf<FeePayment?>(null) }
    var sharing by remember { mutableStateOf<FeePayment?>(null) }
    var college by remember { mutableStateOf<FeePayment?>(null) }
    var answer by remember { mutableStateOf<String?>(null) }
    var back by remember { mutableStateOf<FeeRefundInfo?>(null) }
    var checking by remember { mutableStateOf<OnlineRefund?>(null) }
    LaunchedEffect(f) { if (f.canVoid && f.payments.isNotEmpty()) vm.repository.feeRefundInfo(lead.id).onSuccess { back = it } }
    val open = f.stageKind == "open"
    val admitted = f.stageKind == "won"
    val busy = state.busy
    val n = f.negotiations.getOrNull(tab.coerceAtMost((f.negotiations.size - 1).coerceAtLeast(0)))

    AtCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(AtIcons.Banknote, null, Modifier.size(20.dp), tint = c.textMuted)
            Text(stringResource(S.string.fee_title), style = At.type.name, modifier = Modifier.weight(1f))
            n?.let {
                Pill(
                    stringResource(if (it.locked) S.string.fee_status_final else S.string.fee_status_negotiating),
                    if (it.locked) c.ok else c.info
                )
            }
        }
        if (!f.canUse) {
            Text(stringResource(S.string.fee_off_for_you), style = At.type.bodySmall, color = c.textMuted)
            return@AtCard
        }
        if (n == null) {
            when {
                !open -> Text(stringResource(S.string.fee_closed), style = At.type.bodySmall, color = c.textMuted)
                f.courses.isEmpty() -> Text(stringResource(S.string.fee_no_lists), style = At.type.bodySmall, color = c.textMuted)
                f.canEdit -> {
                    Text(stringResource(S.string.fee_start_hint), style = At.type.bodySmall, color = c.textMuted)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        f.courses.forEach { course ->
                            FilterPill(
                                localName(course.name, course.nameBn) + " · " + taka(course.total),
                                selected = false,
                                onClick = { if (!busy) vm.startNegotiation(course.id) }
                            )
                        }
                    }
                }
                else -> Text(stringResource(S.string.fee_none_yet), style = At.type.bodySmall, color = c.textMuted)
            }
            return@AtCard
        }
        if (f.negotiations.size > 1) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                f.negotiations.forEachIndexed { i, x ->
                    FilterPill(localName(x.course, x.courseBn), selected = x.id == n.id, onClick = { tab = i })
                }
            }
        } else {
            Text(localName(n.course, n.courseBn), style = At.type.bodySmall, color = c.textMuted)
        }
        n.numbers.items.forEach { item -> MoneyLine(item.name, taka(item.amount)) }
        MoneyLine(stringResource(S.string.fee_full), taka(n.numbers.full), bold = true)
        n.discounts.forEach { d ->
            DiscountLine(d, zone, onLongPress = if (d.canCancel && f.canEdit) ({ cancelling = d }) else null)
        }
        MoneyLine(
            stringResource(if (n.locked) S.string.fee_final_admitted else S.string.fee_to_pay),
            taka(n.numbers.final),
            bold = true,
            color = c.primary
        )
        if (n.events.isNotEmpty()) {
            CapText(stringResource(S.string.fee_what_was_said))
            n.events.forEach { e -> Text(eventLine(e, zone), style = At.type.bodySmall, color = c.textMuted) }
        }
        if (!n.locked && open && f.canEdit) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                AtButton(
                    stringResource(S.string.fee_said_button),
                    { sheet = "said" },
                    Modifier.weight(1f),
                    kind = ButtonKind.Outline,
                    icon = AtIcons.MessageSquare,
                    enabled = !busy,
                    compact = true
                )
                AtButton(
                    stringResource(S.string.fee_discount_button),
                    { sheet = "discount" },
                    Modifier.weight(1f),
                    kind = ButtonKind.Tonal,
                    enabled = !busy,
                    compact = true
                )
            }
        }
        if (n.locked && admitted && f.canChangeFinal) {
            if (n.listChanged) {
                com.sparcleads.atracker.core.ui.Banner(
                    stringResource(S.string.fee_list_changed),
                    c.warn,
                    icon = AtIcons.Info,
                    action = stringResource(S.string.fee_apply_list),
                    onAction = { sheet = "apply" }
                )
            }
            AtButton(
                stringResource(S.string.fee_change_button),
                { sheet = "final" },
                Modifier.fillMaxWidth(),
                kind = ButtonKind.Outline,
                icon = AtIcons.Pencil,
                enabled = !busy,
                compact = true
            )
        }

        // payments of the form / admission fee
        CapText(stringResource(S.string.fee_payments))
        val due = (n.numbers.final - n.paid).coerceAtLeast(0.0)
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(stringResource(S.string.fee_paid_x, taka(n.paid)), style = At.type.body, modifier = Modifier.weight(1f))
            Text(
                stringResource(S.string.fee_due_x, taka(due)),
                style = At.type.body,
                color = if (due > 0) c.warn.fg else c.ok.fg
            )
        }
        if (n.numbers.final > 0) {
            LinearProgressIndicator(
                progress = { (n.paid / n.numbers.final).toFloat().coerceIn(0f, 1f) },
                modifier = Modifier.fillMaxWidth(),
                color = c.primary,
                trackColor = c.surfaceMuted
            )
        }
        if (f.canTake && due > 0 && (open || admitted)) {
            AtButton(
                stringResource(S.string.fee_take_payment),
                { sheet = "pay" },
                Modifier.fillMaxWidth(),
                icon = AtIcons.Plus,
                enabled = !busy,
                compact = true
            )
        }
        back?.last?.takeIf { it.status != "done" }?.let { r -> OnlineRefundState(r) { checking = r } }
        if (!open && !admitted && f.paid > 0 && f.canVoid && back?.last?.open != true) {
            AtButton(
                stringResource(S.string.fee_refund_button),
                { sheet = "refund" },
                Modifier.fillMaxWidth(),
                kind = ButtonKind.Outline,
                icon = AtIcons.Undo2,
                enabled = !busy,
                compact = true
            )
        } else if (!open && !admitted && f.payments.isNotEmpty() && f.paid <= 0) {
            Text(stringResource(S.string.fee_nothing_to_return), style = At.type.bodySmall, color = c.textMuted)
        }
        f.payments.forEach { p ->
            PaymentLine(
                p,
                zone,
                values = paymentValueLines(state.recordDefs("payment"), state.paymentValues[p.id]),
                canVoid = f.canVoid && p.voidedAt == null && !busy,
                canCollege = (f.canTake || f.canVoid) && p.voidedAt == null && p.kind == "payment" && f.collegeReceipt != "hide" && !busy,
                onShare = { sharing = p },
                onVoid = { voiding = p },
                onCollege = { college = p }
            )
        }
    }

    when (sheet) {
        "said" -> SaidSheet(lead.id, busy, state.error, onSave = { kind, amount, note ->
            vm.negotiationEvent(n!!.id, kind, amount, note) { sheet = null }
        }, onDismiss = { sheet = null })
        "discount" -> {
            var concessions by remember { mutableStateOf<List<ConcessionOption>>(emptyList()) }
            LaunchedEffect(n!!.id) { vm.repository.concessionsFor(n.id).onSuccess { concessions = it } }
            DiscountSheet(lead.id, f, n, concessions, busy, state.error, onSave = { row ->
                vm.requestDiscount(n.id, row) { r ->
                    sheet = null
                    answer = if (r.approvalRequestId != null) "approval" else r.status
                }
            }, onConcession = { typeId, note ->
                vm.requestConcession(n.id, typeId, note) { r ->
                    sheet = null
                    answer = if (r.approvalRequestId != null) "approval" else r.status
                }
            }, onDismiss = { sheet = null })
        }
        "pay" -> PaymentSheet(
            lead.id,
            f,
            (n!!.numbers.final - n.paid).coerceAtLeast(
                0.0
            ),
            busy,
            state.error,
            state.rules("payment"),
            state.recordDefs("payment"),
            onSave = { row ->
                vm.takePayment(row) { r ->
                    sheet = null
                    answer = "paid:" + r.receiptNo.orEmpty()
                }
            },
            onDismiss = { sheet = null }
        )
        "refund" -> RefundSheet(lead.id, f, back?.online.orEmpty(), busy, state.error, onSave = { row ->
            vm.refund(row) { r ->
                sheet = null
                answer = when {
                    r.pendingApproval -> "approval"
                    r.sending -> "sending"
                    else -> "refunded:" + r.receiptNo.orEmpty()
                }
            }
        }, onDismiss = { sheet = null })
        "final" -> FinalFeeSheet(lead.id, n!!, busy, state.error, onSave = { final, reason ->
            vm.setFinalFee(final, reason) { sheet = null }
        }, onDismiss = { sheet = null })
        "apply" -> AlertDialog(
            onDismissRequest = { sheet = null },
            title = { Text(stringResource(S.string.fee_apply_list)) },
            text = { Text(stringResource(S.string.fee_apply_list_ask)) },
            confirmButton = {
                TextButton(onClick = { vm.applyCourseFeeList { sheet = null } }, enabled = !busy) {
                    Text(stringResource(S.string.fee_apply_list))
                }
            },
            dismissButton = { TextButton(onClick = { sheet = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
    cancelling?.let { d ->
        AlertDialog(
            onDismissRequest = { cancelling = null },
            title = { Text(stringResource(S.string.fee_take_back_ask)) },
            text = { Text(taka(d.amount) + " · " + (d.feeName ?: stringResource(S.string.fee_whole))) },
            confirmButton = {
                TextButton(onClick = {
                    cancelling = null
                    vm.cancelDiscount(d.id)
                }) { Text(stringResource(S.string.fee_take_back)) }
            },
            dismissButton = { TextButton(onClick = { cancelling = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
    voiding?.let { p ->
        ReasonSheet(
            title = stringResource(S.string.fee_void_title, p.receiptNo),
            hint = stringResource(S.string.fee_void_hint),
            note = stringResource(S.string.fee_void_note),
            button = stringResource(S.string.fee_void_button),
            busy = busy,
            error = state.error,
            onSave = { reason -> vm.voidPayment(p.id, reason) { voiding = null } },
            onDismiss = { voiding = null }
        )
    }
    college?.let { p ->
        CollegeNoSheet(p, f.collegeReceipt == "required", busy, state.error, onSave = { no ->
            vm.collegeReceipt(p.id, no) { college = null }
        }, onDismiss = { college = null })
    }
    sharing?.let { p ->
        val chooser = stringResource(S.string.doc_share)
        AlertDialog(
            onDismissRequest = { sharing = null },
            title = { Text(stringResource(S.string.doc_share_receipt, p.receiptNo)) },
            confirmButton = {
                TextButton(onClick = {
                    sharing = null
                    scope.launch {
                        vm.repository.issueDocument(
                            if (p.kind ==
                                "refund"
                            ) {
                                "refund_receipt"
                            } else {
                                "receipt"
                            },
                            state.detail?.lead?.id.orEmpty(),
                            p.id
                        )
                            .mapCatching { d -> DocumentPdf.share(context, DocumentPdf.write(context, d, verifyBase), chooser) }
                    }
                }) { Text(stringResource(S.string.doc_as_pdf)) }
            },
            dismissButton = {
                TextButton(onClick = {
                    sharing = null
                    scope.launch {
                        vm.receipt(p.id).onSuccess { r -> shareReceipt(context, receiptText(context, r, zone)) }
                    }
                }) { Text(stringResource(S.string.doc_as_text)) }
            }
        )
    }
    checking?.let { r ->
        OnlineRefundCheck(r, onDismiss = { checking = null }) { went ->
            checking = null
            scope.launch {
                vm.repository.feeRefundResolve(r.id, went)
                    .onSuccess { vm.refresh() }
                    .onFailure { e -> Toast.makeText(context, e.message, Toast.LENGTH_LONG).show() }
            }
        }
    }
    answer?.let { a ->
        AlertDialog(
            onDismissRequest = { answer = null },
            text = {
                Text(
                    when {
                        a == "approved" -> stringResource(S.string.fee_discount_given)
                        a == "approval" -> stringResource(S.string.appr_sent)
                        a == "sending" -> stringResource(S.string.fref_sent)
                        a == "pending" -> stringResource(S.string.fee_discount_asked)
                        a.startsWith("paid:") -> stringResource(S.string.fee_paid_done, a.removePrefix("paid:"))
                        else -> stringResource(S.string.fee_refund_done, a.removePrefix("refunded:"))
                    }
                )
            },
            confirmButton = { TextButton(onClick = { answer = null }) { Text(stringResource(S.string.common_ok)) } }
        )
    }
}

@Composable
private fun MoneyLine(label: String, value: String, bold: Boolean = false, color: androidx.compose.ui.graphics.Color = At.colors.text) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label, style = if (bold) At.type.name else At.type.bodySmall, color = color, modifier = Modifier.weight(1f))
        Text(value, style = if (bold) At.type.name else At.type.bodySmall, color = color)
    }
}

@Composable
private fun DiscountLine(d: FeeDiscount, zone: ZoneId, onLongPress: (() -> Unit)?) {
    val c = At.colors
    val (label, tone) = when (d.status) {
        "approved" -> stringResource(S.string.fee_d_approved, d.decidedBy ?: d.requestedBy ?: "—") to c.ok
        "pending" -> stringResource(S.string.fee_d_waiting) to c.warn
        "rejected" -> stringResource(S.string.fee_d_answered, d.decidedBy ?: "—") to c.danger
        "expired" -> stringResource(S.string.fee_d_expired) to c.neutral
        else -> stringResource(S.string.fee_d_taken_back) to c.neutral
    }
    val live = d.status == "approved" || d.status == "pending"
    Column(
        Modifier.fillMaxWidth().let { if (onLongPress != null) it.longPress(onLongPress) else it }
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(
                stringResource(S.string.fee_discount_on, d.feeName ?: stringResource(S.string.fee_whole)),
                style = At.type.bodySmall,
                modifier = Modifier.weight(1f),
                textDecoration = if (live) null else TextDecoration.LineThrough
            )
            Text(
                "− " + taka(d.amount),
                style = At.type.bodySmall,
                color = if (live) c.ok.fg else c.textFaint,
                textDecoration = if (live) null else TextDecoration.LineThrough
            )
        }
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            Pill(label, tone, bold = false)
            val sub = listOfNotNull(
                d.reason,
                d.decisionNote?.let { "“$it”" },
                d.expiresAt?.takeIf {
                    d.status == "approved"
                }?.let { stringResource(S.string.fee_d_until, LeadTime.day(it, zone).orEmpty()) }
            ).joinToString(" · ")
            if (sub.isNotEmpty()) Text(sub, style = At.type.caption, color = c.textMuted)
        }
    }
}

/** Long press to take a discount back. */
@OptIn(ExperimentalFoundationApi::class)
private fun Modifier.longPress(onLongPress: () -> Unit): Modifier = combinedClickable(onClick = {}, onLongClick = onLongPress)

@Composable
private fun eventLine(e: NegotiationEvent, zone: ZoneId): String {
    val amount = e.amount?.let { taka(it) }.orEmpty()
    val head = when (e.kind) {
        "quoted" -> stringResource(S.string.fee_e_quoted, amount)
        "lead_asked" -> stringResource(S.string.fee_e_asked, amount)
        "offer" -> stringResource(S.string.fee_e_offer, amount)
        else -> "📝"
    }
    return listOfNotNull(head, e.note?.let { "“$it”" }, e.by, LeadTime.day(e.at, zone)).joinToString(" · ")
}

@Composable
private fun PaymentLine(
    p: FeePayment,
    zone: ZoneId,
    values: List<String> = emptyList(),
    canVoid: Boolean,
    canCollege: Boolean,
    onShare: () -> Unit,
    onVoid: () -> Unit,
    onCollege: () -> Unit
) {
    val c = At.colors
    val void = p.voidedAt != null
    AtCard(color = c.surfaceMuted, border = null) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(
                    (if (p.kind == "refund") "↩ " else "🧾 ") + p.receiptNo + " · " + taka(p.amount),
                    style = At.type.name,
                    textDecoration = if (void) TextDecoration.LineThrough else null
                )
                Text(
                    listOfNotNull(
                        p.method,
                        p.txnId,
                        LeadTime.day(p.paidAt, zone),
                        p.receivedBy,
                        p.collegeReceiptNo?.let { stringResource(S.string.fee_college_no_x, it) }
                    ).joinToString(" · "),
                    style = At.type.caption,
                    color = c.textMuted
                )
                values.forEach { Text(it, style = At.type.caption, color = c.textBody) }
                if (void) {
                    Text(
                        stringResource(S.string.fee_void_line, p.voidReason.orEmpty(), p.voidedBy ?: "—"),
                        style = At.type.caption,
                        color = c.danger.fg
                    )
                }
            }
            IconAction(AtIcons.Share2, stringResource(S.string.fee_share), onShare)
            if (canCollege) IconAction(AtIcons.FileText, stringResource(S.string.fee_college_no), onCollege)
            if (canVoid) IconAction(AtIcons.Ban, stringResource(S.string.fee_void_button), onVoid, tint = c.danger.fg)
        }
    }
}

/** "💬 What was said": quoted / lead asked / we offered / note. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SaidSheet(leadId: String, busy: Boolean, error: String?, onSave: (String, Double?, String?) -> Unit, onDismiss: () -> Unit) {
    var kind by remember { mutableStateOf("quoted") }
    var amount by remember { mutableStateOf("") }
    var note by remember { mutableStateOf("") }
    val value = parseTaka(amount)
    val ok = if (kind == "note") note.isNotBlank() else value != null
    AtSheet(
        title = stringResource(S.string.fee_said_button),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy && ok, onClick = {
                onSave(kind, if (kind == "note") null else value, note.trim().ifEmpty { null })
            }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf(
                "quoted" to stringResource(S.string.fee_k_quoted),
                "lead_asked" to stringResource(S.string.fee_k_asked),
                "offer" to stringResource(S.string.fee_k_offer),
                "note" to stringResource(S.string.fee_k_note)
            ).forEach { (k, label) -> FilterPill(label, selected = kind == k, onClick = { kind = k }) }
        }
        if (kind != "note") TakaField(amount, { amount = it }, stringResource(S.string.fee_amount))
        OutlinedTextField(
            value = note,
            onValueChange = { note = it.take(500) },
            label = { Text(stringResource(if (kind == "note") S.string.fee_note else S.string.move_note_optional)) },
            placeholder = { Text(stringResource(S.string.fee_said_note_hint)) },
            modifier = Modifier.fillMaxWidth()
        )
        VoiceNoteButton(leadId, "fee")
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}

@Composable
private fun TakaField(value: String, onChange: (String) -> Unit, label: String) {
    OutlinedTextField(
        value = value,
        onValueChange = { v -> onChange(v.latinDigits().filter { it.isDigit() || it == '.' }.take(10)) },
        label = { Text(label) },
        singleLine = true,
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
        modifier = Modifier.fillMaxWidth()
    )
}

/** "％ Discount": on the whole fee or one item, taka or %, a reason; the live line says whether it waits. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun DiscountSheet(
    leadId: String,
    f: LeadFee,
    n: Negotiation,
    concessions: List<ConcessionOption>,
    busy: Boolean,
    error: String?,
    onSave: (kotlinx.serialization.json.JsonObject) -> Unit,
    onConcession: (String, String?) -> Unit,
    onDismiss: () -> Unit
) {
    var picked by remember { mutableStateOf<String?>(null) }
    var on by remember { mutableStateOf<String?>(null) }
    var kind by remember { mutableStateOf("amount") }
    var value by remember { mutableStateOf("") }
    var reason by remember { mutableStateOf<String?>(null) }
    var note by remember { mutableStateOf("") }
    val base = n.numbers.items.firstOrNull { it.id == on }?.amount ?: n.numbers.full
    val v = parseTaka(value)
    val amount = v?.let { if (kind == "percent") (base * it / 100).roundToLong().toDouble() else it }
    val active = n.discounts.filter { it.status == "approved" || it.status == "pending" }.sumOf { it.amount }
    val after = if (amount != null && n.numbers.full > 0) (active + amount) * 100 / n.numbers.full else null
    val within = after != null && f.limit >= after
    val reasonOk = reason != null || !f.reasonRequired
    AtSheet(
        title = stringResource(S.string.fee_discount_button),
        subtitle = localName(n.course, n.courseBn),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            if (picked != null) {
                Button(enabled = !busy, onClick = { onConcession(picked!!, note.trim().ifEmpty { null }) }) {
                    Text(stringResource(S.string.conc_give))
                }
            } else {
                Button(enabled = !busy && amount != null && amount > 0 && reasonOk, onClick = {
                    onSave(
                        buildJsonObject {
                            put("fee_id", on)
                            put("kind", kind)
                            put("value", v)
                            put("reason", reason)
                            put("note", note.trim().ifEmpty { null })
                        }
                    )
                }) { Text(stringResource(if (within) S.string.fee_give_discount else S.string.fee_ask_approval)) }
            }
        }
    ) {
        ConcessionChoices(concessions, picked) { picked = it }
        if (picked != null) {
            OutlinedTextField(
                value = note,
                onValueChange = { note = it.take(500) },
                label = { Text(stringResource(S.string.move_note_optional)) },
                modifier = Modifier.fillMaxWidth()
            )
            VoiceNoteButton(leadId, "discount")
            error?.let { Text(it, color = At.colors.danger.fg) }
            return@AtSheet
        }
        if (concessions.isNotEmpty()) CapText(stringResource(S.string.conc_or_manual))
        CapText(stringResource(S.string.fee_discount_on_label))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            FilterPill(stringResource(S.string.fee_whole) + " · " + taka(n.numbers.full), selected = on == null, onClick = { on = null })
            n.numbers.items.forEach { item ->
                FilterPill(item.name + " · " + taka(item.amount), selected = on == item.id, onClick = { on = item.id })
            }
        }
        Segmented(
            listOf("amount" to stringResource(S.string.fee_in_taka), "percent" to stringResource(S.string.fee_in_percent)),
            selected = kind,
            onSelect = { kind = it }
        )
        TakaField(value, { value = it }, stringResource(if (kind == "percent") S.string.fee_percent else S.string.fee_amount))
        if (f.reasons.isNotEmpty()) {
            CapText(stringResource(if (f.reasonRequired) S.string.fee_reason_req else S.string.fee_reason))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                f.reasons.forEach { r -> FilterPill(r, selected = reason == r, onClick = { reason = if (reason == r) null else r }) }
            }
        }
        OutlinedTextField(
            value = note,
            onValueChange = { note = it.take(500) },
            label = { Text(stringResource(S.string.move_note_optional)) },
            modifier = Modifier.fillMaxWidth()
        )
        if (amount != null && amount > 0) {
            Text(
                if (within) {
                    stringResource(S.string.fee_within_limit)
                } else {
                    stringResource(S.string.fee_needs_approval, f.limit.roundToLong().toInt())
                },
                style = At.type.bodySmall,
                color = if (within) At.colors.ok.fg else At.colors.warn.fg
            )
        }
        VoiceNoteButton(leadId, "discount")
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}

/** "💵 Take payment" (§3.10 8.3). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun PaymentSheet(
    leadId: String,
    f: LeadFee,
    due: Double,
    busy: Boolean,
    error: String?,
    rules: FormRules,
    fields: List<FieldDef>,
    onSave: (kotlinx.serialization.json.JsonObject) -> Unit,
    onDismiss: () -> Unit
) {
    var amount by remember { mutableStateOf("") }
    var method by remember { mutableStateOf<String?>(null) }
    // own payment fields (D258), with their sections and conditions (D259)
    var raw by remember { mutableStateOf<Map<String, String>>(emptyMap()) }
    val picked = mapOf("method" to listOfNotNull(method))
    val shownFields = rules.visible(fields, raw, picked)
    val fieldProblems = shownFields.mapNotNull { f -> CustomFields.problem(f, raw[f.key])?.let { f.key to it } }.toMap()
    var txn by remember { mutableStateOf("") }
    var college by remember { mutableStateOf("") }
    var daysBack by remember { mutableIntStateOf(0) }
    var note by remember { mutableStateOf("") }
    val v = parseTaka(amount)
    val needsTxn = f.methods.firstOrNull { it.name == method }?.txn == true
    val problem = when {
        v == null || v <= 0 -> stringResource(S.string.fee_err_amount)
        v > due -> stringResource(S.string.fee_err_more_than_due, taka(due))
        method == null -> stringResource(S.string.fee_err_method)
        needsTxn && txn.isBlank() -> stringResource(S.string.fee_err_txn, method!!)
        f.collegeReceipt == "required" && college.isBlank() -> stringResource(S.string.fee_err_college)
        rules.required("note") && note.isBlank() -> stringResource(S.string.rec_err_note)
        fieldProblems.isNotEmpty() -> stringResource(S.string.rf_err_fields)
        else -> null
    }
    AtSheet(
        title = stringResource(S.string.fee_take_payment),
        subtitle = stringResource(S.string.fee_due_x, taka(due)),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy && problem == null, onClick = {
                onSave(
                    buildJsonObject {
                        put("amount", v)
                        put("method", method)
                        put("txn_id", txn.trim().ifEmpty { null })
                        put("college_receipt_no", college.trim().ifEmpty { null })
                        put("note", note.trim().ifEmpty { null })
                        if (daysBack > 0) put("paid_at", Instant.now().minus(daysBack.toLong(), ChronoUnit.DAYS).toString())
                        if (rules.apply(fields).isNotEmpty()) {
                            put("custom", rules.recordValues(fields, raw, kotlinx.serialization.json.JsonObject(emptyMap()), picked))
                        }
                    }
                )
            }) { Text(stringResource(S.string.fee_save_payment)) }
        }
    ) {
        TakaField(amount, { amount = it }, stringResource(S.string.fee_amount))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            listOf(1000.0, 5000.0).filter { it < due }.forEach { q ->
                FilterPill(taka(q), selected = v == q, onClick = { amount = q.roundToLong().toString() })
            }
            FilterPill(stringResource(S.string.fee_all_due, taka(due)), selected = v == due, onClick = {
                amount = if (due % 1.0 == 0.0) due.roundToLong().toString() else due.toString()
            })
        }
        CapText(stringResource(S.string.fee_paid_by))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            f.methods.forEach { m -> FilterPill(m.name, selected = method == m.name, onClick = { method = m.name }) }
        }
        if (method != null) {
            OutlinedTextField(
                value = txn,
                onValueChange = { txn = it.take(60) },
                label = { Text(stringResource(if (needsTxn) S.string.fee_txn_req else S.string.fee_txn)) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
        }
        if (f.collegeReceipt != "hide") {
            OutlinedTextField(
                value = college,
                onValueChange = { college = it.take(40) },
                label = { Text(stringResource(if (f.collegeReceipt == "required") S.string.fee_college_req else S.string.fee_college_no)) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
        }
        // Settings → Forms (D257): the day and the note can be hidden, the note required
        if (!rules.hidden("paid_at")) {
            CapText(stringResource(S.string.fee_date))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                (0..minOf(f.backdateDays, 7)).forEach { d ->
                    FilterPill(
                        when (d) {
                            0 -> stringResource(S.string.fee_today)
                            1 -> stringResource(S.string.fee_yesterday)
                            else -> stringResource(S.string.fee_days_ago, d)
                        },
                        selected = daysBack == d,
                        onClick = { daysBack = d }
                    )
                }
            }
        }
        if (!rules.hidden("note")) {
            OutlinedTextField(
                value = note,
                onValueChange = { note = it.take(500) },
                label = { Text(stringResource(if (rules.required("note")) S.string.rec_note_required else S.string.move_note_optional)) },
                modifier = Modifier.fillMaxWidth()
            )
        }
        VoiceNoteButton(leadId, "payment")
        if (shownFields.isNotEmpty()) {
            RecordFieldInputs(rules, shownFields, raw, fieldProblems.filterValues { it != "required" }) { k, v -> raw = raw + (k to v) }
        }
        if (amount.isNotEmpty() && method != null) problem?.let { Text(it, style = At.type.bodySmall, color = At.colors.warn.fg) }
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}

/** "↩ Refund" after a cancelled admission or a closed lead. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun RefundSheet(
    leadId: String,
    f: LeadFee,
    online: List<OnlineBack>,
    busy: Boolean,
    error: String?,
    onSave: (kotlinx.serialization.json.JsonObject) -> Unit,
    onDismiss: () -> Unit
) {
    var amount by remember { mutableStateOf(if (f.paid % 1.0 == 0.0) f.paid.roundToLong().toString() else f.paid.toString()) }
    var method by remember { mutableStateOf<String?>(null) }
    var txn by remember { mutableStateOf("") }
    var reason by remember { mutableStateOf("") }
    var way by remember { mutableStateOf<OnlineBack?>(null) }
    val v = parseTaka(amount)
    val most = minOf(f.paid, way?.left ?: f.paid)
    AtSheet(
        title = stringResource(S.string.fee_refund_button),
        subtitle = stringResource(S.string.fee_paid_x, taka(f.paid)),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy && v != null && v > 0 && v <= most && (method != null || way != null) && reason.isNotBlank(), onClick = {
                onSave(
                    buildJsonObject {
                        put("amount", v)
                        put("method", way?.gateway ?: method)
                        put("txn_id", txn.trim().ifEmpty { null }.takeIf { way == null })
                        put("reason", reason.trim())
                        way?.let { put("online_payment", it.paymentId) }
                    }
                )
            }) { Text(stringResource(S.string.fee_refund_button)) }
        }
    ) {
        TakaField(amount, { amount = it }, stringResource(S.string.fee_amount))
        CapText(stringResource(S.string.fee_returned_by))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            online.forEach { o ->
                FilterPill(stringResource(S.string.fref_way, o.gateway, o.receiptNo), selected = way == o, onClick = {
                    way = o
                    method = null
                    if (v == null || v > o.left) amount = o.left.roundToLong().toString()
                })
            }
            f.methods.forEach { m ->
                FilterPill(m.name, selected = method == m.name, onClick = {
                    method = m.name
                    way = null
                })
            }
        }
        way?.let {
            Text(stringResource(S.string.fref_way_d, it.gateway, taka(it.left)), style = At.type.bodySmall, color = At.colors.textMuted)
        } ?: OutlinedTextField(
            value = txn,
            onValueChange = { txn = it.take(60) },
            label = { Text(stringResource(S.string.fee_txn)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        OutlinedTextField(
            value = reason,
            onValueChange = { reason = it.take(300) },
            label = { Text(stringResource(S.string.fee_why_req)) },
            placeholder = { Text(stringResource(S.string.fee_refund_hint)) },
            modifier = Modifier.fillMaxWidth()
        )
        VoiceNoteButton(leadId, "refund")
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}

/** "💰 Change fee" for an admitted student (§3.9 7.6): discount ↔ final fee. */
@Composable
private fun FinalFeeSheet(
    leadId: String,
    n: Negotiation,
    busy: Boolean,
    error: String?,
    onSave: (Double, String) -> Unit,
    onDismiss: () -> Unit
) {
    val full = n.numbers.full
    var final by remember { mutableStateOf(n.numbers.final.roundToLong().toString()) }
    var reason by remember { mutableStateOf("") }
    val v = parseTaka(final)
    AtSheet(
        title = stringResource(S.string.fee_change_title),
        subtitle = stringResource(S.string.fee_full_x, taka(full)),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy && v != null && v in n.paid..full && reason.isNotBlank(), onClick = {
                onSave(v!!, reason.trim())
            }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Column(Modifier.weight(1f)) {
                TakaField(
                    v?.let { (full - it).coerceAtLeast(0.0).roundToLong().toString() }.orEmpty(),
                    { d -> parseTaka(d)?.let { final = (full - it).coerceAtLeast(0.0).roundToLong().toString() } },
                    stringResource(S.string.fee_total_discount)
                )
            }
            Column(Modifier.weight(1f)) { TakaField(final, { final = it }, stringResource(S.string.fee_final_fee)) }
        }
        Text(
            stringResource(
                S.string.fee_change_numbers,
                taka(n.numbers.final),
                taka(n.paid),
                taka(((v ?: 0.0) - n.paid).coerceAtLeast(0.0))
            ),
            style = At.type.bodySmall,
            color = At.colors.textMuted
        )
        OutlinedTextField(
            value = reason,
            onValueChange = { reason = it.take(300) },
            label = { Text(stringResource(S.string.fee_why_req)) },
            placeholder = { Text(stringResource(S.string.fee_change_hint)) },
            modifier = Modifier.fillMaxWidth()
        )
        VoiceNoteButton(leadId, "discount")
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}

@Composable
internal fun ReasonSheet(
    title: String,
    hint: String,
    note: String,
    button: String,
    busy: Boolean,
    error: String?,
    onSave: (String) -> Unit,
    onDismiss: () -> Unit
) {
    var reason by remember { mutableStateOf("") }
    AtSheet(
        title = title,
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy && reason.isNotBlank(), onClick = { onSave(reason.trim()) }) { Text(button) }
        }
    ) {
        Text(note, style = At.type.bodySmall, color = At.colors.textMuted)
        OutlinedTextField(
            value = reason,
            onValueChange = { reason = it.take(300) },
            label = { Text(stringResource(S.string.fee_why_req)) },
            placeholder = { Text(hint) },
            modifier = Modifier.fillMaxWidth()
        )
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}

@Composable
private fun CollegeNoSheet(
    p: FeePayment,
    required: Boolean,
    busy: Boolean,
    error: String?,
    onSave: (String?) -> Unit,
    onDismiss: () -> Unit
) {
    var no by remember { mutableStateOf(p.collegeReceiptNo.orEmpty()) }
    AtSheet(
        title = stringResource(S.string.fee_college_no),
        subtitle = p.receiptNo,
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy && (no.isNotBlank() || !required), onClick = { onSave(no.trim().ifEmpty { null }) }) {
                Text(stringResource(S.string.common_save))
            }
        }
    ) {
        OutlinedTextField(
            value = no,
            onValueChange = { no = it.take(40) },
            label = { Text(stringResource(S.string.fee_college_no)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}

/** The text receipt for WhatsApp and other apps (§3.10 8.5); the fields follow Settings. */
internal fun receiptText(context: Context, r: Receipt, zone: ZoneId): String {
    fun has(k: String) = r.fields.isEmpty() || k in r.fields
    fun s(id: Int, vararg a: Any) = context.getString(id, *a)
    return buildList {
        if (has("institute")) r.institute?.let { add("*$it*") }
        if (has("address")) r.address?.takeIf { it.isNotBlank() }?.let { add(it) }
        if (has("phone")) r.phone?.takeIf { it.isNotBlank() }?.let { add("📞 $it") }
        if (r.void) add(s(S.string.rc_void))
        add(if (r.kind == "refund") s(S.string.rc_refund, r.receiptNo) else s(S.string.rc_money, r.receiptNo))
        LeadTime.day(r.paidAt, zone)?.let { add(s(S.string.rc_date, it)) }
        add(s(S.string.rc_student, r.student))
        if (has("student_id")) r.studentRef?.let { add(s(S.string.rc_student_id, it)) }
        if (has("course")) r.course?.let { add(s(S.string.rc_course, it)) }
        if (has("batch")) r.batch?.let { add(s(S.string.rc_batch, it)) }
        add("*" + s(S.string.rc_amount, taka(r.amount)) + "*")
        if (has("paid_by")) add(s(if (r.kind == "refund") S.string.rc_returned_by else S.string.rc_paid_by, r.method))
        if (has("txn")) r.txnId?.let { add(s(S.string.rc_txn, it)) }
        if (has("college_receipt")) r.collegeReceiptNo?.let { add(s(S.string.rc_college, it)) }
        if (has("note")) r.note?.let { add(s(if (r.kind == "refund") S.string.rc_reason else S.string.rc_note, it)) }
        if (has("totals") && r.total != null) {
            add(s(S.string.rc_totals, taka(r.total!!), taka(r.paidSoFar), taka(r.due ?: 0.0)))
        }
        if (has("received_by")) r.receivedBy?.let { add(s(S.string.rc_received_by, it)) }
        r.footer?.takeIf { it.isNotBlank() }?.let { add(it) }
    }.joinToString("\n")
}

internal fun shareReceipt(context: Context, text: String) {
    val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
    context.startActivity(Intent.createChooser(send, context.getString(S.string.fee_share)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}
