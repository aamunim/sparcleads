package com.sparcleads.atracker

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.data.TenantRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.InstitutionLevel
import com.sparcleads.atracker.core.model.InstitutionTypes
import com.sparcleads.atracker.core.model.LevelDraft
import com.sparcleads.atracker.core.model.PackInfo
import com.sparcleads.atracker.core.model.PackPreview
import com.sparcleads.atracker.core.model.StructurePresets
import com.sparcleads.atracker.core.model.StructureSettings
import com.sparcleads.atracker.core.model.TypesState
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtShape
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CircleIconButton
import com.sparcleads.atracker.core.ui.EmptyState
import com.sparcleads.atracker.core.ui.NavRow
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.core.ui.TextButton
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject

/** Where a preview was opened from: choosing a preset for a new level, or applying one to a level that exists. */
private sealed interface PreviewOf {
    val packId: String

    data class Draft(val index: Int, override val packId: String) : PreviewOf

    data class Level(val level: InstitutionLevel, override val packId: String) : PreviewOf
}

private enum class Step { List, Pick, Names }

/**
 * Settings → Type & levels (§0.13, §1.30 step 2, D225): the institution's levels with their type and preset,
 * adding levels (pick types, name them, choose a preset or start blank), and previewing and applying a preset.
 * Owners only (`onboarding.manage`). [startPicking] opens straight on the type cards (Home's "Choose your type").
 * [firstRun] is the type step right after creating an institution (D291): it can be skipped, and saving the levels
 * also sets the matching structure ([onStructure]) and goes on to Home.
 */
