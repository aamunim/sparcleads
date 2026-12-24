package com.sparcleads.atracker.feature.leads

import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.res.stringResource
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.CustomFields
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.model.FormRules
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.OutlinedButton
import java.time.ZoneId
import kotlinx.serialization.json.JsonObject

// Own fields of students, guardians and payments on the lead page (D258).

/** "Student information" after admission: the student's own values, with Fill / change. */
@Composable
internal fun StudentFieldsCard(vm: LeadPageViewModel, state: LeadPageState, zone: ZoneId) {
    val admitted = state.pipeline.admission?.let { it.admittedAt != null && it.cancelledAt == null } == true
    val student = state.student ?: return
    val defs = state.recordDefs("student")
    if (!admitted || defs.none { !it.archived }) return
    var editing by remember { mutableStateOf(false) }
    val canEdit = student.canEdit && state.detail?.lead?.deletedAt == null
    val lead = state.detail?.lead
    val shown = lead?.ownValues(defs, student.values, zone) ?: student.values
    CustomFieldsCard(defs, shown, canEdit, title = stringResource(S.string.rf_student_title)) { editing = true }
    if (canEdit && student.values.isNotEmpty()) {
        com.sparcleads.atracker.core.ui.TextButton(onClick = { editing = true }) { Text(stringResource(S.string.rf_student_edit)) }
    }
    if (editing) {
        StudentFieldsSheet(
            rules = state.rules("admission"),
            defs = defs,
            values = student.values,
            course = state.pipeline.admission?.courseId,
            busy = state.busy,
            error = state.error,
            onSave = { custom -> vm.saveStudentFields(custom) { editing = false } },
            onDismiss = { editing = false }
        )
    }
}

@Composable
internal fun StudentFieldsSheet(
    rules: FormRules,
    defs: List<FieldDef>,
    values: JsonObject,
    course: String?,
    busy: Boolean,
    error: String?,
    onSave: (JsonObject) -> Unit,
    onDismiss: () -> Unit
) {
    var raw by remember { mutableStateOf(CustomFields.toRaw(values)) }
    val picked = mapOf("course" to listOfNotNull(course))
    val fields = rules.visible(defs, raw, picked)
    val problems = fields.mapNotNull { f -> CustomFields.problem(f, raw[f.key])?.let { f.key to it } }.toMap()
    AtSheet(
        title = stringResource(S.string.rf_student_title),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy && problems.isEmpty(), onClick = { onSave(rules.recordValues(defs, raw, values, picked)) }) {
                Text(stringResource(S.string.common_save))
            }
        }
    ) {
        RecordFieldInputs(rules, fields, raw, problems.filterValues { it != "required" }) { k, v -> raw = raw + (k to v) }
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}

/** A record form's own fields (D259): split into the layout's sections; [fields] are the ones shown now. */
@Composable
internal fun RecordFieldInputs(
    rules: FormRules,
    fields: List<FieldDef>,
    raw: Map<String, String>,
    problems: Map<String, String>,
    onChange: (String, String) -> Unit
) {
    rules.grouped(fields).forEach { (section, group) ->
        CustomFieldInputs(group, raw, problems, section = section, onChange = onChange)
    }
}

/** A payment's own values as "Label: value" lines. */
@Composable
internal fun paymentValueLines(fields: List<FieldDef>, values: JsonObject?): List<String> {
    if (values == null || values.isEmpty()) return emptyList()
    val bn = java.util.Locale.getDefault().language == "bn"
    val yes = stringResource(S.string.cf_yes)
    val no = stringResource(S.string.cf_no)
    return fields.mapNotNull { f -> CustomFields.display(f, values[f.key], bn, yes, no)?.let { "${f.label(bn)}: $it" } }
}
