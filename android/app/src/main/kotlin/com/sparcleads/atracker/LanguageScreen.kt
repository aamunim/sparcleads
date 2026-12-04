package com.sparcleads.atracker

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.BottomActionBar
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.RowGroup

/** My language and digits (§1.31): one choice per person, for every institution. */
@Composable
fun LanguageScreen(language: String?, digits: String?, onSave: (String?, String?) -> Unit, onBack: () -> Unit) {
    var lang by rememberSaveable { mutableStateOf(language) }
    var dig by rememberSaveable { mutableStateOf(digits) }
    Column(Modifier.fillMaxSize().background(At.colors.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.language_title), onBack = onBack)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            RowGroup(
                Modifier.selectableGroup(),
                rows = listOf(
                    { Choice(stringResource(S.string.language_follow_phone), lang == null) { lang = null } },
                    { Choice(stringResource(S.string.language_bn), lang == "bn") { lang = "bn" } },
                    { Choice(stringResource(S.string.language_en), lang == "en") { lang = "en" } }
                )
            )
            CapText(stringResource(S.string.digits_title), Modifier.padding(start = 4.dp, top = 4.dp))
            RowGroup(
                Modifier.selectableGroup(),
                rows = listOf(
                    { Choice(stringResource(S.string.digits_follow), dig == null) { dig = null } },
                    { Choice(stringResource(S.string.digits_bn), dig == "bn") { dig = "bn" } },
                    { Choice(stringResource(S.string.digits_en), dig == "en") { dig = "en" } }
                )
            )
        }
        BottomActionBar {
            AtButton(stringResource(S.string.language_save), { onSave(lang, dig) }, Modifier.weight(1f))
        }
    }
}

@Composable
private fun Choice(label: String, selected: Boolean, onSelect: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().clickable(role = Role.RadioButton, onClick = onSelect).padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(label, style = At.type.name, color = At.colors.text, modifier = Modifier.weight(1f))
        RadioButton(selected = selected, onClick = null)
    }
}
