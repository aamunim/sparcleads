package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Checkbox
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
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
import com.sparcleads.atracker.core.model.Department
import com.sparcleads.atracker.core.model.LevelName
import com.sparcleads.atracker.core.model.MessageDates
import com.sparcleads.atracker.core.model.StructBranch
import com.sparcleads.atracker.core.model.StructClass
import com.sparcleads.atracker.core.model.StructCopyResult
import com.sparcleads.atracker.core.model.StructSection
import com.sparcleads.atracker.core.model.Structure
import com.sparcleads.atracker.core.model.StructurePresets
import com.sparcleads.atracker.core.model.StructureSettings
import com.sparcleads.atracker.core.model.latinDigits
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Avatar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.PillLink
import com.sparcleads.atracker.core.ui.RowGroup
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject

// Settings → Structure (D288): branch → department → class → section as a tree, the department,
// class and section sheets, copying a branch's structure to another branch, and the level names.

private fun bangla() = java.util.Locale.getDefault().language == "bn"

private fun num(v: Int) = if (bangla()) MessageDates.bnDigits(v.toString()) else v.toString()

private fun List<LevelName>.word(key: String): String =
    firstOrNull { it.key == key }?.let { if (bangla()) it.bn else it.en } ?: key.removePrefix("term.")

/** Which sheet is open on the Structure screen. */
private sealed interface StructSheet {
    data class Dept(val dept: Department?) : StructSheet

    data class Cls(val cls: StructClass?, val departmentId: String?) : StructSheet

    data class Sec(val cls: StructClass, val section: StructSection?) : StructSheet

    data object Copy : StructSheet
}

