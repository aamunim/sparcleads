package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.model.LeadFilters
import com.sparcleads.atracker.core.model.OwnPick
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.FilterPill

/**
 * The institution's own fields on the filter sheet (D382): the choices of each, days as a range, numbers from – to,
 * and for every field whether it is filled in. A pick of one shape takes the place of another.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun OwnFieldPicks(
    fields: List<FieldDef>,
    picks: Map<String, OwnPick>,
    pickLabel: String,
    onDays: (String?, (String?) -> Unit) -> Unit,
    onChange: (Map<String, OwnPick>) -> Unit
) {
    val bangla = LocalConfiguration.current.locales[0].language == "bn"
    val yes = stringResource(S.string.lfs_own_yes)
    val no = stringResource(S.string.lfs_own_no)
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        fields.forEach { field ->
            val now = picks[field.key] ?: OwnPick()

            fun set(p: OwnPick) = onChange(if (p == OwnPick()) picks - field.key else picks + (field.key to p))

            @Composable
            fun side(value: String, label: Int, modifier: Modifier, change: (String) -> Unit) = OutlinedTextField(
                value,
                change,
                modifier,
                label = { Text(stringResource(label), maxLines = 1) },
                singleLine = true,
                shape = AtShape.control,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal)
            )
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(field.label(bangla), style = At.type.bodySmall, color = At.colors.textMuted)
                if (field.type in OwnPick.NUMBERS) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        side(now.min, S.string.lfs_own_min, Modifier.weight(1f)) { set(OwnPick(min = it, max = now.max)) }
                        side(now.max, S.string.lfs_own_max, Modifier.weight(1f)) { set(OwnPick(min = now.min, max = it)) }
                    }
                }
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (field.type in OwnPick.DAYS) {
                        FilterPill(rangeText(now.days) ?: pickLabel, now.days != null, { onDays(now.days) { set(OwnPick(days = it)) } })
                    }
                    (OwnPick.choices(field) + OwnPick.FILLED + OwnPick.EMPTY).forEach { v ->
                        val text = when {
                            v == OwnPick.FILLED -> stringResource(S.string.lfs_own_filled)
                            v == OwnPick.EMPTY -> stringResource(S.string.lfs_own_empty)
                            field.type == "yes_no" -> if (v == "true") yes else no
                            field.type == "rating" -> "★".repeat(v.toInt())
                            else -> field.options.firstOrNull { it.key == v }?.label(bangla) ?: v
                        }
                        FilterPill(text, v in now.values, { set(OwnPick(values = LeadFilters.toggle(now.values, v))) })
                    }
                }
            }
        }
    }
}
