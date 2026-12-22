package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ListItem
import com.sparcleads.atracker.core.model.PipelinePlan
import com.sparcleads.atracker.core.model.StageLeads
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.RowGroup
import kotlinx.serialization.json.JsonObject

/** A stage about to be switched off ([courseId] null) or taken off a course, with [leads] to move. */
internal data class StageMove(val stage: ListItem, val leads: Int, val courseId: String?, val save: JsonObject? = null)

/** "All courses", then one chip per course (§2.25 A1.2). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun CourseChips(courses: List<ListItem>, picked: String?, onPick: (String?) -> Unit) {
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        FilterChip(picked == null, onClick = { onPick(null) }, label = { Text(stringResource(S.string.stage_all_courses)) })
        courses.forEach { c ->
            FilterChip(picked == c.id, onClick = { onPick(c.id) }, label = { Text(localName(c.name, c.nameBn)) })
        }
    }
}

/** One course's pipeline: every open stage with a switch for whether the course goes through it. */
@Composable
internal fun CourseStages(stages: List<ListItem>, courseId: String, counts: List<StageLeads>, onUse: (ListItem, String, Boolean) -> Unit) {
    val c = At.colors
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        CapText(stringResource(S.string.stage_course_hint))
        RowGroup(
            rows = stages.map<ListItem, @Composable () -> Unit> { stage ->
                {
                    Row(
                        Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        val on = PipelinePlan.uses(stage, courseId)
                        Box(Modifier.size(12.dp).clip(CircleShape).background(stageColor(stage.color) ?: c.textFaint))
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(localName(stage.name, stage.nameBn), style = At.type.name, color = if (on) c.text else c.textMuted)
                            val n = PipelinePlan.leadsIn(counts, stage.id, courseId)
                            if (n > 0) {
                                Text(stringResource(S.string.stage_leads_count, n), style = At.type.bodySmall, color = c.textMuted)
                            }
                        }
                        // the built-in first stage stays on every course, so a new lead always has a place
                        Switch(on, onCheckedChange = { onUse(stage, courseId, it) }, enabled = !stage.isSystem)
                    }
                }
            }
        )
    }
}

/** Where the leads go before the stage is switched off. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun StageMoveSheet(move: StageMove, targets: List<ListItem>, onMove: (String) -> Unit, onDismiss: () -> Unit) {
    var to by remember { mutableStateOf<String?>(null) }
    AtSheet(
        title = stringResource(S.string.stage_move_title),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(onClick = { to?.let(onMove) }, enabled = to != null) { Text(stringResource(S.string.stage_move_button)) }
        }
    ) { StageMoveBody(move, targets, to, onPick = { to = it }) }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun StageMoveBody(move: StageMove, targets: List<ListItem>, picked: String?, onPick: (String) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(stringResource(S.string.stage_move_body, move.leads, localName(move.stage.name, move.stage.nameBn)), style = At.type.body)
        if (targets.isEmpty()) {
            Text(stringResource(S.string.stage_move_none), style = At.type.bodySmall, color = At.colors.danger.fg)
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            targets.forEach { s ->
                FilterChip(picked == s.id, onClick = { onPick(s.id) }, label = { Text(localName(s.name, s.nameBn)) })
            }
        }
        CapText(stringResource(S.string.stage_move_quiet))
    }
}