@Composable
fun InstitutionTypesScreen(
    repo: TenantRepository,
    startPicking: Boolean,
    onBack: () -> Unit,
    firstRun: Boolean = false,
    onStructure: suspend (List<String>) -> Unit = {}
) {
    val scope = rememberCoroutineScope()
    var state by remember { mutableStateOf<TypesState?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var step by remember { mutableStateOf(if (startPicking) Step.Pick else Step.List) }
    val picked = remember { mutableStateListOf<String>() }
    val drafts = remember { mutableStateListOf<LevelDraft>() }
    var preview by remember { mutableStateOf<PreviewOf?>(null) }
    var choosing by remember { mutableStateOf<InstitutionLevel?>(null) }
    var renaming by remember { mutableStateOf<InstitutionLevel?>(null) }
    var busy by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }

    fun reload() {
        scope.launch {
            error = null
            repo.types().onSuccess { state = it }.onFailure { error = it.message }
        }
    }
    LaunchedEffect(Unit) { reload() }

    val typeNames = InstitutionTypes.all.associateWith { stringResource(typeTitle(it)) }
    val savedText = stringResource(S.string.ityp_saved)
    val appliedText = stringResource(S.string.ityp_applied_done)

    fun save(levels: List<LevelDraft>, after: () -> Unit) {
        busy = true
        scope.launch {
            repo.saveLevels(levels).onSuccess {
                state = it
                message = savedText
                after()
            }.onFailure { error = it.message }
            busy = false
        }
    }

    // the preview sits over every step
    preview?.let { p ->
        var loaded by remember(p) { mutableStateOf<PackPreview?>(null) }
        var failed by remember(p) { mutableStateOf<String?>(null) }
        LaunchedEffect(p) {
            repo.previewPack((p as? PreviewOf.Level)?.level?.key, p.packId).onSuccess { loaded = it }.onFailure { failed = it.message }
        }
        PackPreviewScreen(
            preview = loaded,
            error = failed ?: error,
            forDraft = p is PreviewOf.Draft,
            levelName = when (p) {
                is PreviewOf.Draft -> drafts.getOrNull(p.index)?.name
                is PreviewOf.Level -> p.level.name
            },
            busy = busy,
            onConfirm = {
                when (p) {
                    is PreviewOf.Draft -> {
                        drafts.getOrNull(p.index)?.let { drafts[p.index] = it.copy(packId = p.packId) }
                        preview = null
                    }
                    is PreviewOf.Level -> {
                        busy = true
                        scope.launch {
                            repo.applyPack(p.level.key, p.packId).onSuccess { r ->
                                message = appliedText.format(r.modulesAdded, r.stagesAdded, r.fieldsAdded, r.templatesAdded, r.rulesAdded)
                                preview = null
                                reload()
                            }.onFailure { error = it.message }
                            busy = false
                        }
                    }
                }
            },
            onBack = { preview = null }
        )
        return
    }

    val s = state
    when (step) {
        Step.Pick -> {
            val taken = s?.levels?.map { it.type }.orEmpty().toSet()
            TypesPickScreen(
                taken = taken,
                picked = picked,
                ready = s != null,
                onToggle = { t -> if (t in picked) picked.remove(t) else picked.add(t) },
                onNext = {
                    val keys = s?.levels?.map { it.key }.orEmpty().toMutableList()
                    drafts.clear()
                    InstitutionTypes.all.filter { it in picked }.forEach { t ->
                        val key = InstitutionTypes.newKey(t, keys)
                        keys += key
                        val pack = InstitutionTypes.packFor(t).takeIf { id -> s?.packs.orEmpty().any { it.packId == id } }
                        drafts += LevelDraft(key, t, typeNames.getValue(t), pack)
                    }
                    step = Step.Names
                },
                onBack = {
                    picked.clear()
                    if (firstRun || s?.levels.isNullOrEmpty()) onBack() else step = Step.List
                },
                onSkip = if (firstRun) onBack else null
            )
            return
        }
        Step.Names -> {
            LevelNamesScreen(
                drafts = drafts,
                typeNames = typeNames,
                packs = s?.packs.orEmpty(),
                error = error,
                busy = busy,
                summary = { id -> repo.previewPack(null, id).getOrNull() },
                onPreview = { i -> drafts[i].packId?.let { preview = PreviewOf.Draft(i, it) } },
                onSave = {
                    save(InstitutionTypes.keep(s?.levels.orEmpty()) + drafts) {
                        if (firstRun) {
                            val types = drafts.map { it.type }
                            busy = true
                            scope.launch {
                                onStructure(types)
                                busy = false
                                onBack()
                            }
                        } else {
                            picked.clear()
                            drafts.clear()
                            step = Step.List
                        }
                    }
                },
                onBack = { step = Step.Pick }
            )
            return
        }
        Step.List -> Unit
    }

    TypesListScreen(
        state = s,
        error = error,
        message = message,
        onRetry = ::reload,
        onRename = { renaming = it },
        onPreset = { level, id -> preview = PreviewOf.Level(level, id) },
        onChoose = { choosing = it },
        onAdd = { step = Step.Pick },
        onBack = onBack
    )

    choosing?.let { level ->
        ChoosePreset(level, typeNames[level.type] ?: level.type, s?.packs.orEmpty(), onPick = { id ->
            choosing = null
            preview = PreviewOf.Level(level, id)
        }, onDismiss = { choosing = null })
    }
    renaming?.let { level ->
        RenameLevel(level, busy, onSave = { name ->
            val levels = InstitutionTypes.keep(s?.levels.orEmpty()).map { if (it.key == level.key) it.copy(name = name) else it }
            save(levels) { renaming = null }
        }, onDismiss = { renaming = null })
    }
}

/** The Settings page: every level with its type and preset, and "Add a level" (mockup "Settings → ধরন ও লেভেল"). */
@Composable
internal fun TypesListScreen(
    state: TypesState?,
    error: String?,
    message: String?,
    onRetry: () -> Unit,
    onRename: (InstitutionLevel) -> Unit,
    onPreset: (InstitutionLevel, String) -> Unit,
    onChoose: (InstitutionLevel) -> Unit,
    onAdd: () -> Unit,
    onBack: () -> Unit
) {
    val s = state
    val typeNames = InstitutionTypes.all.associateWith { stringResource(typeTitle(it)) }
    BackHandler(onBack = onBack)
    AtScreen(stringResource(S.string.ityp_title), onBack = onBack, subtitle = stringResource(S.string.ityp_subtitle)) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            message?.let { Banner(it, At.colors.ok, icon = AtIcons.CircleCheck) }
            error?.let {
                Banner(
                    it,
                    At.colors.danger,
                    icon = AtIcons.TriangleAlert,
                    action = stringResource(S.string.common_retry),
                    onAction = onRetry
                )
            }
            when {
                s == null && error == null -> Box(Modifier.fillMaxWidth().padding(32.dp), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator()
                }
                s != null && s.levels.isEmpty() -> EmptyState(
                    stringResource(S.string.home_type_title),
                    body = stringResource(S.string.home_type_body),
                    icon = AtIcons.Layers,
                    action = stringResource(S.string.home_type_go),
                    onAction = onAdd
                )
                s != null -> {
                    s.levels.forEach { level ->
                        LevelCard(
                            level = level,
                            typeName = typeNames[level.type] ?: level.type,
                            packs = s.packs,
                            onRename = { onRename(level) },
                            onPreset = { id -> onPreset(level, id) },
                            onChoose = { onChoose(level) }
                        )
                    }
                    AddLevelButton(onAdd)
                    Text(stringResource(S.string.ityp_owner_only), style = At.type.bodySmall, color = At.colors.textMuted)
                }
            }
        }
    }
}

