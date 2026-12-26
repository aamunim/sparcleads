package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.AdmissionPaper
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.PaperRuleDraft
import com.sparcleads.atracker.core.model.latinDigits
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.core.ui.TextButton
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** Settings → Required papers (§3.7 5.3): the list, ↑↓ order, add / change / remove. */
@Composable
fun RequiredPapersScreen(repo: LeadRepository, lookups: Lookups, onBack: () -> Unit) {
    val scope = rememberCoroutineScope()
    var papers by remember { mutableStateOf<List<AdmissionPaper>?>(null) }
    var order by remember { mutableStateOf<List<String>?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var editing by remember { mutableStateOf<AdmissionPaper?>(null) }
    var adding by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    BackHandler(onBack = onBack)
    LaunchedEffect(reload) {
        repo.admissionPapers().onSuccess {
            papers = it
            order = null
        }.onFailure { error = it.message }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.rp_title), onBack = onBack, subtitle = stringResource(S.string.rp_subtitle))
        val all = papers
        val shown = all?.let { list -> order?.mapNotNull { id -> list.firstOrNull { it.id == id } } ?: list }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            when {
                shown == null && error == null -> Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator()
                }
                shown.isNullOrEmpty() -> EmptyState(stringResource(S.string.rp_none), icon = AtIcons.FileText)
                else -> RowGroup(
                    rows = shown.mapIndexed<AdmissionPaper, @Composable () -> Unit> { i, p ->
                        {
                            val scopeText = if (p.courseIds.isEmpty()) {
                                stringResource(S.string.rp_all_courses)
                            } else {
                                p.courseIds.mapNotNull { id ->
                                    lookups.courses.firstOrNull { it.id == id }?.displayName()
                                }.joinToString(", ")
                            }
                            ListLine(
                                title = localName(p.name, p.nameBn),
                                sub = listOfNotNull(scopeText, p.description, if (!p.isActive) stringResource(S.string.rp_off) else null)
                                    .joinToString(" · "),
                                subColor = if (p.isActive) c.textMuted else c.textFaint,
                                onClick = { editing = p }
                            ) {
                                Pill(
                                    stringResource(if (p.isRequired) S.string.rp_required else S.string.papers_optional),
                                    if (p.isRequired) c.info else c.neutral
                                )
                                IconAction(AtIcons.ChevronUp, stringResource(S.string.rp_up), {
                                    val ids = shown.map { it.id }.toMutableList()
                                    ids.add(i - 1, ids.removeAt(i))
                                    order = ids
                                }, enabled = i > 0)
                                IconAction(AtIcons.ChevronDown, stringResource(S.string.rp_down), {
                                    val ids = shown.map { it.id }.toMutableList()
                                    ids.add(i + 1, ids.removeAt(i))
                                    order = ids
                                }, enabled = i < shown.size - 1)
                            }
                        }
                    }
                )
            }
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            Text(stringResource(S.string.rp_hint), style = At.type.bodySmall, color = c.textMuted)
        }
        BottomActionBar {
            if (order != null) {
                AtButton(stringResource(S.string.rp_save_order), {
                    busy = true
                    scope.launch {
                        repo.reorderAdmissionPapers(order!!).onSuccess { reload++ }.onFailure { error = it.message }
                        busy = false
                    }
                }, Modifier.weight(1f), kind = ButtonKind.Tonal, enabled = !busy)
            }
            AtButton(stringResource(S.string.rp_add), { adding = true }, Modifier.weight(1f), icon = AtIcons.Plus)
        }
    }
    if (adding || editing != null) {
        PaperEditSheet(
            paper = editing,
            lookups = lookups,
            save = { row -> repo.saveAdmissionPaper(editing?.id, row).map { } },
            remove = { id -> repo.deleteAdmissionPaper(id) },
            onDone = {
                adding = false
                editing = null
                reload++
            },
            onDismiss = {
                adding = false
                editing = null
            }
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun PaperEditSheet(
    paper: AdmissionPaper?,
    lookups: Lookups,
    save: suspend (kotlinx.serialization.json.JsonObject) -> Result<Unit>,
    remove: suspend (String) -> Result<String>,
    onDone: () -> Unit,
    onDismiss: () -> Unit
) {
    val scope = rememberCoroutineScope()
    var name by remember { mutableStateOf(paper?.name.orEmpty()) }
    var nameBn by remember { mutableStateOf(paper?.nameBn.orEmpty()) }
    var note by remember { mutableStateOf(paper?.description.orEmpty()) }
    var required by remember { mutableStateOf(paper?.isRequired ?: true) }
    var some by remember { mutableStateOf(paper?.courseIds?.isNotEmpty() == true) }
    var courses by remember { mutableStateOf(paper?.courseIds?.toSet() ?: emptySet()) }
    var active by remember { mutableStateOf(paper?.isActive ?: true) }
    var upload by remember { mutableStateOf(PaperRuleDraft.of(paper)) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var confirmRemove by remember { mutableStateOf(false) }
    val errCourses = stringResource(S.string.rp_err_courses)
    val errUpload = mapOf(
        "pair" to stringResource(S.string.rp_err_pair),
        "size" to stringResource(S.string.rp_err_size),
        "kb" to stringResource(S.string.rp_err_kb)
    )
    AtSheet(
        title = stringResource(if (paper == null) S.string.rp_add else S.string.rp_edit),
        onDismiss = onDismiss,
        buttons = {
            if (paper != null) {
                OutlinedButton(enabled = !busy, onClick = { confirmRemove = true }) { Text(stringResource(S.string.rp_remove)) }
            } else {
                OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
            }
            Button(enabled = !busy && name.isNotBlank(), onClick = {
                if (some && courses.isEmpty()) {
                    error = errCourses
                    return@Button
                }
                upload.problem()?.let {
                    error = errUpload[it]
                    return@Button
                }
                busy = true
                error = null
                val row = buildJsonObject {
                    put("name", name.trim())
                    put("name_bn", nameBn.trim().ifEmpty { null })
                    put("description", note.trim().ifEmpty { null })
                    put("is_required", required)
                    put("some_courses", some)
                    put("course_ids", JsonArray(if (some) courses.map { JsonPrimitive(it) } else emptyList()))
                    put("is_active", active)
                    upload.row().forEach { (k, v) -> put(k, v) }
                }
                scope.launch {
                    save(row).onSuccess { onDone() }.onFailure { error = it.message }
                    busy = false
                }
            }) { Text(stringResource(S.string.common_save)) }
        }
    ) {
        OutlinedTextField(
            value = name,
            onValueChange = { name = it.take(60) },
            label = { Text(stringResource(S.string.rp_name)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        OutlinedTextField(
            value = nameBn,
            onValueChange = { nameBn = it.take(60) },
            label = { Text(stringResource(S.string.rp_name_bn)) },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
        )
        OutlinedTextField(
            value = note,
            onValueChange = { note = it.take(300) },
            label = { Text(stringResource(S.string.rp_note)) },
            modifier = Modifier.fillMaxWidth()
        )
        ListLine(
            title = stringResource(S.string.rp_required),
            sub = stringResource(if (required) S.string.rp_required_on else S.string.rp_required_off),
            onClick = { required = !required }
        ) { Switch(checked = required, onCheckedChange = { required = it }) }
        CapText(stringResource(S.string.rp_which_courses))
        Segmented(
            listOf("all" to stringResource(S.string.rp_all_courses), "some" to stringResource(S.string.rp_some_courses)),
            selected = if (some) "some" else "all",
            onSelect = { some = it == "some" }
        )
        if (some) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                lookups.courses.filter { it.isActive }.forEach { course ->
                    FilterPill(course.displayName(), selected = course.id in courses, onClick = {
                        courses = if (course.id in courses) courses - course.id else courses + course.id
                    })
                }
            }
        }
        PaperUploadFields(upload) { upload = it }
        ListLine(
            title = stringResource(S.string.rp_active),
            sub = if (active) null else stringResource(S.string.rp_active_off),
            onClick = { active = !active }
        ) { Switch(checked = active, onCheckedChange = { active = it }) }
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
    if (confirmRemove && paper != null) {
        AlertDialog(
            onDismissRequest = { confirmRemove = false },
            text = { Text(stringResource(S.string.rp_remove_confirm, paper.name)) },
            confirmButton = {
                TextButton(onClick = {
                    confirmRemove = false
                    busy = true
                    scope.launch {
                        remove(paper.id).onSuccess { onDone() }.onFailure { error = it.message }
                        busy = false
                    }
                }) { Text(stringResource(S.string.rp_remove)) }
            },
            dismissButton = { TextButton(onClick = { confirmRemove = false }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
}

/** What may be sent for a paper, and how big (§2.48, D378). */
@Composable
internal fun PaperUploadFields(rule: PaperRuleDraft, onChange: (PaperRuleDraft) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        CapText(stringResource(S.string.rp_upload))
        Segmented(
            listOf(
                "any" to stringResource(S.string.rp_accept_any),
                "image" to stringResource(S.string.rp_accept_image),
                "pdf" to stringResource(S.string.rp_accept_pdf)
            ),
            selected = rule.accept,
            onSelect = { onChange(rule.copy(accept = it)) }
        )
        if (rule.accept != "pdf") {
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                NumberBox(rule.width, S.string.rp_width, 4, Modifier.weight(1f)) { onChange(rule.copy(width = it)) }
                NumberBox(rule.height, S.string.rp_height, 4, Modifier.weight(1f)) { onChange(rule.copy(height = it)) }
            }
            NumberBox(rule.imgKb, S.string.rp_img_kb, 5, Modifier.fillMaxWidth()) { onChange(rule.copy(imgKb = it)) }
        }
        if (rule.accept != "image") {
            NumberBox(rule.pdfKb, S.string.rp_pdf_kb, 5, Modifier.fillMaxWidth()) { onChange(rule.copy(pdfKb = it)) }
        }
        Text(stringResource(S.string.rp_upload_hint), style = At.type.bodySmall, color = At.colors.textMuted)
    }
}

@Composable
private fun NumberBox(value: String, label: Int, digits: Int, modifier: Modifier, onChange: (String) -> Unit) {
    OutlinedTextField(
        value = value,
        onValueChange = { t -> onChange(t.latinDigits().filter { it in '0'..'9' }.take(digits)) },
        label = { Text(stringResource(label)) },
        singleLine = true,
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
        modifier = modifier
    )
}
