package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.PaperRule
import com.sparcleads.atracker.core.model.UploadDefaults
import com.sparcleads.atracker.core.model.UploadRules
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.RowGroup
import com.sparcleads.atracker.core.ui.Segmented
import kotlinx.coroutines.launch

// Settings → Team → Upload rules (§9.6, §2.48, D251).

private fun bnLang() = java.util.Locale.getDefault().language == "bn"

/** A number box where empty means "not set". */
@Composable
private fun NumberBox(value: Int?, label: String, enabled: Boolean, modifier: Modifier = Modifier, onChange: (Int?) -> Unit) {
    OutlinedTextField(
        value?.toString().orEmpty(),
        { t -> onChange(t.filter { it.isDigit() }.take(5).toIntOrNull()) },
        modifier,
        enabled = enabled,
        label = { Text(label) },
        singleLine = true,
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number)
    )
}

@Composable
private fun acceptLabel(a: String) = stringResource(
    when (a) {
        "image" -> S.string.up_accept_image
        "pdf" -> S.string.up_accept_pdf
        else -> S.string.up_accept_any
    }
)

/** One line about a paper's rule: "Picture · 300×300 · 60 KB · passport" or "Default rules". */
@Composable
internal fun paperRuleLine(p: PaperRule): String = if (!p.custom) {
    stringResource(S.string.up_paper_default)
} else {
    listOfNotNull(
        acceptLabel(p.accept),
        if (p.exactSize) "${p.imgWidth}×${p.imgHeight}" else null,
        p.imgMaxKb?.let { stringResource(S.string.up_kb_picture, it) },
        p.pdfMaxKb?.let { stringResource(S.string.up_kb_pdf, it) },
        if (p.passport) stringResource(S.string.up_passport_short) else null
    ).joinToString(" · ")
}