private fun typeTitle(type: String): Int = when (type) {
    "kg" -> S.string.ityp_t_kg
    "primary" -> S.string.ityp_t_primary
    "high_school" -> S.string.ityp_t_high_school
    "college" -> S.string.ityp_t_college
    "polytechnic" -> S.string.ityp_t_polytechnic
    "university" -> S.string.ityp_t_university
    else -> S.string.ityp_t_coaching
}

private fun typeLine(type: String): Int = when (type) {
    "kg" -> S.string.ityp_d_kg
    "primary" -> S.string.ityp_d_primary
    "high_school" -> S.string.ityp_d_high_school
    "college" -> S.string.ityp_d_college
    "polytechnic" -> S.string.ityp_d_polytechnic
    "university" -> S.string.ityp_d_university
    else -> S.string.ityp_d_coaching
}

private fun typeIcon(type: String): ImageVector = when (type) {
    "kg" -> AtIcons.User
    "primary" -> AtIcons.School
    "high_school" -> AtIcons.Building2
    "college" -> AtIcons.GraduationCap
    "polytechnic" -> AtIcons.Settings
    "university" -> AtIcons.Landmark
    else -> AtIcons.Briefcase
}

@Composable
private fun bangla(): Boolean = LocalConfiguration.current.locales[0].language == "bn"

@Composable
private fun packName(p: PackInfo): String = if (bangla()) p.nameBn else p.nameEn

@Composable
private fun packName(p: PackPreview): String = if (bangla()) p.nameBn else p.nameEn

/** Step one: the type cards (mockup "ধরন বাছাই"); several may be chosen, types that are levels already stay ticked. */
@Composable
internal fun TypesPickScreen(
    taken: Set<String>,
    picked: List<String>,
    ready: Boolean,
    onToggle: (String) -> Unit,
    onNext: () -> Unit,
    onBack: () -> Unit,
    /** Right after creating an institution (D291): choose later from Home's card. */
    onSkip: (() -> Unit)? = null
) {
    BackHandler(onBack = onBack)
    val c = At.colors
    AtScreen(
        stringResource(S.string.ityp_title),
        onBack = onBack,
        subtitle = stringResource(S.string.ityp_step_types),
        bottomBar = {
            BottomActionBar {
                Text(
                    if (picked.isEmpty()) "" else stringResource(S.string.ityp_selected, picked.size),
                    Modifier.weight(1f),
                    style = At.type.bodySmall,
                    color = c.textMuted
                )
                AtButton(stringResource(S.string.ityp_next), onNext, enabled = ready && picked.isNotEmpty(), icon = AtIcons.ChevronRight)
            }
        }
    ) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Text(stringResource(S.string.ityp_pick_title), style = At.type.title, color = c.text)
            Text(stringResource(S.string.ityp_pick_body), style = At.type.body, color = c.textMuted)
            Spacer(Modifier.size(4.dp))
            InstitutionTypes.all.forEach { t ->
                val already = t in taken
                TypeCard(
                    title = stringResource(typeTitle(t)),
                    line = if (already) stringResource(S.string.ityp_already) else stringResource(typeLine(t)),
                    icon = typeIcon(t),
                    selected = already || t in picked,
                    enabled = !already,
                    onClick = { onToggle(t) }
                )
            }
            if (onSkip != null) {
                Text(stringResource(S.string.ityp_first_note), style = At.type.bodySmall, color = c.textMuted)
                AtButton(stringResource(S.string.ityp_skip), onSkip, Modifier.fillMaxWidth(), kind = ButtonKind.Ghost)
            }
        }
    }
}

