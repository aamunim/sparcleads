package com.sparcleads.atracker.feature.leads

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
import androidx.compose.foundation.text.KeyboardOptions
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
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ApprovalFlow
import com.sparcleads.atracker.core.model.ApprovalFlows
import com.sparcleads.atracker.core.model.ApprovalRequest
import com.sparcleads.atracker.core.model.ApprovalStep
import com.sparcleads.atracker.core.model.ApprovalsPage
import com.sparcleads.atracker.core.model.Approver
import com.sparcleads.atracker.core.model.latinDigits
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Tone
import java.time.ZoneId
import kotlin.math.roundToLong
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.put

internal val approvalKinds = listOf("discount", "refund", "fee_change", "year_reopen")

internal fun approvalKindText(kind: String) = when (kind) {
    "discount" -> S.string.appr_kind_discount
    "refund" -> S.string.appr_kind_refund
    "fee_change" -> S.string.appr_kind_fee_change
    else -> S.string.appr_kind_year_reopen
}

private fun statusText(status: String) = when (status) {
    "approved" -> S.string.appr_status_approved
    "rejected" -> S.string.appr_status_rejected
    "cancelled" -> S.string.appr_status_cancelled
    "expired" -> S.string.appr_status_expired
    else -> S.string.appr_status_pending
}

@Composable
private fun statusTone(status: String): Tone = when (status) {
    "approved" -> At.colors.ok
    "rejected", "expired" -> At.colors.danger
    "cancelled" -> At.colors.neutral
    else -> At.colors.warn
}

/** More → Approvals (§3.14): requests to answer, my own requests, and those answered lately. */
@Composable
fun ApprovalsScreen(repo: LeadRepository, zone: ZoneId, onOpen: (String) -> Unit, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var filter by remember { mutableStateOf("to_answer") }
    var page by remember { mutableStateOf<ApprovalsPage?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var toast by remember { mutableStateOf<Int?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var busy by remember { mutableStateOf(false) }
    var rejecting by remember { mutableStateOf<ApprovalRequest?>(null) }
    BackHandler(onBack = onBack)
    LaunchedEffect(filter, reload) {
        page = null
        repo.approvalsInbox(filter).onSuccess {
            page = it
            error = null
        }.onFailure { error = it.message }
    }
    fun decide(r: ApprovalRequest, approve: Boolean, comment: String?) {
        busy = true
        scope.launch {
            repo.approvalDecide(r.id, approve, comment).onSuccess { a ->
                error = null
                rejecting = null
                toast = when {
                    !approve -> S.string.appr_rejected_toast
                    a.status == "approved" -> S.string.appr_approved_toast
                    else -> S.string.appr_step_toast
                }
                reload++
            }.onFailure {
                error = it.message
                reload++
            }
            busy = false
        }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.appr_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                buildList {
                    add("to_answer" to S.string.appr_f_to_answer)
                    add("mine" to S.string.appr_f_mine)
                    if (page?.isAdmin == true || filter == "all") add("all" to S.string.appr_f_all)
                    add("done" to S.string.appr_f_done)
                }.forEach { (key, label) ->
                    FilterPill(stringResource(label), selected = filter == key, onClick = {
                        toast = null
                        filter = key
                    })
                }
            }
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            toast?.let { Banner(stringResource(it), c.ok, icon = AtIcons.CircleCheck) }
            val p = page
            if (p == null) {
                if (error == null) {
                    Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                }
                return@Column
            }
            if (p.rows.isEmpty()) EmptyState(stringResource(S.string.appr_none), icon = AtIcons.ShieldCheck)
            p.rows.forEach { r ->
                ApprovalCard(
                    r,
                    zone,
                    busy,
                    onOpenLead = r.leadId?.let { id -> { onOpen(id) } },
                    onApprove = { decide(r, true, null) },
                    onReject = { rejecting = r },
                    onCancel = {
                        busy = true
                        scope.launch {
                            repo.approvalCancel(r.id).onSuccess { reload++ }.onFailure { error = it.message }
                            busy = false
                        }
                    }
                )
            }
        }
    }
    rejecting?.let { r ->
        RejectSheet(r, busy, onReject = { why -> decide(r, false, why) }, onDismiss = { rejecting = null })
    }
}