@Composable
fun StructureScreen(repo: LeadRepository, onBack: () -> Unit) {
    var names by remember { mutableStateOf(false) }
    if (names) {
        StructureNamesScreen(repo, onBack = { names = false })
        return
    }
    BackHandler(onBack = onBack)
    var data by remember { mutableStateOf<Structure?>(null) }
    var levels by remember { mutableStateOf(StructurePresets.fromTerms(emptyMap())) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var tries by remember { mutableIntStateOf(0) }
    var picked by remember { mutableStateOf<String?>(null) }
    var pickedOnce by remember { mutableStateOf(false) }
    var sheet by remember { mutableStateOf<StructSheet?>(null) }
    var busy by remember { mutableStateOf(false) }
    var sheetError by remember { mutableStateOf<String?>(null) }
    var copyTo by remember { mutableStateOf<String?>(null) }
    var copySeats by remember { mutableStateOf(false) }
    var copyFees by remember { mutableStateOf(true) }
    var copyPreview by remember { mutableStateOf<StructCopyResult?>(null) }
    var done by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tries) {
        repo.structure().onSuccess { s ->
            data = s
            loadError = null
            if (!pickedOnce) {
                picked = s.branches.firstOrNull { it.active }?.id
                pickedOnce = true
            }
        }.onFailure { loadError = it.message }
        repo.terms().onSuccess { levels = StructurePresets.fromTerms(it) }
    }
    LaunchedEffect(sheet, copyTo, copySeats, copyFees) {
        copyPreview = null
        val from = picked
        val to = copyTo
        if (sheet == StructSheet.Copy && from != null && to != null) {
            repo.structureCopy(from, to, copySeats, copyFees, preview = true)
                .onSuccess { copyPreview = it }
                .onFailure { sheetError = it.message }
        }
    }
    fun close() {
        sheet = null
        sheetError = null
    }
    fun act(block: suspend () -> Result<*>, after: () -> Unit = {}) {
        busy = true
        sheetError = null
        scope.launch {
            block().onSuccess {
                close()
                after()
                tries++
            }.onFailure { sheetError = it.message }
            busy = false
        }
    }
    fun show(s: StructSheet) {
        sheetError = null
        done = null
        sheet = s
    }
    StructureBody(
        data = data,
        levels = levels,
        picked = picked,
        loadError = loadError,
        done = done,
        onPick = { picked = it },
        onAddDept = { show(StructSheet.Dept(null)) },
        onEditDept = { show(StructSheet.Dept(it)) },
        onAddClass = { show(StructSheet.Cls(null, it)) },
        onEditClass = { show(StructSheet.Cls(it, it.departmentId)) },
        onAddSection = { show(StructSheet.Sec(it, null)) },
        onEditSection = { c, s -> show(StructSheet.Sec(c, s)) },
        onCopy = {
            copyTo = data?.branches?.firstOrNull { it.active && it.id != picked }?.id
            show(StructSheet.Copy)
        },
        onNames = { names = true },
        onRetry = {
            loadError = null
            tries++
        },
        onBack = onBack
    )
    val s = data ?: return
    when (val cur = sheet) {
        is StructSheet.Dept -> DepartmentSheet(
            dept = cur.dept,
            levels = levels,
            busy = busy,
            error = sheetError,
            onSave = { name, code, active, classes ->
                act({
                    repo.departmentSave(
                        cur.dept?.id,
                        cur.dept.let { d ->
                            if (d !=
                                null
                            ) {
                                d.branchId
                            } else {
                                picked
                            }
                        },
                        name,
                        code,
                        active,
                        classes
                    )
                })
            },
            onDismiss = ::close
        )
        is StructSheet.Cls -> ClassSheet(
            cls = cur.cls,
            departmentId = cur.departmentId,
            departments = if (s.settings.useDepartments) {
                s.departmentsIn(
                    cur.cls.let { k ->
                        if (k !=
                            null
                        ) {
                            k.branchId
                        } else {
                            picked
                        }
                    }
                )
            } else {
                emptyList()
            },
            levels = levels,
            busy = busy,
            error = sheetError,
            onSave = { name, dept, active ->
                act({ repo.classSave(cur.cls?.id, name, cur.cls.let { k -> if (k != null) k.branchId else picked }, dept, active) })
            },
            onDismiss = ::close
        )
        is StructSheet.Sec -> SectionSheet(
            cls = cur.cls,
            section = cur.section,
            levels = levels,
            busy = busy,
            error = sheetError,
            onSave = { name, active, seats ->
                act({
                    repo.classSectionSave(cur.section?.id, cur.cls.id, name, active).mapCatching { id ->
                        if (seats != cur.section?.seats) repo.sectionSetSeats(id, seats).getOrThrow()
                    }
                })
            },
            onDismiss = ::close
        )
        StructSheet.Copy -> CopySheet(
            from = s.branch(picked),
            targets = s.branches.filter { it.active && it.id != picked },
            to = copyTo,
            seats = copySeats,
            fees = copyFees,
            preview = copyPreview,
            levels = levels,
            busy = busy,
            error = sheetError,
            onTo = { copyTo = it },
            onSeats = { copySeats = it },
            onFees = { copyFees = it },
            onApply = {
                val from = picked
                val to = copyTo
                if (from != null && to != null) {
                    act({ repo.structureCopy(from, to, copySeats, copyFees, preview = false) }) {
                        done = s.branch(to)?.name
                    }
                }
            },
            onDismiss = ::close
        )
        null -> Unit
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun StructureBody(
    data: Structure?,
    levels: List<LevelName>,
    picked: String?,
    loadError: String?,
    done: String? = null,
    onPick: (String?) -> Unit,
    onAddDept: () -> Unit,
    onEditDept: (Department) -> Unit,
    onAddClass: (String?) -> Unit,
    onEditClass: (StructClass) -> Unit,
    onAddSection: (StructClass) -> Unit,
    onEditSection: (StructClass, StructSection) -> Unit,
    onCopy: () -> Unit,
    onNames: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    val wBranch = levels.word("term.branch")
    val wDept = levels.word("term.department")
    val wClass = levels.word("term.course")
    val wSection = levels.word("term.section")
    val sub = data?.let { d ->
        val n = d.counts(null, all = true)
        listOfNotNull(
            stringResource(S.string.st_count, num(n.branches), wBranch),
            if (d.settings.useDepartments) stringResource(S.string.st_count, num(n.departments), wDept) else null,
            stringResource(S.string.st_count, num(n.classes), wClass),
            stringResource(S.string.st_count, num(n.sections), wSection)
        ).joinToString(" · ")
    }
    val activeBranches = data?.branches?.filter { it.active }.orEmpty()
    AtScreen(
        stringResource(S.string.st_title),
        onBack = onBack,
        subtitle = sub,
        bottomBar = data?.let {
            {
                BottomActionBar {
                    AtButton(
                        stringResource(S.string.st_copy_btn, wBranch),
                        onCopy,
                        Modifier.weight(1f),
                        kind = ButtonKind.Outline,
                        icon = AtIcons.Copy,
                        enabled = picked != null && activeBranches.size > 1
                    )
                    AtButton(
                        stringResource(S.string.st_names_btn),
                        onNames,
                        Modifier.weight(1f),
                        kind = ButtonKind.Tonal,
                        icon = AtIcons.SlidersHorizontal
                    )
                }
            }
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) LoadFailed(loadError, onRetry)
            if (data == null && loadError == null) Loading()
            if (data == null) return@Column
            if (done != null) {
                Banner(stringResource(S.string.st_copy_done, done), c.ok, icon = AtIcons.CircleCheck)
            }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                activeBranches.forEach { b -> FilterPill(b.name, picked == b.id, { onPick(b.id) }) }
                FilterPill(stringResource(S.string.st_all_branches, wBranch), picked == null, { onPick(null) })
            }
            if (activeBranches.isEmpty()) {
                Banner(stringResource(S.string.st_no_branches, wBranch), c.info, icon = AtIcons.Info)
            }
            BranchHead(data, data.branch(picked), levels)
            val classesHere = data.classes.filter { it.branchId == picked }
            if (data.settings.useDepartments) {
                val depts = data.departmentsIn(picked)
                depts.forEach { d ->
                    DeptCard(
                        d,
                        data.classesIn(
                            picked,
                            d.id
                        ),
                        data, levels, onEditDept, onAddClass, onEditClass, onAddSection, onEditSection
                    )
                }
                val loose = classesHere.filter { it.departmentId == null }
                if (loose.isNotEmpty() || depts.isEmpty()) {
                    ClassGroup(
                        stringResource(S.string.st_no_dept, wDept),
                        null,
                        loose,
                        data,
                        levels,
                        onAddClass,
                        onEditClass,
                        onAddSection,
                        onEditSection
                    )
                }
                AtButton(stringResource(S.string.st_add_word, wDept), onAddDept, kind = ButtonKind.Tonal)
            } else {
                ClassGroup(wClass, null, classesHere, data, levels, onAddClass, onEditClass, onAddSection, onEditSection)
                val hidden = data.departments.count { it.branchId == picked }
                if (hidden > 0) {
                    Text(stringResource(S.string.st_depts_hidden, num(hidden), wDept), style = At.type.bodySmall, color = c.textMuted)
                }
            }
            if (picked != null && data.classes.any { it.branchId == null }) {
                Text(stringResource(S.string.st_shared_note, wClass, wBranch), style = At.type.bodySmall, color = c.textMuted)
            }
        }
    }
}

