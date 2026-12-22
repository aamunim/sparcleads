package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.FbOption
import com.sparcleads.atracker.core.model.SavedNumbers
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.TextButton
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.add
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray

/** The lists the save sheet offers; null while they load. */
internal data class SaveChoices(
    val courses: List<FbOption> = emptyList(),
    val sources: List<FbOption> = emptyList(),
    val tags: List<FbOption> = emptyList()
)

/** What every picked number gets when many are saved at once (D337, spec 2.13 13.3). */
@Composable
internal fun SaveNumbersSheet(
    count: Int,
    choices: SaveChoices?,
    /** How many are done while it saves; null when it does not. */
    progress: Int?,
    error: String?,
    onDismiss: () -> Unit,
    onSave: (JsonObject) -> Unit
) {
    var courses by remember(choices != null) { mutableStateOf(choices?.courses?.singleOrNull()?.let { setOf(it.id) }.orEmpty()) }
    var source by remember { mutableStateOf<String?>(null) }
    var rating by remember { mutableStateOf<String?>(null) }
    var tags by remember { mutableStateOf(emptySet<String>()) }
    AtSheet(
        title = stringResource(S.string.phn_save_title, count),
        subtitle = stringResource(S.string.phn_save_sub),
        onDismiss = { if (progress == null) onDismiss() },
        buttons = {
            AtButton(
                if (progress ==
                    null
                ) {
                    stringResource(S.string.phn_make_leads, count)
                } else {
                    stringResource(S.string.phn_saving, progress, count)
                },
                {
                    onSave(
                        buildJsonObject {
                            putJsonArray("course_ids") { courses.forEach { add(it) } }
                            putJsonArray("tag_ids") { tags.forEach { add(it) } }
                            put("source_id", source)
                            put("rating", rating)
                        }
                    )
                },
                Modifier.fillMaxWidth(),
                icon = AtIcons.Save,
                enabled = progress == null && choices != null && (choices.courses.isEmpty() || courses.isNotEmpty())
            )
        }
    ) {
        error?.let { Banner(it, At.colors.danger, icon = AtIcons.TriangleAlert) }
        if (choices != null) {
            SaveNumbersBody(choices, courses, source, rating, tags, { courses = it }, { source = it }, { rating = it }, { tags = it })
        }
    }
}

@Composable
internal fun SaveNumbersBody(
    choices: SaveChoices,
    courses: Set<String>,
    source: String?,
    rating: String?,
    tags: Set<String>,
    onCourses: (Set<String>) -> Unit,
    onSource: (String?) -> Unit,
    onRating: (String?) -> Unit,
    onTags: (Set<String>) -> Unit
) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        if (choices.courses.isNotEmpty()) ManyPick(stringResource(S.string.phn_save_course), choices.courses, courses, onCourses)
        if (choices.sources.isNotEmpty()) {
            OptionPick(stringResource(S.string.gs_source), stringResource(S.string.rating_none), choices.sources, source, onSource)
        }
        OptionPick(
            stringResource(S.string.lead_rating),
            stringResource(S.string.rating_none),
            listOf(
                FbOption("hot", stringResource(S.string.rating_hot)),
                FbOption("warm", stringResource(S.string.rating_warm)),
                FbOption("cold", stringResource(S.string.rating_cold))
            ),
            rating,
            onRating
        )
        if (choices.tags.isNotEmpty()) ManyPick(stringResource(S.string.bulk_tags), choices.tags, tags, onTags)
        Text(stringResource(S.string.phn_save_note), style = At.type.bodySmall, color = At.colors.textMuted)
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ManyPick(title: String, options: List<FbOption>, picked: Set<String>, onChange: (Set<String>) -> Unit) {
    CapText(title)
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        options.forEach { o ->
            FilterPill(o.name, selected = o.id in picked, onClick = { onChange(if (o.id in picked) picked - o.id else picked + o.id) })
        }
    }
}

@Composable
internal fun SavedNumbersDialog(r: SavedNumbers, onUndo: () -> Unit, onDismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(S.string.phn_saved, r.saved.size)) },
        text = {
            Text(
                listOfNotNull(
                    stringResource(S.string.phn_saved_already, r.already).takeIf { r.already > 0 },
                    stringResource(S.string.phn_saved_failed, r.failed, r.error.orEmpty()).takeIf { r.failed > 0 },
                    stringResource(S.string.phn_undo_hint).takeIf { r.saved.isNotEmpty() }
                ).joinToString("\n\n")
            )
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.imp_done)) } },
        dismissButton = {
            if (r.saved.isNotEmpty()) TextButton(onClick = onUndo) { Text(stringResource(S.string.phn_undo)) }
        }
    )
}