@Composable
private fun TypeCard(title: String, line: String, icon: ImageVector, selected: Boolean, enabled: Boolean, onClick: () -> Unit) {
    val c = At.colors
    val shape = AtShape.card
    Row(
        Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(if (selected) c.info.bg else c.surface)
            .border(BorderStroke(if (selected) 2.dp else 1.dp, if (selected) c.primary else c.outline), shape)
            .clickable(enabled = enabled, role = Role.Checkbox, onClick = onClick)
            .padding(14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Box(
            Modifier.size(44.dp).clip(RoundedCornerShape(12.dp)).background(if (selected) c.surface else c.info.bg),
            contentAlignment = Alignment.Center
        ) { Icon(icon, null, Modifier.size(22.dp), tint = c.primary) }
        Column(Modifier.weight(1f)) {
            Text(title, style = At.type.name.copy(fontSize = At.type.body.fontSize), color = c.text)
            Text(line, style = At.type.bodySmall, color = c.textMuted)
        }
        Box(
            Modifier
                .size(24.dp)
                .clip(RoundedCornerShape(7.dp))
                .background(if (selected) (if (enabled) c.primary else c.textFaint) else Color.Transparent)
                .let { if (selected) it else it.border(2.dp, c.outline, RoundedCornerShape(7.dp)) },
            contentAlignment = Alignment.Center
        ) { if (selected) Icon(AtIcons.Check, null, Modifier.size(16.dp), tint = c.onPrimary) }
    }
}

/** Step two: name each new level and choose its preset, or start blank (mockup "লেভেলের নাম ও প্রিসেট"). */
@Composable
internal fun LevelNamesScreen(
    drafts: MutableList<LevelDraft>,
    typeNames: Map<String, String>,
    packs: List<PackInfo>,
    error: String?,
    busy: Boolean,
    summary: suspend (String) -> PackPreview?,
    onPreview: (Int) -> Unit,
    onSave: () -> Unit,
    onBack: () -> Unit
) {
    BackHandler(onBack = onBack)
    val c = At.colors
    val valid = drafts.isNotEmpty() && drafts.all { it.name.isNotBlank() }
    AtScreen(
        stringResource(S.string.ityp_title),
        onBack = onBack,
        subtitle = stringResource(S.string.ityp_step_names),
        bottomBar = {
            BottomActionBar {
                AtButton(stringResource(S.string.ityp_back), onBack, kind = ButtonKind.Ghost)
                Spacer(Modifier.weight(1f))
                AtButton(stringResource(S.string.ityp_set_up), onSave, enabled = valid && !busy, icon = AtIcons.Check)
            }
        }
    ) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            Text(stringResource(S.string.ityp_names_title), style = At.type.title, color = c.text)
            Text(stringResource(S.string.ityp_names_body), style = At.type.body, color = c.textMuted)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            drafts.forEachIndexed { i, d ->
                val pack = InstitutionTypes.packFor(d.type).let { id -> InstitutionTypes.latest(packs, id) }
                AtCard {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Box(
                            Modifier.size(36.dp).clip(RoundedCornerShape(10.dp)).background(c.info.bg),
                            contentAlignment = Alignment.Center
                        ) { Icon(typeIcon(d.type), null, Modifier.size(18.dp), tint = c.primary) }
                        Text(typeNames[d.type] ?: d.type, Modifier.weight(1f), style = At.type.name, color = c.text)
                        Text(stringResource(S.string.ityp_level_n, i + 1), style = At.type.caption, color = c.textMuted)
                    }
                    OutlinedTextField(
                        value = d.name,
                        onValueChange = { drafts[i] = d.copy(name = it.take(60)) },
                        label = { Text(stringResource(S.string.ityp_level_name)) },
                        singleLine = true,
                        isError = d.name.isBlank(),
                        modifier = Modifier.fillMaxWidth()
                    )
                    if (pack != null) {
                        Text(stringResource(S.string.ityp_start_how), style = At.type.bodySmall, color = c.textMuted)
                        Segmented(
                            listOf(
                                "pack" to stringResource(S.string.ityp_use_preset, packName(pack)),
                                "blank" to stringResource(S.string.ityp_blank)
                            ),
                            selected = if (d.packId != null) "pack" else "blank",
                            onSelect = { drafts[i] = d.copy(packId = if (it == "pack") pack.packId else null) }
                        )
                        d.packId?.let { id -> PresetSummary(summary, id) { onPreview(i) } }
                    } else {
                        Text(stringResource(S.string.ityp_no_pack_yet), style = At.type.bodySmall, color = c.textMuted)
                    }
                }
            }
            if (drafts.size > 1) Banner(stringResource(S.string.ityp_merge_note), c.warn, icon = AtIcons.Info)
        }
    }
}

