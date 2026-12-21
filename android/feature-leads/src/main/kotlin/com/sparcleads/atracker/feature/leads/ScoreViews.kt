package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.Lead
import com.sparcleads.atracker.core.model.ScoreBand
import com.sparcleads.atracker.core.model.ScoreReason
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.LinkText
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Tone

internal fun scoreBandLabel(band: ScoreBand) = when (band) {
    ScoreBand.LIKELY -> S.string.score_likely
    ScoreBand.MAYBE -> S.string.score_maybe
    ScoreBand.UNLIKELY -> S.string.score_unlikely
}

internal fun scoreReasonLabel(key: String) = when (key) {
    "visited" -> S.string.score_r_visited
    "visit_planned" -> S.string.score_r_visit_planned
    "fee_talk" -> S.string.score_r_fee_talk
    "answered" -> S.string.score_r_answered
    "interested_stage" -> S.string.score_r_interested_stage
    "ready_stage" -> S.string.score_r_ready_stage
    "referral" -> S.string.score_r_referral
    "hot" -> S.string.score_r_hot
    "cold" -> S.string.score_r_cold
    "silent_7" -> S.string.score_r_silent_7
    "silent_30" -> S.string.score_r_silent_30
    "missed_3" -> S.string.score_r_missed_3
    "wrong_number" -> S.string.score_r_wrong_number
    else -> S.string.score_r_other
}

@Composable
private fun bandTone(band: ScoreBand): Tone = when (band) {
    ScoreBand.LIKELY -> At.colors.ok
    ScoreBand.MAYBE -> At.colors.warn
    ScoreBand.UNLIKELY -> At.colors.neutral
}

/** The score's "Why" sheet: the points behind it (§2.17). */
@Composable
internal fun ScoreWhySheet(lead: Lead, onDismiss: () -> Unit) {
    val score = lead.score ?: return
    val band = ScoreBand.of(score) ?: return
    AtSheet(
        title = stringResource(S.string.score_title) + " · $score",
        onDismiss = onDismiss,
        subtitle = stringResource(scoreBandLabel(band)),
        buttons = { Button(onClick = onDismiss) { Text(stringResource(S.string.common_ok)) } }
    ) { ScoreReasons(lead.scoreReasons.orEmpty()) }
}

/** The "Admission chance" row of the lead page with "Why ›" (§2.17). */
@Composable
internal fun ScoreRow(lead: Lead) {
    val score = lead.score ?: return
    val band = ScoreBand.of(score) ?: return
    var why by remember { mutableStateOf(false) }
    if (why) ScoreWhySheet(lead) { why = false }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            CapText(stringResource(S.string.score_title))
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("$score", style = At.type.title, color = At.colors.text)
                Pill(stringResource(scoreBandLabel(band)), bandTone(band))
            }
        }
        LinkText(stringResource(S.string.score_why), onClick = { why = true }, underline = false)
    }
}

@Composable
private fun PointsLine(points: Int, label: String) {
    val c = At.colors
    Row(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(label, style = At.type.name, color = c.text, modifier = Modifier.weight(1f))
        Text(
            if (points > 0) "+$points" else "−${-points}",
            style = At.type.name,
            color = if (points > 0) c.ok.fg else c.danger.fg
        )
    }
}

@Composable
private fun ScoreReasons(reasons: List<ScoreReason>) {
    val c = At.colors
    when {
        reasons.any { it.key == "admitted" } -> Banner(stringResource(S.string.score_admitted), c.ok, icon = AtIcons.CircleCheck)
        reasons.any { it.key == "closed" } -> Banner(stringResource(S.string.score_closed), c.neutral, icon = AtIcons.Info)
        reasons.isEmpty() -> Banner(stringResource(S.string.score_nothing), c.neutral, icon = AtIcons.Info)
        else -> {
            val plus = reasons.filter { it.points > 0 }
            val minus = reasons.filter { it.points < 0 }
            if (plus.isNotEmpty()) {
                CapText(stringResource(S.string.score_plus))
                RowGroup(
                    rows = plus.map<ScoreReason, @Composable () -> Unit> { r ->
                        { PointsLine(r.points, stringResource(scoreReasonLabel(r.key))) }
                    }
                )
            }
            if (minus.isNotEmpty()) {
                CapText(stringResource(S.string.score_minus))
                RowGroup(
                    rows = minus.map<ScoreReason, @Composable () -> Unit> { r ->
                        { PointsLine(r.points, stringResource(scoreReasonLabel(r.key))) }
                    }
                )
            }
        }
    }
    Text(stringResource(S.string.score_explain), style = At.type.bodySmall, color = c.textMuted)
}
