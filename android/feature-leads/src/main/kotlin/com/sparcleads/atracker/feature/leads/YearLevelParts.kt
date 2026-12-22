package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.AcademicYear
import com.sparcleads.atracker.core.model.YearLevel
import com.sparcleads.atracker.core.model.YearLevelMove
import com.sparcleads.atracker.core.model.YearLevels
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.RowGroup
import kotlinx.coroutines.launch

// Settings → Academic years: years of one level (D328).

/** Each level, the year it uses and how many classes it has. */
@Composable
internal fun YearLevelList(d: YearLevels, onOpen: (YearLevel) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        CapText(stringResource(S.string.ly_title))
        RowGroup(
            rows = d.levels.map<YearLevel, @Composable () -> Unit> { v ->
                {
                    val year = v.year
                    val uses = when {
                        year == null -> stringResource(S.string.ly_no_year)
                        v.own -> stringResource(S.string.ly_own, year)
                        else -> stringResource(S.string.ly_shared, year)
                    }
                    ListLine(
                        title = v.name,
                        sub = uses + " · " + stringResource(S.string.ly_classes, d.coursesOf(v.id).size),
                        onClick = { onOpen(v) }
                    )
                }
            }
        )
        Text(stringResource(S.string.ly_hint), style = At.type.bodySmall, color = At.colors.textMuted)
    }
}

/** For a new year: every level, or one. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun YearLevelPick(d: YearLevels, picked: String?, onPick: (String?) -> Unit) {
    CapText(stringResource(S.string.ly_for))
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        FilterPill(stringResource(S.string.ly_all), selected = picked == null, onClick = { onPick(null) })
        d.levels.forEach { v -> FilterPill(v.name, selected = picked == v.id, onClick = { onPick(v.id) }) }
    }
}

/** The classes to tick for one level; a class of another level says so. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun LevelClasses(d: YearLevels, level: YearLevel, picked: Set<String>, onToggle: (String) -> Unit) {
    if (d.courses.isEmpty()) {
        Text(stringResource(S.string.ly_pick_none), style = At.type.bodySmall, color = At.colors.textMuted)
        return
    }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        d.courses.forEach { c ->
            val other = d.levelName(c.levelId?.takeIf { it != level.id })
            val name = if (other == null) c.name else c.name + " · " + stringResource(S.string.ly_other, other)
            FilterPill(name, selected = c.id in picked, onClick = { onToggle(c.id) })
        }
    }
}

@Composable
internal fun LevelClassesSheet(repo: LeadRepository, d: YearLevels, level: YearLevel, onDone: () -> Unit, onDismiss: () -> Unit) {
    val scope = rememberCoroutineScope()
    var picked by remember { mutableStateOf(d.coursesOf(level.id).map { it.id }.toSet()) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    AtSheet(
        title = stringResource(S.string.ly_pick_title, level.name),
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy, onClick = {
                busy = true
                error = null
                scope.launch {
                    repo.setLevelCourses(level.id, picked).onSuccess { onDone() }.onFailure { error = it.message }
                    busy = false
                }
            }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        Text(stringResource(S.string.ly_pick_hint), style = At.type.bodySmall, color = At.colors.textMuted)
        LevelClasses(d, level, picked, onToggle = { id -> picked = if (id in picked) picked - id else picked + id })
        error?.let { Banner(it, At.colors.danger) }
    }
}

/** Counts first, then moves the level's open leads and empty batches from the shared year into its own. */
@Composable
internal fun MoveLevelSheet(repo: LeadRepository, year: AcademicYear, onDone: () -> Unit, onDismiss: () -> Unit) {
    val scope = rememberCoroutineScope()
    var plan by remember { mutableStateOf<YearLevelMove?>(null) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(year.id) {
        repo.moveLevelYear(year.id, dry = true).onSuccess { plan = it }.onFailure { error = it.message }
    }
    AtSheet(
        title = stringResource(S.string.ly_move),
        subtitle = year.label,
        onDismiss = onDismiss,
        buttons = {
            OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            Button(enabled = !busy && plan?.nothing == false, onClick = {
                busy = true
                error = null
                scope.launch {
                    repo.moveLevelYear(year.id, dry = false).onSuccess { onDone() }.onFailure { error = it.message }
                    busy = false
                }
            }) { Text(stringResource(S.string.ly_move_go)) }
        }
    ) {
        val p = plan
        when {
            p == null -> if (error == null) CircularProgressIndicator(Modifier.size(20.dp))
            p.nothing -> Text(stringResource(S.string.ly_move_none), style = At.type.body)
            else -> Text(stringResource(S.string.ly_move_count, p.leads, p.batches), style = At.type.body)
        }
        error?.let { Banner(it, At.colors.danger) }
    }
}
