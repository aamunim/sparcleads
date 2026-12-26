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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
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
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.CourseFee
import com.sparcleads.atracker.core.model.DiscountRequest
import com.sparcleads.atracker.core.model.Lookups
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
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.RowGroup
import java.time.ZoneId
import kotlin.math.roundToLong
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

private fun JsonObject.fs(key: String): String? = (this[key] as? JsonPrimitive)?.takeUnless { it is JsonNull }?.contentOrNull
private fun JsonObject.fb(key: String, default: Boolean) = (this[key] as? JsonPrimitive)?.booleanOrNull ?: default
private fun JsonObject.fi(key: String, default: Int) = (this[key] as? JsonPrimitive)?.intOrNull ?: default
private fun JsonObject.fd(key: String, default: Double) = (this[key] as? JsonPrimitive)?.doubleOrNull ?: default
private fun JsonObject.fo(key: String): JsonObject = this[key] as? JsonObject ?: JsonObject(emptyMap())
private fun JsonObject.with(key: String, value: JsonElement) = JsonObject(this + (key to value))

private val defaultMethods = listOf("Cash" to false, "bKash" to true, "Nagad" to true, "Rocket" to true, "Bank" to true, "Card" to false)

/**
 * Settings → Fee & discount (§3.9 7.1, §3.10 8.1; admission-time money only): the switch, who may
 * use it, discount limits, how long an approval lasts, reasons, payments, and each course's fee list.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun FeeSettingsScreen(repo: LeadRepository, lookups: Lookups, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var cfg by remember { mutableStateOf<JsonObject?>(null) }
    var version by remember { mutableIntStateOf(0) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var reload by remember { mutableIntStateOf(0) }
    var newReason by remember { mutableStateOf("") }
    var newMethod by remember { mutableStateOf("") }
    BackHandler(onBack = onBack)
    LaunchedEffect(reload) {
        repo.settings().onSuccess { all ->
            all["fees"]?.let { (v, ver) ->
                cfg = v
                version = ver
            } ?: run { cfg = JsonObject(emptyMap()) }
        }.onFailure { error = it.message }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.fs_title), onBack = onBack)
        val a = cfg
        if (a == null) {
            error?.let { Banner(it, c.danger, Modifier.padding(16.dp), icon = AtIcons.TriangleAlert) }
                ?: Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Column
        }
        fun edit(key: String, value: JsonElement) {
            cfg = a.with(key, value)
            saved = false
        }
        val pay = a.fo("payments")
        fun editPay(key: String, value: JsonElement) = edit("payments", pay.with(key, value))
        val limits = a.fo("limits")
        val reasons = (a["reasons"] as? JsonArray)?.mapNotNull { it.jsonPrimitive.contentOrNull }
            ?: listOf("Financial problem", "Sibling", "Early bird", "Referral", "Merit", "Other")
        val methods = (pay["methods"] as? JsonArray)?.mapNotNull { m ->
            (m as? JsonObject)?.let { o -> (o.fs("name") ?: return@let null) to o.fb("txn", false) }
        } ?: defaultMethods
        fun setMethods(list: List<Pair<String, Boolean>>) = editPay(
            "methods",
            JsonArray(
                list.map { (n, t) ->
                    buildJsonObject {
                        put("name", n)
                        put("txn", t)
                    }
                }
            )
        )
        val who = listOf(
            "all" to stringResource(S.string.adm_who_all),
            "leads" to stringResource(S.string.adm_who_leads),
            "admins" to stringResource(S.string.adm_who_admins)
        )
        val on = a.fb("enabled", true)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            RowGroup(
                rows = listOf<@Composable () -> Unit>({
                    Toggle(
                        stringResource(S.string.fs_switch),
                        on,
                        stringResource(if (on) S.string.fs_switch_on else S.string.fs_switch_off)
                    ) { edit("enabled", JsonPrimitive(it)) }
                })
            )
            if (on) {
                CapText(stringResource(S.string.fs_who))
                RowGroup(
                    rows = listOf<@Composable () -> Unit>({
                        Picker(stringResource(S.string.fs_who_hint), who, whoKey(a.fo("who"))) { edit("who", whoRule(it)) }
                    })
                )
                CapText(stringResource(S.string.fs_limits))
                RowGroup(
                    rows = listOf("caller" to S.string.fs_limit_caller, "team_lead" to S.string.fs_limit_lead).map<
                        Pair<String, Int>,
                        @Composable () -> Unit
                        > { (key, label) ->
                        {
                            val v = limits.fd(key, if (key == "team_lead") 10.0 else 0.0)
                            Column(Modifier.padding(horizontal = 14.dp, vertical = 10.dp)) {
                                OutlinedTextField(
                                    value = v.roundToLong().toString(),
                                    onValueChange = { t ->
                                        val n = t.latinDigits().filter { it.isDigit() }.take(3).toIntOrNull()?.coerceIn(0, 100) ?: 0
                                        edit("limits", limits.with(key, JsonPrimitive(n)))
                                    },
                                    label = { Text(stringResource(label)) },
                                    singleLine = true,
                                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                                    modifier = Modifier.fillMaxWidth()
                                )
                            }
                        }
                    }
                )
                Text(stringResource(S.string.fs_limits_hint), style = At.type.bodySmall, color = c.textMuted)
                CapText(stringResource(S.string.fs_valid))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    val days = a.fi("valid_days", 7)
                    listOf(0, 3, 7, 15, 30).forEach { d ->
                        FilterPill(
                            if (d == 0) stringResource(S.string.fs_valid_always) else stringResource(S.string.fs_valid_days, d),
                            selected = days == d,
                            onClick = { edit("valid_days", JsonPrimitive(d)) }
                        )
                    }
                }
                Text(stringResource(S.string.fs_valid_hint), style = At.type.bodySmall, color = c.textMuted)
                CapText(stringResource(S.string.fs_reasons))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    reasons.forEach { r ->
                        FilterPill("$r  ✕", selected = false, onClick = {
                            edit("reasons", JsonArray((reasons - r).map { JsonPrimitive(it) }))
                        })
                    }
                }
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(
                        value = newReason,
                        onValueChange = { newReason = it.take(60) },
                        placeholder = { Text(stringResource(S.string.fs_reason_new)) },
                        singleLine = true,
                        modifier = Modifier.weight(1f)
                    )
                    IconAction(AtIcons.Plus, stringResource(S.string.fs_add), {
                        val r = newReason.trim()
                        if (r.isNotEmpty() && reasons.none { it.equals(r, true) }) {
                            edit("reasons", JsonArray((reasons + r).map { JsonPrimitive(it) }))
                        }
                        newReason = ""
                    })
                }
                RowGroup(
                    rows = listOf<@Composable () -> Unit>({
                        Toggle(stringResource(S.string.fs_reason_required), a.fb("reason_required", true)) {
                            edit("reason_required", JsonPrimitive(it))
                        }
                    })
                )

                CapText(stringResource(S.string.fs_payments))
                val payOn = pay.fb("enabled", true)
                RowGroup(
                    rows = buildList<@Composable () -> Unit> {
                        add {
                            Toggle(
                                stringResource(S.string.fs_pay_switch),
                                payOn,
                                stringResource(if (payOn) S.string.fs_pay_on else S.string.fs_pay_off)
                            ) { editPay("enabled", JsonPrimitive(it)) }
                        }
                        if (payOn) {
                            add {
                                Picker(stringResource(S.string.fs_who_take), who, whoKey(pay.fo("take"))) { editPay("take", whoRule(it)) }
                            }
                            add {
                                Picker(
                                    stringResource(S.string.fs_who_void),
                                    who,
                                    whoKey(pay.fo("void").takeIf { it.isNotEmpty() } ?: whoRule("admins"))
                                ) { editPay("void", whoRule(it)) }
                            }
                            add {
                                Picker(
                                    stringResource(S.string.fs_college),
                                    listOf(
                                        "hide" to stringResource(S.string.fs_college_hide),
                                        "optional" to stringResource(S.string.fs_college_optional),
                                        "required" to stringResource(S.string.fs_college_required)
                                    ),
                                    pay.fs("college_receipt") ?: "optional"
                                ) { editPay("college_receipt", JsonPrimitive(it)) }
                            }
                        }
                    }
                )
                if (payOn) {
                    Text(stringResource(S.string.fs_void_hint), style = At.type.bodySmall, color = c.textMuted)
                    CapText(stringResource(S.string.fs_methods))
                    RowGroup(
                        rows = methods.map<Pair<String, Boolean>, @Composable () -> Unit> { (name, txn) ->
                            {
                                ListLine(title = name, sub = stringResource(S.string.fs_method_txn)) {
                                    Switch(checked = txn, onCheckedChange = { t ->
                                        setMethods(methods.map { if (it.first == name) name to t else it })
                                    })
                                    IconAction(
                                        AtIcons.Trash2,
                                        stringResource(S.string.fs_remove),
                                        { setMethods(methods.filterNot { it.first == name }) },
                                        enabled = methods.size > 1
                                    )
                                }
                            }
                        }
                    )
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedTextField(
                            value = newMethod,
                            onValueChange = { newMethod = it.take(30) },
                            placeholder = { Text(stringResource(S.string.fs_method_new)) },
                            singleLine = true,
                            modifier = Modifier.weight(1f)
                        )
                        IconAction(AtIcons.Plus, stringResource(S.string.fs_add), {
                            val m = newMethod.trim()
                            if (m.isNotEmpty() && methods.none { it.first.equals(m, true) }) setMethods(methods + (m to true))
                            newMethod = ""
                        })
                    }
                    OutlinedTextField(
                        value = pay.fd("min_to_admit", 0.0).roundToLong().toString(),
                        onValueChange = { t ->
                            editPay("min_to_admit", JsonPrimitive(t.latinDigits().filter { it.isDigit() }.take(9).toLongOrNull() ?: 0L))
                        },
                        label = { Text(stringResource(S.string.fs_min_to_admit)) },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                        modifier = Modifier.fillMaxWidth()
                    )
                    CapText(stringResource(S.string.fs_backdate))
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        val back = pay.fi("backdate_days", 7)
                        listOf(0, 3, 7, 15, 30).forEach { d ->
                            FilterPill(
                                if (d == 0) stringResource(S.string.fs_today_only) else stringResource(S.string.fs_valid_days, d),
                                selected = back == d,
                                onClick = { editPay("backdate_days", JsonPrimitive(d)) }
                            )
                        }
                    }
                    OutlinedTextField(
                        value = pay.fs("footer") ?: "Thank you.",
                        onValueChange = { editPay("footer", JsonPrimitive(it.take(200))) },
                        label = { Text(stringResource(S.string.fs_footer)) },
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            }
            CourseFeesEditor(repo, lookups)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            if (saved) Banner(stringResource(S.string.fs_saved), c.ok, icon = AtIcons.CircleCheck)
        }
        BottomActionBar {
            AtButton(
                stringResource(S.string.common_save),
                {
                    busy = true
                    error = null
                    scope.launch {
                        repo.setSetting("fees", a, version).onSuccess {
                            saved = true
                            reload++
                        }.onFailure { error = it.message }
                        busy = false
                    }
                },
                Modifier.weight(1f),
                enabled = !busy && (reasons.isNotEmpty() || !a.fb("reason_required", true))
            )
        }
    }
}

/** Each course's fee list (e.g. form fee, admission fee): what fee talk, discounts and payments use. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun CourseFeesEditor(repo: LeadRepository, lookups: Lookups) {
    val scope = rememberCoroutineScope()
    val courses = lookups.courses.filter { it.isActive }
    var course by remember { mutableStateOf(courses.firstOrNull()?.id) }
    var fees by remember { mutableStateOf<List<CourseFee>>(emptyList()) }
    var editing by remember { mutableStateOf<CourseFee?>(null) }
    var adding by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    LaunchedEffect(reload) { repo.courseFees().onSuccess { fees = it }.onFailure { error = it.message } }
    CapText(stringResource(S.string.fs_course_fees))
    if (courses.isEmpty()) {
        Text(stringResource(S.string.fs_no_courses), style = At.type.bodySmall, color = At.colors.textMuted)
        return
    }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        courses.forEach { x -> FilterPill(x.displayName(), selected = course == x.id, onClick = { course = x.id }) }
    }
    val list = fees.filter { it.courseId == course }
    val total = list.filter { it.isActive }.sumOf { it.amount }
    if (list.isEmpty()) {
        Text(stringResource(S.string.fs_no_fees), style = At.type.bodySmall, color = At.colors.textMuted)
    } else {
        RowGroup(
            rows = list.map<CourseFee, @Composable () -> Unit> { fee ->
                {
                    ListLine(
                        title = fee.name,
                        sub = if (fee.isActive) null else stringResource(S.string.fs_off),
                        onClick = { editing = fee }
                    ) { Text(taka(fee.amount), style = At.type.name) }
                }
            } + listOf<@Composable () -> Unit>({
                ListLine(title = stringResource(S.string.fee_full), sub = null) { Text(taka(total), style = At.type.name) }
            })
        )
    }
    AtButton(
        stringResource(S.string.fs_fee_add),
        { adding = true },
        Modifier.fillMaxWidth(),
        kind = ButtonKind.Outline,
        icon = AtIcons.Plus,
        compact = true
    )
    error?.let { Banner(it, At.colors.danger, icon = AtIcons.TriangleAlert) }
    if (adding || editing != null) {
        val fee = editing
        CourseFeeSheet(
            fee,
            onSave = { name, amount, active ->
                scope.launch {
                    repo.saveCourseFee(
                        fee?.id,
                        buildJsonObject {
                            if (fee == null) {
                                put("course_id", course)
                                put("sort_order", (list.maxOfOrNull { it.sortOrder } ?: 0) + 1)
                            }
                            put("name", name)
                            put("amount", amount)
                            put("is_active", active)
                        }
                    ).onSuccess {
                        adding = false
                        editing = null
                        error = null
                        reload++
                    }.onFailure { error = it.message }
                }
            },
            onDelete = fee?.let { f ->
                {
                    scope.launch {
                        repo.deleteCourseFee(f.id).onSuccess {
                            editing = null
                            reload++
                        }.onFailure { error = it.message }
                    }
                }
            },
            onDismiss = {
                adding = false
                editing = null
            }
        )
    }
}

@Composable
private fun CourseFeeSheet(fee: CourseFee?, onSave: (String, Double, Boolean) -> Unit, onDelete: (() -> Unit)?, onDismiss: () -> Unit) {
    var name by remember { mutableStateOf(fee?.name.orEmpty()) }
    var amount by remember { mutableStateOf(fee?.amount?.roundToLong()?.toString().orEmpty()) }
    var active by remember { mutableStateOf(fee?.isActive ?: true) }
    val v = amount.toDoubleOrNull()
    AtSheet(
        title = stringResource(if (fee == null) S.string.fs_fee_add else S.string.fs_fee_edit),
        onDismiss = onDismiss,
        buttons = {
            if (onDelete != null) {
                OutlinedButton(onClick = onDelete) { Text(stringResource(S.string.fs_remove)) }
            } else {
                OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            }
            Button(enabled = name.isNotBlank() && v != null, onClick = { onSave(name.trim(), v!!, active) }) {
                Text(stringResource(S.string.common_save))
            }
        }
    ) {
        OutlinedTextField(
            value = name,
            onValueChange = { name = it.take(60) },
            label = { Text(stringResource(S.string.fs_fee_name)) },
            placeholder = { Text(stringResource(S.string.fs_fee_name_hint)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        OutlinedTextField(
            value = amount,
            onValueChange = { t -> amount = t.latinDigits().filter { it.isDigit() }.take(9) },
            label = { Text(stringResource(S.string.fee_amount)) },
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
            modifier = Modifier.fillMaxWidth()
        )
        if (fee != null) Toggle(stringResource(S.string.fs_fee_active), active) { active = it }
    }
}

/** Discount requests (§3.9 7.5): approve or say no, with a note. */
@Composable
fun DiscountRequestsScreen(repo: LeadRepository, zone: ZoneId, onOpen: (String) -> Unit, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var q by remember { mutableStateOf<com.sparcleads.atracker.core.model.DiscountQueue?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var busy by remember { mutableStateOf(false) }
    BackHandler(onBack = onBack)
    LaunchedEffect(reload) { repo.discountQueue().onSuccess { q = it }.onFailure { error = it.message } }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.dq_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            val data = q
            if (data == null) {
                if (error ==
                    null
                ) {
                    Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                }
                return@Column
            }
            Text(
                when {
                    data.limit >= 100 -> stringResource(S.string.dq_any)
                    data.limit > 0 -> stringResource(S.string.dq_up_to, data.limit.roundToLong().toInt())
                    else -> stringResource(S.string.dq_ask_only)
                },
                style = At.type.bodySmall,
                color = c.textMuted
            )
            if (data.rows.isEmpty()) {
                EmptyState(stringResource(S.string.dq_none), icon = AtIcons.CircleCheck)
            }
            data.rows.forEach { r ->
                DiscountRequestCard(r, zone, busy, onOpen = { onOpen(r.leadId) }, onAnswer = { approve, note ->
                    busy = true
                    scope.launch {
                        repo.decideDiscount(r.id, approve, note).onSuccess {
                            error = null
                            reload++
                        }.onFailure { error = it.message }
                        busy = false
                    }
                })
            }
        }
    }
}

