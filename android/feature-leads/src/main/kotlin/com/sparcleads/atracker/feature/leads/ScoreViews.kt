package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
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
import com.sparcleads.atracker.core.ui.TextButton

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

/** The "Admission chance" row of the lead page with "Why ›" (§2.17). */
@Composable
internal fun ScoreRow(lead: Lead) {
    val score = lead.score ?: return
    val band = ScoreBand.of(score) ?: return
    var why by remember { mutableStateOf(false) }
    if (why) {
        AlertDialog(
            onDismissRequest = { why = false },
            title = { Text(stringResource(S.string.score_title) + " · $score") },
            text = { ScoreReasons(lead.scoreReasons.orEmpty()) },
            confirmButton = { TextButton(onClick = { why = false }) { Text("OK") } }
        )
    }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(
                stringResource(S.string.score_title),
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.outline
            )
            Text("$score · " + stringResource(scoreBandLabel(band)))
        }
        TextButton(onClick = { why = true }) { Text(stringResource(S.string.score_why)) }
    }
}

@Composable
private fun ScoreReasons(reasons: List<ScoreReason>) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        when {
            reasons.any { it.key == "admitted" } -> Text(stringResource(S.string.score_admitted))
            reasons.any { it.key == "closed" } -> Text(stringResource(S.string.score_closed))
            reasons.isEmpty() -> Text(stringResource(S.string.score_nothing))
            else -> {
                val plus = reasons.filter { it.points > 0 }
                val minus = reasons.filter { it.points < 0 }
                if (plus.isNotEmpty()) {
                    Text(stringResource(S.string.score_plus), style = MaterialTheme.typography.titleSmall)
                    plus.forEach { Text("+${it.points}  " + stringResource(scoreReasonLabel(it.key))) }
                }
                if (minus.isNotEmpty()) {
                    Text(stringResource(S.string.score_minus), style = MaterialTheme.typography.titleSmall)
                    minus.forEach {
                        Text("${it.points}  " + stringResource(scoreReasonLabel(it.key)), color = MaterialTheme.colorScheme.error)
                    }
                }
            }
        }
        Text(stringResource(S.string.score_explain), style = MaterialTheme.typography.bodySmall)
    }
}