/** "5 modules · 8 stages · See what it adds": the counts load from the server's preview. */
@Composable
private fun PresetSummary(summary: suspend (String) -> PackPreview?, packId: String, onOpen: () -> Unit) {
    var p by remember(packId) { mutableStateOf<PackPreview?>(null) }
    LaunchedEffect(packId) { p = summary(packId) }
    val c = At.colors
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 44.dp)
            .clip(AtShape.control)
            .background(c.surfaceMuted)
            .clickable(role = Role.Button, onClick = onOpen)
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Icon(AtIcons.Eye, null, Modifier.size(16.dp), tint = c.primary)
        Text(
            p?.let { stringResource(S.string.ityp_adds, it.modules.size, it.stages.size, it.newStages.size) } ?: "…",
            Modifier.weight(1f),
            style = At.type.bodySmall,
            color = c.text
        )
        Text(stringResource(S.string.ityp_what_adds), style = At.type.label, color = c.primary)
    }
}

/** One level on the Settings page: its preset (or "started blank"), a newer version, and the preset actions. */
@Composable
private fun LevelCard(
    level: InstitutionLevel,
    typeName: String,
    packs: List<PackInfo>,
    onRename: () -> Unit,
    onPreset: (String) -> Unit,
    onChoose: () -> Unit
) {
    val c = At.colors
    val current = level.packId?.let { id -> packs.firstOrNull { it.packId == id && it.version == level.packVersion } }
    val update = InstitutionTypes.update(level, packs)
    val official = InstitutionTypes.latest(packs, InstitutionTypes.packFor(level.type))
    AtCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(
                Modifier.size(40.dp).clip(RoundedCornerShape(12.dp)).background(c.info.bg),
                contentAlignment = Alignment.Center
            ) { Icon(typeIcon(level.type), null, Modifier.size(20.dp), tint = c.primary) }
            Column(Modifier.weight(1f)) {
                Text(level.name, style = At.type.name.copy(fontSize = At.type.body.fontSize), color = c.text)
                Text(typeName, style = At.type.bodySmall, color = c.textMuted)
            }
            CircleIconButton(AtIcons.Pencil, stringResource(S.string.ityp_rename), onRename, size = 40.dp)
        }
        if (level.packId != null) {
            Banner(
                stringResource(
                    S.string.ityp_has_preset,
                    current?.let {
                        packName(it)
                    } ?: level.packId.orEmpty(),
                    level.packVersion.orEmpty()
                ),
                c.neutral,
                icon = AtIcons.CircleCheck
            )
            update?.let { u ->
                Banner(
                    stringResource(S.string.ityp_update, u.version),
                    c.ok,
                    icon = AtIcons.Sparkles,
                    action = stringResource(S.string.ityp_see),
                    onAction = { onPreset(u.packId) }
                )
            }
            AtButton(stringResource(S.string.ityp_change), onChoose, Modifier.fillMaxWidth(), kind = ButtonKind.Outline, compact = true)
        } else {
            Banner(stringResource(S.string.ityp_started_blank), c.warn, icon = AtIcons.Info)
            if (official != null) {
                AtButton(
                    stringResource(S.string.ityp_see_preset, packName(official)),
                    { onPreset(official.packId) },
                    Modifier.fillMaxWidth(),
                    compact = true
                )
            } else {
                AtButton(stringResource(S.string.ityp_change), onChoose, Modifier.fillMaxWidth(), kind = ButtonKind.Outline, compact = true)
            }
        }
    }
}