@Composable
fun UploadRulesScreen(repo: LeadRepository, onBack: () -> Unit) {
    var rules by remember { mutableStateOf<UploadRules?>(null) }
    var defaults by remember { mutableStateOf<UploadDefaults?>(null) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var tries by remember { mutableIntStateOf(0) }
    var editing by remember { mutableStateOf<PaperRule?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(tries) {
        repo.uploadRules().onSuccess {
            rules = it
            defaults = it.defaults
            loadError = null
        }.onFailure { loadError = it.message }
    }
    val e = editing
    if (e != null) {
        BackHandler { editing = null }
        PaperRuleBody(
            rule = e,
            canEdit = rules?.canEdit == true,
            error = error,
            busy = busy,
            onChange = {
                editing = it
                error = null
            },
            onSave = {
                busy = true
                scope.launch {
                    repo.setPaperRule(e).onSuccess {
                        editing = null
                        saved = true
                        tries++
                    }.onFailure { error = it.message }
                    busy = false
                }
            },
            onBack = { editing = null }
        )
        return
    }
    BackHandler(onBack = onBack)
    UploadRulesBody(
        rules = rules,
        defaults = defaults,
        loadError = loadError,
        error = error,
        saved = saved,
        busy = busy,
        onDefaults = {
            defaults = it
            saved = false
            error = null
        },
        onSaveDefaults = {
            val d = defaults ?: return@UploadRulesBody
            busy = true
            scope.launch {
                repo.setUploadDefaults(d).onSuccess {
                    saved = true
                    tries++
                }.onFailure { error = it.message }
                busy = false
            }
        },
        onOpenPaper = {
            saved = false
            error = null
            editing = it
        },
        onRetry = { tries++ },
        onBack = onBack
    )
}

@Composable
fun UploadRulesBody(
    rules: UploadRules?,
    defaults: UploadDefaults?,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    onDefaults: (UploadDefaults) -> Unit,
    onSaveDefaults: () -> Unit,
    onOpenPaper: (PaperRule) -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    val bn = bnLang()
    val canEdit = rules?.canEdit == true
    val changed = rules != null && defaults != null && defaults != rules.defaults
    AtScreen(
        stringResource(S.string.up_title),
        onBack = onBack,
        subtitle = stringResource(S.string.ts_dc_sub),
        bottomBar = if (canEdit && defaults != null) {
            {
                BottomActionBar {
                    Text(
                        stringResource(
                            when {
                                saved -> S.string.ls_saved
                                !defaults.ok -> S.string.up_err_range
                                else -> S.string.up_save_hint
                            }
                        ),
                        style = At.type.bodySmall,
                        color = when {
                            saved -> c.ok.fg
                            !defaults.ok -> c.danger.fg
                            else -> c.textMuted
                        },
                        modifier = Modifier.weight(1f)
                    )
                    AtButton(stringResource(S.string.common_save), onSaveDefaults, enabled = changed && defaults.ok && !busy)
                }
            }
        } else {
            null
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) LoadFailed(loadError, onRetry)
            if (rules == null && loadError == null) Loading()
            if (rules != null && defaults != null) {
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
                if (!canEdit) Banner(stringResource(S.string.up_read_only), c.info, icon = AtIcons.Info)
                Text(stringResource(S.string.up_intro), style = At.type.bodySmall, color = c.textMuted)
                CapText(stringResource(S.string.up_defaults_cap))
                NumberBox(defaults.imgMaxSide, stringResource(S.string.up_max_side), canEdit, Modifier.fillMaxWidth()) {
                    onDefaults(defaults.copy(imgMaxSide = it ?: 0))
                }
                Row(horizontalArrangement = Arrangement.spacedBy(AtSpace.gap)) {
                    NumberBox(defaults.imgMaxKb, stringResource(S.string.up_img_kb), canEdit, Modifier.weight(1f)) {
                        onDefaults(defaults.copy(imgMaxKb = it ?: 0))
                    }
                    NumberBox(defaults.pdfMaxKb, stringResource(S.string.up_pdf_kb), canEdit, Modifier.weight(1f)) {
                        onDefaults(defaults.copy(pdfMaxKb = it ?: 0))
                    }
                }
                RowGroup(
                    rows = listOf {
                        SwitchLine(stringResource(S.string.up_auto_tick), stringResource(S.string.up_auto_tick_sub), defaults.autoTick) {
                            if (canEdit) onDefaults(defaults.copy(autoTick = it))
                        }
                    }
                )
                CapText(stringResource(S.string.up_papers_cap))
                if (rules.papers.isEmpty()) {
                    Text(stringResource(S.string.up_no_papers), style = At.type.bodySmall, color = c.textMuted)
                } else {
                    RowGroup(
                        rows = rules.papers.map<PaperRule, @Composable () -> Unit> { p ->
                            {
                                ListLine(
                                    title = if (bn) p.nameBn ?: p.name else p.name,
                                    sub = paperRuleLine(p),
                                    onClick = { onOpenPaper(p) }
                                ) { Icon(AtIcons.ChevronRight, null, tint = c.textMuted) }
                            }
                        }
                    )
                }
                Text(stringResource(S.string.up_phone_note), style = At.type.bodySmall, color = c.textMuted)
            }
        }
    }
}

private fun hexColor(hex: String): Color = runCatching { Color(android.graphics.Color.parseColor(hex)) }.getOrDefault(Color.White)

@Composable
fun PaperRuleBody(
    rule: PaperRule,
    canEdit: Boolean,
    error: String?,
    busy: Boolean,
    onChange: (PaperRule) -> Unit,
    onSave: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    AtScreen(
        if (bnLang()) rule.nameBn ?: rule.name else rule.name,
        onBack = onBack,
        subtitle = stringResource(S.string.up_title),
        bottomBar = if (canEdit) {
            {
                BottomActionBar {
                    Text(
                        stringResource(if (rule.ok) S.string.up_paper_hint else S.string.up_err_paper),
                        style = At.type.bodySmall,
                        color = if (rule.ok) c.textMuted else c.danger.fg,
                        modifier = Modifier.weight(1f)
                    )
                    AtButton(stringResource(S.string.common_save), onSave, enabled = rule.ok && !busy)
                }
            }
        } else {
            null
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
            CapText(stringResource(S.string.up_accept_cap))
            Segmented(PaperRule.ACCEPTS.map { it to acceptLabel(it) }, rule.accept, { if (canEdit) onChange(rule.copy(accept = it)) })
            if (rule.accept != "pdf") {
                CapText(stringResource(S.string.up_picture_cap))
                RowGroup(
                    rows = listOf {
                        SwitchLine(stringResource(S.string.up_exact), stringResource(S.string.up_exact_sub), rule.exactSize) { on ->
                            if (canEdit) {
                                onChange(
                                    if (on) {
                                        rule.copy(imgWidth = 300, imgHeight = 300)
                                    } else {
                                        rule.copy(imgWidth = null, imgHeight = null, passport = false)
                                    }
                                )
                            }
                        }
                    }
                )
                if (rule.exactSize) {
                    Row(horizontalArrangement = Arrangement.spacedBy(AtSpace.gap)) {
                        NumberBox(rule.imgWidth, stringResource(S.string.up_width), canEdit, Modifier.weight(1f)) {
                            onChange(rule.copy(imgWidth = it ?: 0))
                        }
                        NumberBox(rule.imgHeight, stringResource(S.string.up_height), canEdit, Modifier.weight(1f)) {
                            onChange(rule.copy(imgHeight = it ?: 0))
                        }
                    }
                }
                NumberBox(rule.imgMaxKb, stringResource(S.string.up_img_kb_own), canEdit, Modifier.fillMaxWidth()) {
                    onChange(rule.copy(imgMaxKb = it))
                }
            }
            if (rule.accept != "image") {
                NumberBox(rule.pdfMaxKb, stringResource(S.string.up_pdf_kb_own), canEdit, Modifier.fillMaxWidth()) {
                    onChange(rule.copy(pdfMaxKb = it))
                }
            }
            if (rule.accept != "pdf") {
                CapText(stringResource(S.string.up_passport_cap))
                RowGroup(
                    rows = listOf {
                        SwitchLine(
                            stringResource(S.string.up_passport),
                            stringResource(if (rule.exactSize) S.string.up_passport_sub else S.string.up_passport_needs_size),
                            rule.passport
                        ) { on -> if (canEdit && rule.exactSize) onChange(rule.copy(passport = on)) }
                    }
                )
                if (rule.passport) {
                    Text(stringResource(S.string.up_bg), style = At.type.bodySmall, color = c.textMuted)
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        PaperRule.BACKGROUNDS.forEach { hex ->
                            val picked = hex.equals(rule.passportBg, ignoreCase = true)
                            Box(
                                Modifier.size(36.dp).clip(CircleShape).background(hexColor(hex))
                                    .border(if (picked) 3.dp else 1.dp, if (picked) c.primary else c.outline, CircleShape)
                                    .clickable(enabled = canEdit) { onChange(rule.copy(passportBg = hex)) }
                            )
                        }
                    }
                    Text(stringResource(S.string.up_face), style = At.type.bodySmall, color = c.textMuted)
                    Segmented(
                        PaperRule.FACE_PCTS.map { "$it" to "$it%" },
                        "${rule.passportFacePct}",
                        { if (canEdit) onChange(rule.copy(passportFacePct = it.toInt())) }
                    )
                }
            }
            Text(stringResource(S.string.up_empty_default), style = At.type.bodySmall, color = c.textMuted)
        }
    }
}
