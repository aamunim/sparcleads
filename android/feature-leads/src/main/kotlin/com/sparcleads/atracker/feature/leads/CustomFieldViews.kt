package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.CustomFields
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.model.FormSection
import com.sparcleads.atracker.core.model.FormulaFields
import com.sparcleads.atracker.core.model.Lead
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.TextButton
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset
import kotlinx.serialization.json.JsonObject

private fun bangla() = java.util.Locale.getDefault().language == "bn"

/** The message for a custom field problem of [CustomFields.problem]. */
internal fun customProblemText(problem: String): Int = when (problem) {
    "required" -> S.string.cf_err_required
    "number" -> S.string.cf_err_number
    "rating" -> S.string.cf_err_rating
    "phone" -> S.string.cf_err_phone
    "email" -> S.string.cf_err_email
    "url" -> S.string.cf_err_url
    "date" -> S.string.cf_err_date
    else -> S.string.cf_err_long
}

/** The institution's own lead fields in the Add / Edit lead form (D229). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun CustomFieldInputs(
    fields: List<FieldDef>,
    values: Map<String, String>,
    problems: Map<String, String>,
    section: FormSection? = null,
    onChange: (String, String) -> Unit
) {
    val bn = bangla()
    val c = At.colors
    // a titled section of the layout (D255) folds; one with a problem opens
    var open by remember(section) { mutableStateOf(section?.collapsed != true) }
    val hasProblem = fields.any { it.key in problems }
    if (section == null) {
        CapText(stringResource(S.string.cf_section))
    } else {
        Row(
            Modifier.fillMaxWidth().clickable { open = !open }.padding(vertical = 2.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            CapText(section.title(bn), Modifier.weight(1f))
            Icon(
                if (open || hasProblem) AtIcons.ChevronUp else AtIcons.ChevronDown,
                stringResource(if (open || hasProblem) S.string.cf_fold else S.string.cf_unfold),
                tint = c.textMuted
            )
        }
    }
    if (!open && !hasProblem) {
        Text(stringResource(S.string.cf_folded, fields.size), style = At.type.bodySmall, color = c.textMuted)
        return
    }
    AtCard(padding = PaddingValues(16.dp)) {
        fields.forEach { f ->
            val v = values[f.key].orEmpty()
            val problem = problems[f.key]
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(f.label(bn) + if (f.required) " *" else "", style = At.type.label, color = c.text)
                when (f.type) {
                    "yes_no" -> FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        FilterPill(stringResource(S.string.cf_yes), v == "true", { onChange(f.key, if (v == "true") "" else "true") })
                        FilterPill(stringResource(S.string.cf_no), v == "false", { onChange(f.key, if (v == "false") "" else "false") })
                    }
                    "dropdown" -> FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        f.options.forEach { o ->
                            FilterPill(o.label(bn), v == o.key, { onChange(f.key, if (v == o.key) "" else o.key) })
                        }
                    }
                    "multi_select" -> {
                        val picked = v.split(',').filter { it.isNotBlank() }.toSet()
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            f.options.forEach { o ->
                                val on = o.key in picked
                                FilterPill(
                                    o.label(bn),
                                    on,
                                    {
                                        val next = if (on) picked - o.key else picked + o.key
                                        onChange(f.key, f.options.map { it.key }.filter { it in next }.joinToString(","))
                                    },
                                    icon = if (on) AtIcons.Check else null
                                )
                            }
                        }
                    }
                    "rating" -> FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        (1..5).forEach { n ->
                            FilterPill("★".repeat(n), v == "$n", { onChange(f.key, if (v == "$n") "" else "$n") })
                        }
                    }
                    "date" -> DateInput(v, problem != null) { onChange(f.key, it) }
                    else -> OutlinedTextField(
                        value = v,
                        onValueChange = { onChange(f.key, it.take(if (f.type == "long_text") 5000 else 500)) },
                        placeholder = f.help(bn)?.let { h -> { Text(h) } },
                        isError = problem != null,
                        singleLine = f.type != "long_text",
                        minLines = if (f.type == "long_text") 3 else 1,
                        keyboardOptions = KeyboardOptions(
                            keyboardType = when (f.type) {
                                "integer" -> KeyboardType.Number
                                "decimal", "currency" -> KeyboardType.Decimal
                                "phone" -> KeyboardType.Phone
                                "email" -> KeyboardType.Email
                                "url" -> KeyboardType.Uri
                                else -> KeyboardType.Text
                            }
                        ),
                        modifier = Modifier.fillMaxWidth()
                    )
                }
                if (problem != null) {
                    Text(stringResource(customProblemText(problem)), style = At.type.bodySmall, color = c.danger.fg)
                } else if (f.type in setOf("yes_no", "dropdown", "multi_select", "rating", "date")) {
                    f.help(bn)?.let { Text(it, style = At.type.bodySmall, color = c.textMuted) }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun DateInput(value: String, error: Boolean, onPick: (String) -> Unit) {
    var open by remember { mutableStateOf(false) }
    OutlinedTextField(
        value = value,
        onValueChange = {},
        readOnly = true,
        enabled = false,
        isError = error,
        placeholder = { Text(stringResource(S.string.cf_pick_date)) },
        modifier = Modifier.fillMaxWidth().clickable { open = true }
    )
    if (open) {
        val initial = runCatching { LocalDate.parse(value).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli() }.getOrNull()
        val state = rememberDatePickerState(initialSelectedDateMillis = initial)
        DatePickerDialog(
            onDismissRequest = { open = false },
            confirmButton = {
                TextButton(onClick = {
                    state.selectedDateMillis?.let { onPick(Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate().toString()) }
                    open = false
                }) { Text(stringResource(S.string.common_save)) }
            },
            dismissButton = {
                TextButton(onClick = {
                    onPick("")
                    open = false
                }) { Text(stringResource(S.string.cf_clear)) }
            }
        ) { DatePicker(state = state) }
    }
}

/** [custom] of the lead or its student, with the calculated fields worked out (D383). */
internal fun Lead.ownValues(defs: List<FieldDef>, custom: JsonObject, zone: ZoneId): JsonObject =
    FormulaFields.fill(defs, custom, FormulaFields.Facts(name, createdAt, score), zone)

