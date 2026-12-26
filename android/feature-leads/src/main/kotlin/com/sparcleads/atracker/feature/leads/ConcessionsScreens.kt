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
import com.sparcleads.atracker.core.model.ConcessionOption
import com.sparcleads.atracker.core.model.ConcessionType
import com.sparcleads.atracker.core.model.ConcessionTypes
import com.sparcleads.atracker.core.model.latinDigits
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtTopBar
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
import com.sparcleads.atracker.core.ui.Segmented
import kotlin.math.roundToLong
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

private fun num(v: Double): String = if (v % 1.0 == 0.0) v.roundToLong().toString() else v.toString()

internal fun concessionValue(basis: String, value: Double): String = if (basis == "percent") num(value) + "%" else taka(value)

/** The row `concession_type_save` takes; every field is sent so that off and empty values stick. */
private fun ConcessionType.toRow(): JsonObject = buildJsonObject {
    put("label_en", labelEn)
    put("label_bn", labelBn)
    put("basis", basis)
    put("value", value)
    put("max_amount", maxAmount)
    put("fee_name", feeName)
    put("course_ids", buildJsonArray { courseIds.forEach { add(JsonPrimitive(it)) } })
    put("eligibility_note", eligibilityNote)
    put("paper_id", paperId)
    put("stacking", stacking)
    put("cap_percent", capPercent)
    put("suggest", suggest)
    put("valid_from", validFrom)
    put("valid_to", validTo)
    put("active", active)
}

// ---------------------------------------------------------------- Settings → Concession rules (§3.17)

