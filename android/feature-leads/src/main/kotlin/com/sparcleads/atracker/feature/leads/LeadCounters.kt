package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.LeadFilters
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.Tone

/**
 * The four counters at the top of the Leads list (D282): late calls, today's calls, never called and
 * hot. A tap shows only those leads; a second tap shows all again.
 */
@Composable
internal fun LeadCounterRow(counters: LeadCounters?, filters: LeadFilters, onPick: (LeadFilters) -> Unit, modifier: Modifier = Modifier) {
    val c = At.colors
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        listOf(
            Triple(counters?.late, S.string.lc_late, c.danger) to LeadCounters.LATE,
            Triple(counters?.today, S.string.lc_today, c.warn) to LeadCounters.TODAY,
            Triple(counters?.never, S.string.lc_never, c.info) to LeadCounters.NEVER,
            Triple(counters?.hot, S.string.lc_hot, c.ai) to LeadCounters.HOT
        ).forEach { (look, f) ->
            val (n, label, tone) = look
            CounterTile(n, stringResource(label), tone, filters == f, { onPick(f) }, Modifier.weight(1f))
        }
    }
}

@Composable
private fun CounterTile(n: Int?, label: String, tone: Tone, picked: Boolean, onClick: () -> Unit, modifier: Modifier) {
    val number = n?.let { java.text.NumberFormat.getIntegerInstance().format(it) } ?: "–"
    val a11y = stringResource(S.string.lc_a11y, label, number)
    Column(
        modifier
            .clip(AtShape.tile)
            .background(if (picked) tone.fg else tone.bg)
            .then(if (picked) Modifier else Modifier.border(1.dp, tone.bg, AtShape.tile))
            .clickable(role = Role.Tab, onClick = onClick)
            .semantics(mergeDescendants = true) {
                contentDescription = a11y
                selected = picked
            }
            .padding(vertical = 8.dp, horizontal = 4.dp),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        Text(
            number,
            style = At.type.title.copy(fontSize = 20.sp, lineHeight = 24.sp, fontWeight = FontWeight.Bold),
            color = if (picked) tone.bg else tone.fg
        )
        Text(
            label,
            style = At.type.bodySmall.copy(fontSize = 11.sp, lineHeight = 14.sp),
            color = if (picked) tone.bg else tone.fg,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}
