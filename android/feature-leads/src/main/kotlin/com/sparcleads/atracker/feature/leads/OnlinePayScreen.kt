package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.OnlinePay
import com.sparcleads.atracker.core.model.PayAttempt
import com.sparcleads.atracker.core.model.latinDigits
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import java.time.ZoneId
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject

// Settings → Admissions → Online payment (§3.18, D318): the institution's own gateway account.

@Composable
fun OnlinePayScreen(repo: LeadRepository, zone: ZoneId, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    var data by remember { mutableStateOf<OnlinePay?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var reload by remember { mutableIntStateOf(0) }
    var returning by remember { mutableStateOf<PayAttempt?>(null) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(reload) { repo.onlinePay().onSuccess { data = it }.onFailure { error = it.message } }
    fun save(row: JsonObject) {
        busy = true
        error = null
        scope.launch {
            repo.saveOnlinePay(row).onSuccess {
                data = null
                reload++
            }.onFailure { error = it.message }
            busy = false
        }
    }
    AtScreen(stringResource(S.string.opay_title), onBack = onBack, subtitle = stringResource(S.string.opay_sub)) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            error?.let { Banner(it, At.colors.danger, icon = AtIcons.TriangleAlert) }
            val d = data
            if (d == null) {
                if (error == null) Loading()
            } else {
                OnlinePayStatus(d)
                if (d.canEdit) OnlinePayForm(d, busy, ::save)
                OnlinePayRecent(d, zone) { returning = it }
            }
        }
    }
    returning?.let { a ->
        var why by remember { mutableStateOf("") }
        AtSheet(
            title = stringResource(S.string.fref_loose_title, taka(a.amount)),
            subtitle = a.lead,
            onDismiss = { returning = null },
            buttons = {
                OutlinedButton(onClick = { returning = null }) { Text(stringResource(S.string.common_cancel)) }
                Button(enabled = !busy && why.isNotBlank(), onClick = {
                    busy = true
                    error = null
                    scope.launch {
                        repo.feeAttemptRefund(a.id.orEmpty(), why.trim()).onSuccess { reload++ }.onFailure { error = it.message }
                        returning = null
                        busy = false
                    }
                }) { Text(stringResource(S.string.fref_loose)) }
            }
        ) {
            Text(stringResource(S.string.fref_loose_body), style = At.type.bodySmall, color = At.colors.textMuted)
            OutlinedTextField(
                why,
                { why = it.take(300) },
                label = { Text(stringResource(S.string.fee_why_req)) },
                modifier = Modifier.fillMaxWidth()
            )
        }
    }
}

@Composable
internal fun OnlinePayStatus(d: OnlinePay) {
    val c = At.colors
    when {
        !d.moduleOn -> Banner(stringResource(S.string.opay_module_off), c.warn, icon = AtIcons.Info)
        !d.ready -> Banner(stringResource(S.string.opay_not_ready), c.info, icon = AtIcons.Info)
        !d.live -> Banner(stringResource(S.string.opay_testing), c.warn, icon = AtIcons.Info)
        else -> Banner(stringResource(S.string.opay_ready), c.ok, icon = AtIcons.Check)
    }
}

