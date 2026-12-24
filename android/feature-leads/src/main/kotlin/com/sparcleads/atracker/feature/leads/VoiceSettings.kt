package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.VoiceConfig
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.RowGroup

/** Settings → Leads → Voice notes (§2.44, D369). */
@Composable
fun VoiceSettingsScreen(repo: LeadRepository, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val s = rememberSetting(repo, "voice_notes", VoiceConfig::from) { it.toJson() }
    VoiceSettingsBody(
        cfg = s.draft,
        changed = s.draft != null && s.draft != s.loaded,
        loadError = s.loadError,
        error = s.error,
        saved = s.saved,
        busy = s.busy,
        onChange = { s.edit(it) },
        onSave = s.save,
        onRetry = { s.tries++ },
        onBack = onBack
    )
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun VoiceSettingsBody(
    cfg: VoiceConfig?,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    onChange: (VoiceConfig) -> Unit,
    onSave: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit
) {
    AtScreen(
        stringResource(S.string.vcs_title),
        onBack = onBack,
        subtitle = stringResource(S.string.vcs_sub),
        bottomBar = if (cfg != null) {
            { SettingsSaveBar(saved, null, changed && !busy, onSave) }
        } else {
            null
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) LoadFailed(loadError, onRetry)
            if (cfg == null) {
                if (loadError == null) Loading()
                return@Column
            }
            if (error != null) Banner(error, At.colors.danger, icon = AtIcons.TriangleAlert)
            RowGroup(
                rows = listOf {
                    SwitchLine(stringResource(S.string.vcs_on), stringResource(S.string.vcs_on_d), cfg.on) { onChange(cfg.copy(on = it)) }
                }
            )
            if (cfg.on) {
                CapText(stringResource(S.string.vcs_longest))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    (VoiceConfig.MINUTES + cfg.maxMinutes).distinct().sorted().forEach { m ->
                        FilterPill(
                            stringResource(S.string.vcs_minutes, m),
                            selected = cfg.maxMinutes == m,
                            onClick = { onChange(cfg.copy(maxMinutes = m)) }
                        )
                    }
                }
            }
            Text(stringResource(S.string.vcs_text), style = At.type.bodySmall, color = At.colors.textMuted)
            Text(stringResource(S.string.vcs_who), style = At.type.bodySmall, color = At.colors.textMuted)
        }
    }
}