@Composable
private fun BranchHead(data: Structure, branch: StructBranch?, levels: List<LevelName>) {
    val c = At.colors
    val wBranch = levels.word("term.branch")
    val n = data.counts(branch?.id)
    val name = branch?.name ?: stringResource(S.string.st_all_branches, wBranch)
    AtCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Avatar(name, size = 40.dp)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(name, style = At.type.name, color = c.text)
                val bits = listOfNotNull(
                    if (branch == null) stringResource(S.string.st_shared_sub, wBranch) else wBranch,
                    branch?.code,
                    if (data.settings.useDepartments) {
                        stringResource(S.string.st_count, num(n.departments), levels.word("term.department"))
                    } else {
                        null
                    },
                    stringResource(S.string.st_count, num(n.classes), levels.word("term.course"))
                )
                Text(bits.joinToString(" · "), style = At.type.bodySmall, color = c.textMuted)
            }
        }
    }
}

@Composable
private fun DeptCard(
    d: Department,
    classes: List<StructClass>,
    data: Structure,
    levels: List<LevelName>,
    onEdit: (Department) -> Unit,
    onAddClass: (String?) -> Unit,
    onEditClass: (StructClass) -> Unit,
    onAddSection: (StructClass) -> Unit,
    onEditSection: (StructClass, StructSection) -> Unit
) {
    ClassGroup(d.name, d, classes, data, levels, onAddClass, onEditClass, onAddSection, onEditSection, onEditDept = { onEdit(d) })
}