/** "More information" on the lead page (D229): filled fields, and how many are still empty. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun CustomFieldsCard(fields: List<FieldDef>, custom: JsonObject, canEdit: Boolean, title: String? = null, onFill: () -> Unit) {
    val bn = bangla()
    val c = At.colors
    val yes = stringResource(S.string.cf_yes)
    val no = stringResource(S.string.cf_no)
    val active = fields.filter { !it.archived }
    val shown = active.mapNotNull { f -> CustomFields.display(f, custom[f.key], bn, yes, no)?.let { f to it } }
    val empty = active.count { f -> f.editable && shown.none { it.first.key == f.key } }
    if (shown.isEmpty() && (empty == 0 || !canEdit)) return
    CapText(title ?: stringResource(S.string.cf_section))
    AtCard(padding = PaddingValues(16.dp)) {
        shown.forEach { (f, text) ->
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(f.label(bn), style = At.type.caption, color = c.textMuted)
                if (f.type == "multi_select") {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        text.split(", ").forEach { Pill(it, c.neutral, bold = false) }
                    }
                } else {
                    Text(text, style = At.type.body, color = c.text)
                }
            }
        }
        if (canEdit && empty > 0) {
            Text(
                stringResource(S.string.cf_fill, empty),
                style = At.type.label,
                color = c.info.fg,
                modifier = Modifier.clickable(onClick = onFill)
            )
        }
    }
}

/** The chips under the lead's name for fields marked "show on card". */
@Composable
internal fun customChips(fields: List<FieldDef>, custom: JsonObject): List<String> {
    val bn = bangla()
    val yes = stringResource(S.string.cf_yes)
    val no = stringResource(S.string.cf_no)
    return fields.filter { it.showOnCard && !it.archived }.mapNotNull { f ->
        val v = CustomFields.display(f, custom[f.key], bn, yes, no) ?: return@mapNotNull null
        when (f.shownType) {
            "yes_no" -> if (v == yes) f.label(bn) else null
            else -> "${f.label(bn)}: $v"
        }
    }
}