/** One request: what, who asked, which step, the answers so far, and the buttons this person may use. */
@Composable
internal fun ApprovalCard(
    r: ApprovalRequest,
    zone: ZoneId,
    busy: Boolean,
    onOpenLead: (() -> Unit)?,
    onApprove: (() -> Unit)?,
    onReject: (() -> Unit)?,
    onCancel: (() -> Unit)?
) {
    val c = At.colors
    AtCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(stringResource(approvalKindText(r.kind)), style = At.type.bodySmall, color = c.textMuted, modifier = Modifier.weight(1f))
            Pill(stringResource(statusText(r.status)), statusTone(r.status))
        }
        Text(r.summary, style = At.type.name)
        r.lead?.let { name ->
            if (onOpenLead != null) ListLine(title = name, sub = null, onClick = onOpenLead) else Text(name, style = At.type.bodySmall)
        }
        Text(
            stringResource(S.string.appr_by, r.requestedBy ?: "—", LeadTime.dayTime(r.requestedAt, zone) ?: ""),
            style = At.type.bodySmall,
            color = c.textMuted
        )
        if (r.status == "pending") {
            Text(
                stringResource(S.string.appr_step, r.step + 1, r.steps) + " · " +
                    stringResource(if (r.mode == "all") S.string.appr_mode_all else S.string.appr_mode_any),
                style = At.type.bodySmall,
                color = c.textMuted
            )
            LeadTime.dayTime(r.dueAt, zone)?.let {
                Text(stringResource(S.string.appr_due, it), style = At.type.bodySmall, color = c.warn.fg)
            }
            if (r.escalated) Text(stringResource(S.string.appr_escalated), style = At.type.bodySmall, color = c.danger.fg)
        }
        r.decisions.forEach { d ->
            Text(
                (if (d.decision == "approve") "✅ " else "❌ ") + (d.by ?: "—") + (d.comment?.let { " · “$it”" } ?: ""),
                style = At.type.bodySmall
            )
        }
        val canAnswer = r.status == "pending" && r.canDecide
        if (canAnswer && onApprove != null && onReject != null) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                AtButton(
                    stringResource(S.string.appr_reject),
                    onReject,
                    Modifier.weight(1f),
                    kind = ButtonKind.Outline,
                    enabled = !busy,
                    compact = true
                )
                AtButton(stringResource(S.string.appr_approve), onApprove, Modifier.weight(1f), enabled = !busy, compact = true)
            }
        } else if (r.status == "pending" && r.mine && onCancel != null) {
            AtButton(
                stringResource(S.string.appr_cancel),
                onCancel,
                Modifier.fillMaxWidth(),
                kind = ButtonKind.Outline,
                enabled = !busy,
                compact = true
            )
        }
    }
}

@Composable
private fun RejectSheet(r: ApprovalRequest, busy: Boolean, onReject: (String) -> Unit, onDismiss: () -> Unit) {
    var why by remember { mutableStateOf("") }
    val ok = why.trim().count { it.isLetter() } >= 3
    AtSheet(
        title = stringResource(S.string.appr_reject_title),
        subtitle = r.summary,
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = ok && !busy, onClick = { onReject(why.trim()) }) { Text(stringResource(S.string.appr_reject)) }
        }
    ) {
        OutlinedTextField(
            value = why,
            onValueChange = { why = it.take(300) },
            label = { Text(stringResource(S.string.appr_reject_why)) },
            modifier = Modifier.fillMaxWidth()
        )
    }
}

/** The lead page's "Waiting for approval" card: the lead's own requests still waiting (§3.14). */
@Composable
internal fun LeadApprovalsCard(repo: LeadRepository, leadId: String, refreshKey: Any?, zone: ZoneId, onChanged: () -> Unit) {
    val scope = rememberCoroutineScope()
    var rows by remember { mutableStateOf<List<ApprovalRequest>>(emptyList()) }
    var reload by remember { mutableIntStateOf(0) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(leadId, refreshKey, reload) { repo.leadApprovals(leadId).onSuccess { rows = it } }
    if (rows.isEmpty()) return
    val c = At.colors
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Icon(AtIcons.ShieldCheck, null, Modifier.size(20.dp), tint = c.warn.fg)
            Text(stringResource(S.string.appr_waiting_title), style = At.type.name)
        }
        error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
        rows.forEach { r ->
            ApprovalCard(r, zone, busy, onOpenLead = null, onApprove = null, onReject = null, onCancel = {
                busy = true
                scope.launch {
                    repo.approvalCancel(r.id).onSuccess {
                        error = null
                        reload++
                        onChanged()
                    }.onFailure { error = it.message }
                    busy = false
                }
            })
        }
    }
}