@Composable
private fun ClassGroup(
    title: String,
    dept: Department?,
    classes: List<StructClass>,
    data: Structure,
    levels: List<LevelName>,
    onAddClass: (String?) -> Unit,
    onEditClass: (StructClass) -> Unit,
    onAddSection: (StructClass) -> Unit,
    onEditSection: (StructClass, StructSection) -> Unit,
    onEditDept: (() -> Unit)? = null
) {
    val c = At.colors
    AtCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(title, style = At.type.heading, color = if (dept?.active == false) c.textMuted else c.text)
                Text(
                    listOfNotNull(
                        dept?.let { levels.word("term.department") },
                        dept?.code,
                        stringResource(S.string.st_count, num(classes.size), levels.word("term.course"))
                    ).joinToString(" · "),
                    style = At.type.caption,
                    color = c.textMuted
                )
            }
            if (dept?.active == false) Pill(stringResource(S.string.st_off), c.neutral)
            if (onEditDept != null) {
                IconButton(onClick = onEditDept) {
                    Icon(AtIcons.Pencil, stringResource(S.string.st_edit_word, title), tint = c.textMuted, modifier = Modifier.size(18.dp))
                }
            }
        }
        Column(Modifier.padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (classes.isEmpty()) {
                Text(stringResource(S.string.st_none_yet, levels.word("term.course")), style = At.type.bodySmall, color = c.textFaint)
            }
            classes.forEach { cl ->
                ClassLine(cl, data.sectionsOf(cl.id), data.settings.showBatches, levels, onEditClass, onAddSection, onEditSection)
            }
            PillLink(stringResource(S.string.st_add_word, levels.word("term.course")), { onAddClass(dept?.id) }, chevron = false)
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun ClassLine(
    cl: StructClass,
    sections: List<StructSection>,
    showBatches: Boolean,
    levels: List<LevelName>,
    onEdit: (StructClass) -> Unit,
    onAddSection: (StructClass) -> Unit,
    onEditSection: (StructClass, StructSection) -> Unit
) {
    val c = At.colors
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(
            Modifier.fillMaxWidth().clickable { onEdit(cl) },
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Text(cl.label(bangla()), style = At.type.name, color = if (cl.active) c.text else c.textMuted, modifier = Modifier.weight(1f))
            if (!cl.active) Pill(stringResource(S.string.st_off), c.neutral)
            val seats = cl.seats
            Text(
                if (seats != null && seats > 0) {
                    stringResource(S.string.st_seats, num(cl.taken), num(seats))
                } else {
                    stringResource(S.string.st_taken, num(cl.taken))
                },
                style = At.type.caption,
                color = if (seats != null && seats > 0 && cl.taken >= seats) c.danger.fg else c.textMuted
            )
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            sections.forEach { s ->
                val label = listOfNotNull(
                    if (showBatches && cl.batches > 1) s.batchName else null,
                    s.name,
                    s.seats?.let { "${num(s.taken)}/${num(it)}" } ?: num(s.taken)
                ).joinToString(" · ")
                Pill(
                    label,
                    when {
                        !s.active -> c.neutral
                        s.full -> c.danger
                        else -> c.info
                    },
                    Modifier.clickable { onEditSection(cl, s) },
                    bold = false
                )
            }
            PillLink(stringResource(S.string.st_add_short, levels.word("term.section")), { onAddSection(cl) }, chevron = false)
        }
    }
}

// ------------------------------------------------------------------------------------------- Sheets