@Composable
private fun DiscountRequestCard(r: DiscountRequest, zone: ZoneId, busy: Boolean, onOpen: () -> Unit, onAnswer: (Boolean, String?) -> Unit) {
    val c = At.colors
    var note by remember { mutableStateOf("") }
    val pct = if (r.full > 0) (r.amount * 100 / r.full).roundToLong() else 0
    AtCard {
        ListLine(title = r.lead, sub = localName(r.course, r.courseBn), onClick = onOpen)
        Text(
            stringResource(S.string.dq_off, taka(r.amount), r.feeName ?: stringResource(S.string.fee_whole), pct.toInt()),
            style = At.type.name
        )
        Text(
            stringResource(S.string.dq_after, r.percentAfter.roundToLong().toInt(), taka(r.full)),
            style = At.type.bodySmall,
            color = c.textMuted
        )
        Text(
            listOfNotNull(r.reason, r.by, LeadTime.dayTime(r.at, zone)).joinToString(" · "),
            style = At.type.bodySmall,
            color = c.textMuted
        )
        r.note?.let { Text("“$it”", style = At.type.bodySmall) }
        if (r.canApprove || r.canReject) {
            OutlinedTextField(
                value = note,
                onValueChange = { note = it.take(500) },
                placeholder = { Text(stringResource(S.string.dq_note)) },
                modifier = Modifier.fillMaxWidth()
            )
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (r.canReject) {
                    AtButton(
                        stringResource(S.string.dq_no),
                        { onAnswer(false, note.trim().ifEmpty { null }) },
                        Modifier.weight(1f),
                        kind = ButtonKind.Outline,
                        enabled = !busy,
                        compact = true
                    )
                }
                if (r.canApprove) {
                    AtButton(
                        stringResource(S.string.dq_yes),
                        { onAnswer(true, note.trim().ifEmpty { null }) },
                        Modifier.weight(1f),
                        enabled = !busy,
                        compact = true
                    )
                }
            }
        } else {
            Text(stringResource(S.string.fee_d_waiting), style = At.type.bodySmall, color = c.warn.fg)
        }
    }
}
