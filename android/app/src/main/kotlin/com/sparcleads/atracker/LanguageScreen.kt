package com.sparcleads.atracker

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
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Surface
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
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.TextButton

/** My language and digits (§1.31): one choice per person, for every institution. */
@Composable
fun LanguageScreen(language: String?, digits: String?, onSave: (String?, String?) -> Unit, onBack: () -> Unit) {
    var lang by rememberSaveable { mutableStateOf(language) }
    var dig by rememberSaveable { mutableStateOf(digits) }
    Surface(Modifier.fillMaxSize()) {
        Column(
            Modifier.safeDrawingPadding().verticalScroll(rememberScrollState()).padding(24.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Text(stringResource(S.string.language_title), style = MaterialTheme.typography.headlineSmall)
            Column(Modifier.selectableGroup()) {
                Choice(stringResource(S.string.language_follow_phone), lang == null) { lang = null }
                Choice(stringResource(S.string.language_bn), lang == "bn") { lang = "bn" }
                Choice(stringResource(S.string.language_en), lang == "en") { lang = "en" }
            }
            Text(stringResource(S.string.digits_title), style = MaterialTheme.typography.titleMedium)
            Column(Modifier.selectableGroup()) {
                Choice(stringResource(S.string.digits_follow), dig == null) { dig = null }
                Choice(stringResource(S.string.digits_bn), dig == "bn") { dig = "bn" }
                Choice(stringResource(S.string.digits_en), dig == "en") { dig = "en" }
            }
            Button(onClick = { onSave(lang, dig) }, modifier = Modifier.fillMaxWidth()) {
                Text(stringResource(S.string.language_save))
            }
            TextButton(onClick = onBack) { Text(stringResource(S.string.auth_back)) }
        }
    }
}

@Composable
private fun Choice(label: String, selected: Boolean, onSelect: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().clickable(role = Role.RadioButton, onClick = onSelect).padding(vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        RadioButton(selected = selected, onClick = null)
        Text(label, modifier = Modifier.padding(start = 12.dp))
    }
}