@Composable
fun ConcessionTypesScreen(repo: LeadRepository, onBack: () -> Unit) {
    var data by remember { mutableStateOf<ConcessionTypes?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var editing by remember { mutableStateOf<ConcessionType?>(null) }
    val scope = rememberCoroutineScope()
    BackHandler(onBack = onBack)
    LaunchedEffect(reload) { repo.concessionTypes().onSuccess { data = it }.onFailure { error = it.message } }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.conc_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Text(stringResource(S.string.conc_hint), style = At.type.bodySmall, color = c.textMuted)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            val d = data
            if (d == null) {
                if (error == null) {
                    Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                }
                return@Column
            }
            RowGroup(
                rows = d.rows.map<ConcessionType, @Composable () -> Unit> { r ->
                    {
                        val bits = listOfNotNull(
                            concessionValue(r.basis, r.value),
                            stringResource(if (r.stacking == "best_only") S.string.conc_best_only else S.string.conc_additive),
                            r.capPercent?.let { stringResource(S.string.conc_cap_x, num(it)) },
                            if (r.used > 0) stringResource(S.string.conc_used, r.used) else null
                        )
                        ListLine(
                            title = localName(r.labelEn, r.labelBn),
                            sub = bits.joinToString(" · "),
                            onClick = if (d.canEdit) ({ editing = r }) else null
                        ) {
                            Switch(checked = r.active, enabled = d.canEdit, onCheckedChange = { on ->
                                scope.launch {
                                    repo.saveConcessionType(r.id, r.copy(active = on).toRow())
                                        .onSuccess { reload++ }
                                        .onFailure { error = it.message }
                                }
                            })
                        }
                    }
                }
            )
            if (d.canEdit) {
                AtButton(stringResource(S.string.conc_add), { editing = ConcessionType(active = true) }, kind = ButtonKind.Tonal)
            }
        }
    }
    val d = data
    editing?.let { r ->
        if (d != null) {
            ConcessionTypeSheet(repo, d, r, onDone = {
                editing = null
                reload++
            }, onDismiss = { editing = null })
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ConcessionTypeSheet(repo: LeadRepository, d: ConcessionTypes, r: ConcessionType, onDone: () -> Unit, onDismiss: () -> Unit) {
    val scope = rememberCoroutineScope()
    var labelEn by remember { mutableStateOf(r.labelEn) }
    var labelBn by remember { mutableStateOf(r.labelBn.orEmpty()) }
    var basis by remember { mutableStateOf(r.basis) }
    var value by remember { mutableStateOf(if (r.value > 0) num(r.value) else "") }
    var max by remember { mutableStateOf(r.maxAmount?.let { num(it) }.orEmpty()) }
    var feeName by remember { mutableStateOf(r.feeName) }
    var courses by remember { mutableStateOf(r.courseIds.toSet()) }
    var note by remember { mutableStateOf(r.eligibilityNote.orEmpty()) }
    var paper by remember { mutableStateOf(r.paperId) }
    var stacking by remember { mutableStateOf(r.stacking) }
    var cap by remember { mutableStateOf(r.capPercent?.let { num(it) }.orEmpty()) }
    var from by remember { mutableStateOf(r.validFrom.orEmpty()) }
    var to by remember { mutableStateOf(r.validTo.orEmpty()) }
    var problem by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    val dateRe = Regex("^\\d{4}-\\d{2}-\\d{2}$")
    val v = value.toDoubleOrNull()
    val ok = labelEn.isNotBlank() && v != null && v > 0 && (basis != "percent" || v <= 100) &&
        (max.isBlank() || max.toDoubleOrNull() != null) && (cap.isBlank() || cap.toDoubleOrNull()?.let { it in 0.01..100.0 } == true) &&
        (from.isBlank() || dateRe.matches(from)) && (to.isBlank() || dateRe.matches(to))
    fun row() = r.copy(
        labelEn = labelEn.trim(),
        labelBn = labelBn.trim().ifEmpty { null },
        basis = basis,
        value = v ?: 0.0,
        maxAmount = if (basis == "percent") max.toDoubleOrNull() else null,
        feeName = feeName,
        courseIds = courses.toList(),
        eligibilityNote = note.trim().ifEmpty { null },
        paperId = paper,
        stacking = stacking,
        capPercent = if (stacking == "additive") cap.toDoubleOrNull() else null,
        validFrom = from.ifBlank { null },
        validTo = to.ifBlank { null }
    ).toRow()
    AtSheet(
        title = if (r.id.isEmpty()) stringResource(S.string.conc_new) else localName(r.labelEn, r.labelBn),
        subtitle = if (r.suggest == "sibling") stringResource(S.string.conc_sibling_auto) else null,
        onDismiss = onDismiss,
        buttons = {
            if (r.id.isNotEmpty() && r.used == 0) {
                OutlinedButton(onClick = {
                    busy = true
                    scope.launch {
                        repo.deleteConcessionType(r.id).onSuccess { onDone() }.onFailure { problem = it.message }
                        busy = false
                    }
                }, enabled = !busy) { Text(stringResource(S.string.conc_delete)) }
            } else {
                OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            }
            Button(enabled = !busy && ok, onClick = {
                busy = true
                scope.launch {
                    repo.saveConcessionType(r.id.ifEmpty { null }, row()).onSuccess { onDone() }.onFailure { problem = it.message }
                    busy = false
                }
            }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        OutlinedTextField(
            value = labelEn,
            onValueChange = { labelEn = it.take(60) },
            label = { Text(stringResource(S.string.conc_name_en)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        OutlinedTextField(
            value = labelBn,
            onValueChange = { labelBn = it.take(60) },
            label = { Text(stringResource(S.string.conc_name_bn)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        Segmented(
            listOf("percent" to stringResource(S.string.fee_in_percent), "fixed" to stringResource(S.string.fee_in_taka)),
            selected = basis,
            onSelect = { basis = it }
        )
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(
                value = value,
                onValueChange = { t -> value = t.latinDigits().filter { it.isDigit() || it == '.' }.take(10) },
                label = { Text(stringResource(if (basis == "percent") S.string.fee_percent else S.string.fee_amount)) },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                modifier = Modifier.weight(1f)
            )
            if (basis == "percent") {
                OutlinedTextField(
                    value = max,
                    onValueChange = { t -> max = t.latinDigits().filter { it.isDigit() || it == '.' }.take(10) },
                    label = { Text(stringResource(S.string.conc_max)) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    modifier = Modifier.weight(1f)
                )
            }
        }
        CapText(stringResource(S.string.fee_discount_on_label))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            FilterPill(stringResource(S.string.fee_whole), selected = feeName == null, onClick = { feeName = null })
            d.feeNames.forEach { n -> FilterPill(n, selected = feeName == n, onClick = { feeName = n }) }
        }
        if (d.courses.isNotEmpty()) {
            CapText(stringResource(S.string.conc_courses))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                d.courses.forEach { co ->
                    FilterPill(localName(co.name, co.nameBn), selected = co.id in courses, onClick = {
                        courses = if (co.id in courses) courses - co.id else courses + co.id
                    })
                }
            }
        }
        OutlinedTextField(
            value = note,
            onValueChange = { note = it.take(200) },
            label = { Text(stringResource(S.string.conc_note)) },
            modifier = Modifier.fillMaxWidth()
        )
        if (d.papers.isNotEmpty()) {
            CapText(stringResource(S.string.conc_paper))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                FilterPill(stringResource(S.string.conc_no_paper), selected = paper == null, onClick = { paper = null })
                d.papers.forEach { p -> FilterPill(localName(p.name, p.nameBn), selected = paper == p.id, onClick = { paper = p.id }) }
            }
        }
        CapText(stringResource(S.string.conc_stacking))
        Segmented(
            listOf("additive" to stringResource(S.string.conc_additive), "best_only" to stringResource(S.string.conc_best_only)),
            selected = stacking,
            onSelect = { stacking = it }
        )
        if (stacking == "additive") {
            OutlinedTextField(
                value = cap,
                onValueChange = { t -> cap = t.latinDigits().filter { it.isDigit() || it == '.' }.take(6) },
                label = { Text(stringResource(S.string.conc_cap)) },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                modifier = Modifier.fillMaxWidth()
            )
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(
                value = from,
                onValueChange = { from = it.latinDigits().take(10) },
                label = { Text(stringResource(S.string.conc_from)) },
                placeholder = { Text("2027-01-01") },
                isError = from.isNotBlank() && !dateRe.matches(from),
                singleLine = true,
                modifier = Modifier.weight(1f)
            )
            OutlinedTextField(
                value = to,
                onValueChange = { to = it.latinDigits().take(10) },
                label = { Text(stringResource(S.string.conc_to)) },
                placeholder = { Text("2027-03-31") },
                isError = to.isNotBlank() && !dateRe.matches(to),
                singleLine = true,
                modifier = Modifier.weight(1f)
            )
        }
        problem?.let { Banner(it, At.colors.danger, icon = AtIcons.TriangleAlert) }
    }
}

/** The concessions part of the discount sheet: suggested first, each with what it gives here or why not. */
@Composable
internal fun ConcessionChoices(options: List<ConcessionOption>, picked: String?, onPick: (String?) -> Unit) {
    if (options.isEmpty()) return
    val c = At.colors
    CapText(stringResource(S.string.conc_section))
    RowGroup(
        rows = options.map<ConcessionOption, @Composable () -> Unit> { o ->
            {
                val usable = o.problem == null && o.amount != null
                ListLine(
                    title = localName(o.labelEn, o.labelBn),
                    sub = o.problem ?: listOfNotNull(
                        o.amount?.let { taka(it) },
                        o.eligibilityNote
                    ).joinToString(" · "),
                    subColor = if (o.problem != null) {
                        c.textMuted
                    } else if (picked == o.id) {
                        c.ok.fg
                    } else {
                        c.textMuted
                    },
                    onClick = if (usable) ({ onPick(if (picked == o.id) null else o.id) }) else null
                ) {
                    if (o.suggested) Pill(stringResource(S.string.conc_suggested), c.ok)
                    if (picked == o.id) Pill("✓", c.info)
                }
            }
        }
    )
}