@Composable
private fun SheetField(
    label: String,
    value: String,
    onChange: (String) -> Unit,
    hint: String? = null,
    error: Boolean = false,
    lines: Int = 1,
    number: Boolean = false
) {
    OutlinedTextField(
        value,
        onChange,
        Modifier.fillMaxWidth(),
        label = { Text(label) },
        supportingText = hint?.let { { Text(it) } },
        isError = error,
        keyboardOptions = if (number) KeyboardOptions(keyboardType = KeyboardType.Number) else KeyboardOptions.Default,
        singleLine = lines == 1,
        minLines = lines
    )
}

@Composable
private fun ActiveLine(title: String, on: Boolean, onChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(title, style = At.type.body, color = At.colors.text, modifier = Modifier.weight(1f))
        Switch(on, onCheckedChange = onChange)
    }
}

@Composable
fun DepartmentSheet(
    dept: Department?,
    levels: List<LevelName>,
    busy: Boolean,
    error: String?,
    onSave: (String, String?, Boolean, List<String>) -> Unit,
    onDismiss: () -> Unit
) {
    val wDept = levels.word("term.department")
    val wClass = levels.word("term.course")
    var name by remember(dept) { mutableStateOf(dept?.name.orEmpty()) }
    var code by remember(dept) { mutableStateOf(dept?.code.orEmpty()) }
    var active by remember(dept) { mutableStateOf(dept?.active ?: true) }
    var classes by remember(dept) { mutableStateOf("") }
    val codeOk = Structure.code(code) != null
    val newClasses = Structure.splitNames(classes)
    AtSheet(
        stringResource(if (dept == null) S.string.st_new_word else S.string.st_edit_word, wDept),
        onDismiss = onDismiss,
        buttons = {
            AtButton(
                if (newClasses.isEmpty()) {
                    stringResource(S.string.common_save)
                } else {
                    stringResource(S.string.st_save_with, num(newClasses.size), wClass)
                },
                { onSave(name.trim(), Structure.code(code)?.ifEmpty { null }, active, newClasses) },
                enabled = !busy && name.isNotBlank() && codeOk
            )
        }
    ) {
        SheetField(stringResource(S.string.st_name), name, { name = it.take(80) })
        SheetField(stringResource(S.string.st_code), code, {
            code = it.uppercase().take(12)
        }, stringResource(S.string.st_code_hint), !codeOk)
        SheetField(
            stringResource(S.string.st_classes_now, wClass),
            classes,
            { classes = it.take(600) },
            stringResource(S.string.st_classes_hint, wClass),
            lines = 2
        )
        if (dept != null) ActiveLine(stringResource(S.string.st_active), active) { active = it }
        if (error != null) Banner(error, At.colors.danger, icon = AtIcons.TriangleAlert)
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ClassSheet(
    cls: StructClass?,
    departmentId: String?,
    departments: List<Department>,
    levels: List<LevelName>,
    busy: Boolean,
    error: String?,
    onSave: (String, String?, Boolean) -> Unit,
    onDismiss: () -> Unit
) {
    val wClass = levels.word("term.course")
    var name by remember(cls) { mutableStateOf(cls?.name.orEmpty()) }
    var dept by remember(cls, departmentId) { mutableStateOf(departmentId) }
    var active by remember(cls) { mutableStateOf(cls?.active ?: true) }
    AtSheet(
        stringResource(if (cls == null) S.string.st_new_word else S.string.st_edit_word, wClass),
        onDismiss = onDismiss,
        subtitle = if (cls == null) stringResource(S.string.st_class_new_note, levels.word("term.section")) else null,
        buttons = {
            AtButton(stringResource(S.string.common_save), { onSave(name.trim(), dept, active) }, enabled = !busy && name.isNotBlank())
        }
    ) {
        SheetField(stringResource(S.string.st_name), name, { name = it.take(120) })
        if (departments.isNotEmpty()) {
            CapText(levels.word("term.department"))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                departments.filter { it.active || it.id == dept }.forEach { d -> FilterPill(d.name, dept == d.id, { dept = d.id }) }
                FilterPill(stringResource(S.string.st_none), dept == null, { dept = null })
            }
        }
        if (cls != null) ActiveLine(stringResource(S.string.st_active), active) { active = it }
        if (error != null) Banner(error, At.colors.danger, icon = AtIcons.TriangleAlert)
    }
}

@Composable
fun SectionSheet(
    cls: StructClass,
    section: StructSection?,
    levels: List<LevelName>,
    busy: Boolean,
    error: String?,
    onSave: (String, Boolean, Int?) -> Unit,
    onDismiss: () -> Unit
) {
    val wSection = levels.word("term.section")
    var name by remember(section) { mutableStateOf(section?.name.orEmpty()) }
    var active by remember(section) { mutableStateOf(section?.active ?: true) }
    var seats by remember(section) { mutableStateOf(section?.seats?.toString().orEmpty()) }
    val seatsN = seats.toIntOrNull()
    val seatsBad = seats.isNotEmpty() && (seatsN == null || seatsN !in 1..10000)
    AtSheet(
        stringResource(if (section == null) S.string.st_new_word else S.string.st_edit_word, wSection),
        onDismiss = onDismiss,
        subtitle = cls.label(bangla()),
        buttons = {
            AtButton(
                stringResource(S.string.common_save),
                { onSave(name.trim(), active, seatsN) },
                enabled = !busy && name.isNotBlank() && !seatsBad
            )
        }
    ) {
        SheetField(stringResource(S.string.st_name), name, { name = it.take(40) }, stringResource(S.string.st_section_hint))
        SheetField(
            stringResource(S.string.st_section_seats),
            seats,
            { v -> seats = v.latinDigits().filter { it.isDigit() }.take(5) },
            stringResource(S.string.st_section_seats_hint),
            error = seatsBad,
            number = true
        )
        if (section != null) {
            ActiveLine(stringResource(S.string.st_active), active) { active = it }
            if (section.taken > 0) {
                Text(stringResource(S.string.st_section_taken, num(section.taken)), style = At.type.bodySmall, color = At.colors.textMuted)
            }
        }
        if (error != null) Banner(error, At.colors.danger, icon = AtIcons.TriangleAlert)
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun CopySheet(
    from: StructBranch?,
    targets: List<StructBranch>,
    to: String?,
    seats: Boolean,
    fees: Boolean,
    preview: StructCopyResult?,
    levels: List<LevelName>,
    busy: Boolean,
    error: String?,
    onTo: (String) -> Unit,
    onSeats: (Boolean) -> Unit,
    onFees: (Boolean) -> Unit,
    onApply: () -> Unit,
    onDismiss: () -> Unit
) {
    val c = At.colors
    val wBranch = levels.word("term.branch")
    val wDept = levels.word("term.department")
    val wClass = levels.word("term.course")
    val wSection = levels.word("term.section")
    AtSheet(
        stringResource(S.string.st_copy_title, wBranch),
        onDismiss = onDismiss,
        subtitle = from?.let { stringResource(S.string.st_copy_from, it.name) },
        buttons = {
            AtButton(
                when {
                    preview == null -> stringResource(S.string.st_copy_checking)
                    preview.nothing -> stringResource(S.string.st_copy_nothing_btn)
                    else -> stringResource(
                        S.string.st_copy_go,
                        stringResource(S.string.st_count, num(preview.departments), wDept),
                        stringResource(S.string.st_count, num(preview.classes), wClass)
                    )
                },
                onApply,
                enabled = !busy && preview != null && !preview.nothing
            )
        }
    ) {
        CapText(stringResource(S.string.st_copy_to))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            targets.forEach { b -> FilterPill(b.name, to == b.id, { onTo(b.id) }) }
        }
        CapText(stringResource(S.string.st_copy_what))
        RowGroup(
            rows = listOf(
                { CheckLine(stringResource(S.string.st_copy_structure, wDept, wClass, wSection), true, enabled = false) {} },
                { CheckLine(stringResource(S.string.st_copy_seats), seats) { onSeats(it) } },
                { CheckLine(stringResource(S.string.st_copy_fees), fees) { onFees(it) } }
            )
        )
        if (preview != null) {
            val parts = listOfNotNull(
                stringResource(S.string.st_count, num(preview.departments), wDept),
                stringResource(S.string.st_count, num(preview.classes), wClass),
                stringResource(S.string.st_count, num(preview.sections), wSection),
                if (fees) stringResource(S.string.st_copy_fee_count, num(preview.fees)) else null
            )
            Banner(
                if (preview.nothing) {
                    stringResource(
                        S.string.st_copy_nothing
                    )
                } else {
                    stringResource(S.string.st_copy_preview, parts.joinToString(", "))
                },
                if (preview.nothing) c.neutral else c.info,
                icon = AtIcons.Info
            )
        }
        Text(stringResource(S.string.st_copy_note), style = At.type.bodySmall, color = c.textMuted)
        if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
    }
}

@Composable
private fun CheckLine(title: String, on: Boolean, enabled: Boolean = true, onChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Checkbox(checked = on, onCheckedChange = onChange, enabled = enabled)
        Text(title, style = At.type.body, color = At.colors.text, modifier = Modifier.weight(1f))
    }
}

// ------------------------------------------------------------------------------------------- Level names

@Composable
fun StructureNamesScreen(repo: LeadRepository, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    var cfg by remember { mutableStateOf<StructureSettings?>(null) }
    var savedCfg by remember { mutableStateOf<StructureSettings?>(null) }
    var version by remember { mutableIntStateOf(0) }
    var names by remember { mutableStateOf<List<LevelName>>(emptyList()) }
    var savedNames by remember { mutableStateOf<List<LevelName>>(emptyList()) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var tries by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tries) {
        repo.settings().onSuccess { all ->
            val (v, ver) = all["structure"] ?: (JsonObject(emptyMap()) to 0)
            cfg = StructureSettings.from(v)
            savedCfg = cfg
            version = ver
            loadError = null
        }.onFailure { loadError = it.message }
        repo.terms().onSuccess {
            names = StructurePresets.fromTerms(it)
            savedNames = names
        }.onFailure { loadError = it.message }
    }
    StructureNamesBody(
        cfg = cfg,
        names = names,
        changed = cfg != savedCfg || names != savedNames,
        loadError = loadError,
        error = error,
        saved = saved,
        busy = busy,
        onChange = { c, n ->
            cfg = c
            names = n
            saved = false
            error = null
        },
        onSave = {
            val c = cfg ?: return@StructureNamesBody
            busy = true
            error = null
            scope.launch {
                val r = if (c != savedCfg) repo.setSetting("structure", c.toJson(), version) else Result.success(Unit)
                r.onSuccess {
                    names.filter { it !in savedNames }.forEach { n ->
                        repo.setTerm(n.key, n.en, n.en, n.bn).onFailure { e -> error = e.message }
                    }
                    if (error == null) {
                        saved = true
                        tries++
                    }
                }.onFailure { error = it.message }
                busy = false
            }
        },
        onRetry = {
            loadError = null
            tries++
        },
        onBack = onBack
    )
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun StructureNamesBody(
    cfg: StructureSettings?,
    names: List<LevelName>,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    onChange: (StructureSettings, List<LevelName>) -> Unit,
    onSave: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    val blank = names.any { it.en.isBlank() || it.bn.isBlank() }
    AtScreen(
        stringResource(S.string.st_names_title),
        onBack = onBack,
        subtitle = stringResource(S.string.st_names_sub),
        bottomBar = cfg?.let { { SettingsSaveBar(saved, if (blank) S.string.st_names_blank else null, changed && !busy, onSave) } }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) LoadFailed(loadError, onRetry)
            if (cfg == null && loadError == null) Loading()
            if (cfg == null || names.size < 4) return@Column
            if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
            CapText(stringResource(S.string.st_presets))
            FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                StructurePresets.all.forEach { p ->
                    val on = p.names == names && p.useDepartments == cfg.useDepartments && p.showBatches == cfg.showBatches
                    FilterPill(stringResource(presetLabel(p.key)), on, {
                        onChange(cfg.copy(useDepartments = p.useDepartments, showBatches = p.showBatches), p.names)
                    })
                }
            }
            fun rename(i: Int, n: LevelName) = onChange(cfg, names.toMutableList().also { it[i] = n })
            LevelCard("১", stringResource(S.string.st_level, num(1)), names[0], null) { rename(0, it) }
            LevelCard(
                "২",
                stringResource(S.string.st_level, num(2)),
                names[1],
                cfg.useDepartments,
                onToggle = { onChange(cfg.copy(useDepartments = it), names) }
            ) { rename(1, it) }
            LevelCard("৩", stringResource(S.string.st_level, num(3)), names[2], null) { rename(2, it) }
            AtCard {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(stringResource(S.string.st_batch_level), style = At.type.name, color = c.text)
                        Text(
                            stringResource(if (cfg.showBatches) S.string.st_batch_shown else S.string.st_batch_hidden),
                            style = At.type.bodySmall,
                            color = c.textMuted
                        )
                    }
                    Switch(cfg.showBatches, onCheckedChange = { onChange(cfg.copy(showBatches = it), names) })
                }
            }
            LevelCard("৪", stringResource(S.string.st_level, num(4)), names[3], null) { rename(3, it) }
            AtCard {
                CapText(stringResource(S.string.st_preview))
                val crumbs = listOfNotNull(
                    stringResource(S.string.st_sample_branch),
                    if (cfg.useDepartments) stringResource(S.string.st_sample_dept, if (bangla()) names[1].bn else names[1].en) else null,
                    "${if (bangla()) names[2].bn else names[2].en} ${num(6)}",
                    "${if (bangla()) names[3].bn else names[3].en} A"
                )
                Text(crumbs.joinToString(" › "), style = At.type.name, color = c.text, modifier = Modifier.padding(top = 6.dp))
                Text(stringResource(S.string.st_preview_note), style = At.type.bodySmall, color = c.textMuted)
            }
            if (!cfg.useDepartments) {
                Text(stringResource(S.string.st_level2_off_note), style = At.type.bodySmall, color = c.textMuted)
            }
            RowGroup(
                rows = listOf {
                    SwitchLine(
                        stringResource(S.string.st_staff_many),
                        stringResource(if (cfg.staffManyBranches) S.string.st_staff_many_yes else S.string.st_staff_many_no),
                        cfg.staffManyBranches
                    ) { onChange(cfg.copy(staffManyBranches = it), names) }
                }
            )
        }
    }
}