private fun keyLabel(field: String): Int? = when (field) {
    "app_key" -> S.string.opay_k_app_key
    "app_secret" -> S.string.opay_k_app_secret
    "username" -> S.string.opay_k_username
    "password" -> S.string.opay_k_password
    "merchant_id" -> S.string.opay_k_merchant_id
    "public_key" -> S.string.opay_k_public_key
    "private_key" -> S.string.opay_k_private_key
    "store_id" -> S.string.opay_k_store_id
    "store_password" -> S.string.opay_k_store_password
    else -> null
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun OnlinePayForm(d: OnlinePay, busy: Boolean, onSave: (JsonObject) -> Unit) {
    var provider by remember(d) { mutableStateOf(d.provider ?: d.gateways.firstOrNull()?.key) }
    var live by remember(d) { mutableStateOf(d.live) }
    var hours by remember(d) { mutableStateOf(d.linkHours.toString()) }
    val keys = remember(d, provider) { mutableStateMapOf<String, String>() }
    val g = d.gateways.firstOrNull { it.key == provider } ?: return
    val typed = g.fields.count { !keys[it].isNullOrBlank() }
    CapText(stringResource(S.string.opay_company))
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        d.gateways.forEach { x -> FilterPill(x.name, selected = provider == x.key, onClick = { provider = x.key }) }
    }
    Text(
        g.hint?.let { stringResource(S.string.opay_keys_saved, it) } ?: stringResource(S.string.opay_keys_hint, g.name),
        style = At.type.bodySmall,
        color = At.colors.textMuted
    )
    g.fields.forEach { f ->
        OutlinedTextField(
            keys[f].orEmpty(),
            { keys[f] = it.take(MAX_KEY) },
            label = { Text(keyLabel(f)?.let { stringResource(it) } ?: f) },
            singleLine = true,
            visualTransformation = PasswordVisualTransformation(),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
            modifier = Modifier.fillMaxWidth()
        )
    }
    RowGroup(
        rows = listOf {
            SwitchLine(
                stringResource(S.string.opay_live),
                stringResource(if (live) S.string.opay_live_on else S.string.opay_live_off),
                live
            ) { live = it }
        }
    )
    OutlinedTextField(
        hours,
        { v -> hours = v.latinDigits().filter { it.isDigit() }.take(3) },
        label = { Text(stringResource(S.string.opay_hours)) },
        singleLine = true,
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
        modifier = Modifier.fillMaxWidth()
    )
    AtButton(
        stringResource(S.string.common_save),
        {
            onSave(
                buildJsonObject {
                    put("provider", provider)
                    put("label", d.label)
                    put("live", live)
                    put("link_hours", hours.toIntOrNull() ?: d.linkHours)
                    putJsonObject("keys") { g.fields.forEach { f -> keys[f]?.trim()?.takeIf { it.isNotEmpty() }?.let { put(f, it) } } }
                }
            )
        },
        Modifier.fillMaxWidth(),
        icon = AtIcons.Save,
        enabled = !busy && (g.hint != null || typed == g.fields.size)
    )
    if (d.provider != null) {
        AtButton(
            stringResource(S.string.opay_off),
            { onSave(buildJsonObject { put("provider", JsonNull) }) },
            Modifier.fillMaxWidth(),
            kind = ButtonKind.Outline,
            enabled = !busy
        )
        Text(stringResource(S.string.opay_off_hint), style = At.type.bodySmall, color = At.colors.textMuted)
    }
}

private const val MAX_KEY = 4000

private fun refundLabel(status: String): Int = when (status) {
    "done" -> S.string.fref_st_done
    "failed" -> S.string.fref_st_failed
    "unknown" -> S.string.fref_st_unknown
    else -> S.string.fref_st_going
}

@Composable
internal fun OnlinePayRecent(d: OnlinePay, zone: ZoneId, onReturn: (PayAttempt) -> Unit = {}) {
    if (d.recent.isEmpty()) return
    val c = At.colors
    CapText(stringResource(S.string.opay_recent))
    RowGroup(
        rows = d.recent.map<_, @Composable () -> Unit> { a ->
            {
                ListLine(
                    title = a.lead + " · " + taka(a.amount),
                    sub = listOfNotNull(
                        LeadTime.dayTime(a.at, zone),
                        if (a.live) null else stringResource(S.string.opay_test_try),
                        a.refund?.let { stringResource(refundLabel(it.status)) } ?: a.reason
                    ).joinToString(" · ")
                ) {
                    if (a.loose) {
                        AtButton(stringResource(S.string.fref_loose), { onReturn(a) }, kind = ButtonKind.Outline, compact = true)
                        return@ListLine
                    }
                    when (a.status) {
                        "succeeded" -> Pill(stringResource(S.string.plink_paid), c.ok)
                        "failed" -> Pill(stringResource(S.string.opay_failed), c.danger)
                        else -> Pill(stringResource(S.string.plink_open), c.neutral)
                    }
                }
            }
        }
    )
}