@Composable
private fun AddLevelButton(onClick: () -> Unit) {
    val c = At.colors
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 52.dp)
            .clip(AtShape.card)
            .border(BorderStroke(1.5.dp, c.outline), AtShape.card)
            .clickable(role = Role.Button, onClick = onClick)
            .padding(14.dp),
        horizontalArrangement = Arrangement.Center,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(AtIcons.Plus, null, Modifier.size(18.dp), tint = c.primary)
        Spacer(Modifier.size(8.dp))
        Text(stringResource(S.string.ityp_add_level), style = At.type.button, color = c.primary)
    }
}

/** Every published preset, the level's own type first. */
@Composable
private fun ChoosePreset(
    level: InstitutionLevel,
    typeName: String,
    packs: List<PackInfo>,
    onPick: (String) -> Unit,
    onDismiss: () -> Unit
) {
    val own = InstitutionTypes.packFor(level.type)
    val ids = packs.map { it.packId }.distinct().sortedBy { if (it == own) 0 else 1 }
    AtSheet(stringResource(S.string.ityp_choose_preset), onDismiss, subtitle = "${level.name} · $typeName") {
        RowGroup(
            rows = ids.mapNotNull { id -> InstitutionTypes.latest(packs, id) }.map<PackInfo, @Composable () -> Unit> { p ->
                {
                    NavRow(
                        packName(p),
                        subtitle = stringResource(S.string.ityp_version_only, p.version) +
                            (if (p.packId == own) " · " + stringResource(S.string.ityp_for_this_type) else ""),
                        icon = AtIcons.Layers,
                        tone = At.colors.info,
                        onClick = { onPick(p.packId) }
                    )
                }
            }
        )
    }
}

@Composable
private fun RenameLevel(level: InstitutionLevel, busy: Boolean, onSave: (String) -> Unit, onDismiss: () -> Unit) {
    var name by remember { mutableStateOf(level.name) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(S.string.ityp_rename)) },
        text = {
            OutlinedTextField(
                value = name,
                onValueChange = { name = it.take(60) },
                label = { Text(stringResource(S.string.ityp_level_name)) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth()
            )
        },
        confirmButton = {
            TextButton(onClick = {
                onSave(name.trim())
            }, enabled = name.isNotBlank() && !busy) { Text(stringResource(S.string.common_save)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) } }
    )
}