private fun presetLabel(key: String) = when (key) {
    "school" -> S.string.st_preset_school
    "college" -> S.string.st_preset_college
    "university" -> S.string.st_preset_university
    else -> S.string.st_preset_coaching
}

@Composable
private fun LevelCard(
    badge: String,
    title: String,
    name: LevelName,
    on: Boolean?,
    onToggle: (Boolean) -> Unit = {},
    onRename: (LevelName) -> Unit
) {
    val c = At.colors
    AtCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Avatar(if (bangla()) badge else title.takeLast(1), size = 32.dp, tone = c.info)
            Column(Modifier.weight(1f)) {
                Text(title, style = At.type.caption, color = c.textMuted)
                Text(if (bangla()) name.bn else name.en, style = At.type.name, color = if (on == false) c.textMuted else c.text)
            }
            if (on != null) Switch(on, onCheckedChange = onToggle)
        }
        if (on != false) {
            Row(Modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(
                    name.bn,
                    { onRename(name.copy(bn = it.take(40))) },
                    Modifier.weight(1f),
                    label = { Text(stringResource(S.string.st_name_bn)) },
                    singleLine = true
                )
                OutlinedTextField(
                    name.en,
                    { onRename(name.copy(en = it.take(40))) },
                    Modifier.weight(1f),
                    label = { Text(stringResource(S.string.st_name_en)) },
                    singleLine = true
                )
            }
        }
    }
}
