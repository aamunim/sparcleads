package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.size
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.AcademicYear
import com.sparcleads.atracker.core.model.AdmissionBatch
import com.sparcleads.atracker.core.model.LookupItem
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.OutlinedButton

/** Move a lead that is not admitted to another open year (`set_lead_year`, D273). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun LeadYearSheet(
    leadName: String,
    currentYearId: String?,
    busy: Boolean,
    error: String?,
    loadYears: suspend () -> List<AcademicYear>,
    onSave: (String) -> Unit,
    onDismiss: () -> Unit
) {
    var years by remember { mutableStateOf<List<AcademicYear>?>(null) }
    var pick by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(Unit) { years = loadYears() }
    AtSheet(
        title = stringResource(S.string.yr_title),
        subtitle = leadName,
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy && pick != null && pick != currentYearId, onClick = { pick?.let(onSave) }) {
                Text(stringResource(S.string.common_save))
            }
        }
    ) {
        val list = years?.filter { it.id != currentYearId }
        when {
            list == null -> CircularProgressIndicator(Modifier.size(20.dp))
            list.isEmpty() -> Text(stringResource(S.string.yr_none), style = At.type.bodySmall, color = At.colors.textMuted)
            else -> FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                list.forEach { y ->
                    val tag = if (y.isCurrent) " · " + stringResource(S.string.yr_current) else ""
                    FilterPill(y.label + tag, selected = pick == y.id, onClick = { pick = y.id })
                }
            }
        }
        Text(stringResource(S.string.yr_hint), style = At.type.bodySmall, color = At.colors.textMuted)
        error?.let { Banner(it, At.colors.danger) }
    }
}

/** Move an admitted student to another course, batch or section (`set_admission_placement`, D273). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun PlacementSheet(
    leadName: String,
    place: String,
    yearId: String?,
    courses: List<LookupItem>,
    busy: Boolean,
    error: String?,
    loadBatches: suspend (String, String?) -> List<AdmissionBatch>,
    onSave: (String, String, String?) -> Unit,
    onDismiss: () -> Unit
) {
    var course by remember { mutableStateOf<String?>(null) }
    var batch by remember { mutableStateOf<String?>(null) }
    var section by remember { mutableStateOf<String?>(null) }
    var batches by remember { mutableStateOf<List<AdmissionBatch>?>(null) }
    LaunchedEffect(course) {
        batches = null
        course?.let { batches = loadBatches(it, yearId) }
    }
    val chosen = batches?.firstOrNull { it.id == batch }
    val ready = course != null && chosen != null && (chosen.sections.isEmpty() || section != null)
    AtSheet(
        title = stringResource(S.string.place_title),
        subtitle = leadName,
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy && ready, onClick = {
                val c = course
                val b = batch
                if (c != null && b != null) onSave(c, b, section)
            }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        if (place.isNotEmpty()) Text(stringResource(S.string.place_now, place), style = At.type.body)
        CapText(stringResource(S.string.admit_course))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            courses.filter { it.isActive }.forEach { c ->
                FilterPill(c.displayName(), selected = course == c.id, onClick = {
                    if (course != c.id) {
                        course = c.id
                        batch = null
                        section = null
                    }
                })
            }
        }
        if (course != null) {
            CapText(stringResource(S.string.admit_batch))
            val list = batches
            when {
                list == null -> CircularProgressIndicator(Modifier.size(20.dp))
                list.isEmpty() -> Text(stringResource(S.string.admit_no_batches), style = At.type.bodySmall, color = At.colors.textMuted)
                else -> FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    list.forEach { b ->
                        val tag = if (b.full) " · " + stringResource(S.string.admit_full) else ""
                        FilterPill(b.name + tag, selected = batch == b.id, onClick = {
                            if (batch != b.id) {
                                batch = b.id
                                section = b.sections.singleOrNull()?.id
                            }
                        })
                    }
                }
            }
            chosen?.takeIf { it.sections.isNotEmpty() }?.let { b ->
                CapText(stringResource(S.string.admit_section))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    b.sections.forEach { s -> FilterPill(s.name, selected = section == s.id, onClick = { section = s.id }) }
                }
            }
        }
        Text(stringResource(S.string.place_hint), style = At.type.bodySmall, color = At.colors.textMuted)
        error?.let { Banner(it, At.colors.danger) }
    }
}