// ---------------------------------------------------------------- Settings → Approval flows

/** Settings → Approval flows (§3.14): one flow per kind, each with its condition, steps and timeout. */
@Composable
fun ApprovalFlowsScreen(repo: LeadRepository, onBack: () -> Unit) {
    var data by remember { mutableStateOf<ApprovalFlows?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var editing by remember { mutableStateOf<ApprovalFlow?>(null) }
    LaunchedEffect(reload) { repo.approvalFlows().onSuccess { data = it }.onFailure { error = it.message } }
    val open = editing
    val d = data
    if (open != null && d != null) {
        ApprovalFlowEditor(repo, open, d, onDone = {
            editing = null
            reload++
        }, onBack = { editing = null })
        return
    }
    BackHandler(onBack = onBack)
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.appr_flows_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Text(stringResource(S.string.appr_flows_hint), style = At.type.bodySmall, color = c.textMuted)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            if (d == null) {
                if (error == null) {
                    Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                }
                return@Column
            }
            RowGroup(
                rows = d.flows.map<ApprovalFlow, @Composable () -> Unit> { f ->
                    {
                        val on = f.active && f.steps.isNotEmpty()
                        ListLine(
                            title = stringResource(approvalKindText(f.kind)),
                            sub = listOfNotNull(
                                if (on) {
                                    stringResource(
                                        S.string.appr_flow_on_steps,
                                        f.steps.size
                                    )
                                } else {
                                    stringResource(S.string.appr_flow_off)
                                },
                                f.waiting.takeIf { it > 0 }?.let { stringResource(S.string.appr_waiting_n, it) }
                            ).joinToString(" · "),
                            onClick = if (d.canEdit) ({ editing = f }) else null
                        ) {
                            if (d.canEdit) Icon(AtIcons.ChevronRight, null, tint = c.textMuted)
                        }
                    }
                }
            )
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ApprovalFlowEditor(repo: LeadRepository, flow: ApprovalFlow, data: ApprovalFlows, onDone: () -> Unit, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var active by remember { mutableStateOf(flow.active || flow.id == null) }
    val condKey = when (flow.kind) {
        "discount" -> "min_percent"
        "refund", "fee_change" -> "min_amount"
        else -> null
    }
    var cond by remember {
        mutableStateOf(
            condKey?.let { k -> (flow.conditions[k] as? JsonPrimitive)?.doubleOrNull?.roundToLong()?.toString() }.orEmpty()
        )
    }
    var timeout by remember { mutableIntStateOf(flow.timeoutHours) }
    var steps by remember {
        mutableStateOf(flow.steps.ifEmpty { listOf(ApprovalStep("any", listOf(Approver("manager")))) })
    }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = onBack)
    val c = At.colors
    val choices = listOf(Approver("manager")) + data.roles.map { Approver("role", key = it.key) }

    @Composable
    fun approverName(a: Approver): String = when (a.type) {
        "manager" -> stringResource(S.string.appr_manager)
        "role" -> data.roles.find { it.key == a.key }?.let { localName(it.nameEn, it.nameBn) } ?: a.key.orEmpty()
        else -> a.id.orEmpty()
    }
    fun same(a: Approver, b: Approver) = a.type == b.type && a.key == b.key && a.id == b.id
    fun setStep(i: Int, s: ApprovalStep) {
        steps = steps.mapIndexed { j, x -> if (j == i) s else x }
    }
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(approvalKindText(flow.kind)), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            RowGroup(rows = listOf<@Composable () -> Unit>({ Toggle(stringResource(S.string.appr_flow_active), active) { active = it } }))
            if (flow.waiting > 0) {
                Text(stringResource(S.string.appr_flow_waiting_hint, flow.waiting), style = At.type.bodySmall, color = c.textMuted)
            }
            if (condKey != null) {
                OutlinedTextField(
                    value = cond,
                    onValueChange = { t -> cond = t.latinDigits().filter { it.isDigit() }.take(if (condKey == "min_percent") 3 else 9) },
                    label = {
                        Text(stringResource(if (condKey == "min_percent") S.string.appr_cond_percent else S.string.appr_cond_amount))
                    },
                    supportingText = { Text(stringResource(S.string.appr_cond_hint)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    modifier = Modifier.fillMaxWidth()
                )
            }
            CapText(stringResource(S.string.appr_timeout))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                listOf(4, 12, 24, 48, 72, 168).forEach { h ->
                    FilterPill(stringResource(S.string.appr_hours, h), selected = timeout == h, onClick = { timeout = h })
                }
            }
            Text(stringResource(S.string.appr_timeout_hint), style = At.type.bodySmall, color = c.textMuted)
            steps.forEachIndexed { i, s ->
                AtCard {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(stringResource(S.string.appr_step_n, i + 1), style = At.type.name, modifier = Modifier.weight(1f))
                        if (steps.size > 1) {
                            com.sparcleads.atracker.core.ui.IconAction(
                                AtIcons.Trash2,
                                stringResource(S.string.appr_remove_step),
                                { steps = steps.filterIndexed { j, _ -> j != i } }
                            )
                        }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        FilterPill(stringResource(S.string.appr_mode_any), selected = s.mode != "all", onClick = {
                            setStep(i, s.copy(mode = "any"))
                        })
                        FilterPill(stringResource(S.string.appr_mode_all), selected = s.mode == "all", onClick = {
                            setStep(i, s.copy(mode = "all"))
                        })
                    }
                    CapText(stringResource(S.string.appr_who))
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        (choices + s.approvers.filter { a -> choices.none { same(it, a) } }).forEach { a ->
                            val on = s.approvers.any { same(it, a) }
                            FilterPill(approverName(a), selected = on, onClick = {
                                setStep(
                                    i,
                                    s.copy(
                                        approvers = if (on) {
                                            s.approvers.filterNot {
                                                same(it, a)
                                            }
                                        } else {
                                            (s.approvers + a).take(10)
                                        }
                                    )
                                )
                            })
                        }
                    }
                }
            }
            if (steps.size < 5) {
                AtButton(
                    stringResource(S.string.appr_add_step),
                    { steps = steps + ApprovalStep("any", emptyList()) },
                    Modifier.fillMaxWidth(),
                    kind = ButtonKind.Outline,
                    icon = AtIcons.Plus,
                    compact = true
                )
            }
            if (steps.any { it.approvers.isEmpty() }) {
                Text(stringResource(S.string.appr_need_approver), style = At.type.bodySmall, color = c.warn.fg)
            }
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
        }
        BottomActionBar {
            AtButton(
                stringResource(S.string.common_save),
                {
                    busy = true
                    error = null
                    scope.launch {
                        val row = buildJsonObject {
                            put("active", active)
                            put("timeout_hours", timeout)
                            put(
                                "conditions",
                                buildJsonObject { if (condKey != null) cond.toLongOrNull()?.takeIf { it > 0 }?.let { put(condKey, it) } }
                            )
                            put(
                                "steps",
                                buildJsonArray {
                                    steps.forEach { s ->
                                        add(
                                            buildJsonObject {
                                                put("mode", s.mode)
                                                put(
                                                    "approvers",
                                                    buildJsonArray {
                                                        s.approvers.forEach { a ->
                                                            add(
                                                                buildJsonObject {
                                                                    put("type", a.type)
                                                                    a.key?.let { put("key", it) }
                                                                    a.id?.let { put("id", it) }
                                                                }
                                                            )
                                                        }
                                                    }
                                                )
                                            }
                                        )
                                    }
                                }
                            )
                        }
                        repo.saveApprovalFlow(flow.kind, row).onSuccess { onDone() }.onFailure { error = it.message }
                        busy = false
                    }
                },
                Modifier.weight(1f),
                enabled = !busy && steps.none { it.approvers.isEmpty() } && (condKey != "min_percent" || (cond.toIntOrNull() ?: 0) <= 100)
            )
        }
    }
}