/** What a preset adds (mockup "প্রিসেটে কী যোগ হবে"): modules, stages, and that nothing is removed. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun PackPreviewScreen(
    preview: PackPreview?,
    error: String?,
    forDraft: Boolean,
    levelName: String?,
    busy: Boolean,
    onConfirm: () -> Unit,
    onBack: () -> Unit
) {
    BackHandler(onBack = onBack)
    val c = At.colors
    val bn = bangla()
    val pv = preview
    AtScreen(
        pv?.let { packName(it) } ?: stringResource(S.string.ityp_preset),
        onBack = onBack,
        subtitle = pv?.let { stringResource(S.string.ityp_version_only, it.version) + (levelName?.let { n -> " · $n" } ?: "") },
        bottomBar = {
            BottomActionBar {
                AtButton(stringResource(S.string.common_cancel), onBack, kind = ButtonKind.Ghost)
                Spacer(Modifier.weight(1f))
                AtButton(
                    stringResource(if (forDraft) S.string.ityp_take else S.string.ityp_apply),
                    onConfirm,
                    enabled = pv != null && !busy && !(!forDraft && pv.alreadyApplied)
                )
            }
        }
    ) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            if (pv == null && error == null) {
                Box(Modifier.fillMaxWidth().padding(32.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            }
            pv?.let { x ->
                if (!forDraft &&
                    x.alreadyApplied
                ) {
                    Banner(stringResource(S.string.ityp_already_applied), c.neutral, icon = AtIcons.CircleCheck)
                }
                AtCard {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(stringResource(S.string.ityp_modules), Modifier.weight(1f), style = At.type.heading, color = c.text)
                        if (x.modulesAdded > 0) Pill(stringResource(S.string.ityp_n_new, x.modulesAdded), c.ok)
                    }
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        x.modules.forEach { m ->
                            val name = if (bn) m.nameBn else m.nameEn
                            if (m.added) {
                                Pill(name, c.info, bold = false)
                            } else {
                                Pill(stringResource(S.string.ityp_module_on, name), c.neutral, bold = false)
                            }
                        }
                    }
                }
                AtCard {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(stringResource(S.string.ityp_stages), Modifier.weight(1f), style = At.type.heading, color = c.text)
                        Text(
                            stringResource(S.string.ityp_stages_count, x.stages.size, x.newStages.size),
                            style = At.type.bodySmall,
                            color = c.textMuted
                        )
                    }
                    x.stages.forEach { st ->
                        val isNew = !st.exists && st.kind == "open"
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Box(
                                Modifier.size(10.dp).clip(CircleShape).background(
                                    when {
                                        st.kind == "won" -> c.ok.fg
                                        st.kind == "lost" -> c.danger.fg
                                        isNew -> c.primary
                                        else -> c.textFaint
                                    }
                                )
                            )
                            Text(
                                if (bn) st.nameBn else st.nameEn,
                                Modifier.weight(1f),
                                style = if (isNew) At.type.name else At.type.body,
                                color = c.text
                            )
                            Text(
                                stringResource(
                                    when {
                                        st.kind == "won" -> S.string.ityp_stage_won
                                        st.kind == "lost" -> S.string.ityp_stage_lost
                                        isNew -> S.string.ityp_stage_new
                                        else -> S.string.ityp_stage_have
                                    }
                                ),
                                style = At.type.caption,
                                color = if (isNew) c.ok.fg else c.textMuted
                            )
                        }
                    }
                }
                PackItemsCard(
                    stringResource(S.string.ityp_fields),
                    x.fields.map { (if (bn) it.labelBn else it.labelEn) to it.exists }
                )
                PackItemsCard(stringResource(S.string.ityp_templates), x.templates.map { it.name to it.exists })
                PackItemsCard(
                    stringResource(S.string.ityp_rules),
                    x.rules.map { (if (bn) it.nameBn else it.nameEn) to it.exists },
                    note = stringResource(S.string.ityp_rules_note)
                )
                Banner(stringResource(S.string.ityp_safe), c.info, icon = AtIcons.ShieldCheck)
            }
        }
    }
}

/** One preset list (D286): names with "new" or "already there"; hidden when the preset has none. */
@Composable
private fun PackItemsCard(title: String, items: List<Pair<String, Boolean>>, note: String? = null) {
    if (items.isEmpty()) return
    val c = At.colors
    val fresh = items.count { !it.second }
    AtCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(title, Modifier.weight(1f), style = At.type.heading, color = c.text)
            if (fresh > 0) Pill(stringResource(S.string.ityp_n_new, fresh), c.ok)
        }
        items.forEach { (name, exists) ->
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Box(Modifier.size(10.dp).clip(CircleShape).background(if (exists) c.textFaint else c.primary))
                Text(
                    name,
                    Modifier.weight(1f),
                    style = if (exists) At.type.body else At.type.name,
                    color = c.text
                )
                Text(
                    stringResource(if (exists) S.string.ityp_stage_have else S.string.ityp_stage_new),
                    style = At.type.caption,
                    color = if (exists) c.textMuted else c.ok.fg
                )
            }
        }
        note?.let { Text(it, style = At.type.bodySmall, color = c.textMuted) }
    }
}

/**
 * The structure a new institution starts with (D291): the level names and settings of the quick pick that
 * suits its types (Settings → Structure → Level names). A failure leaves the defaults; the owner can change it there.
 */
internal suspend fun applyStructureFor(leads: LeadRepository, types: List<String>) {
    val p = StructurePresets.forTypes(types) ?: return
    val (value, version) = leads.settings().getOrNull()?.get("structure") ?: (JsonObject(emptyMap()) to 0)
    val cfg = StructureSettings.from(value).copy(useDepartments = p.useDepartments, showBatches = p.showBatches)
    leads.setSetting("structure", cfg.toJson(), version)
    p.names.forEach { n -> leads.setTerm(n.key, n.en, n.en, n.bn) }
    TermsBus.changed()
}
