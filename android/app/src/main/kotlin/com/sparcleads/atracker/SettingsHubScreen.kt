package com.sparcleads.atracker

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.HubTile
import com.sparcleads.atracker.core.model.SettingsHub

private fun section(key: String): Int = when (key) {
    "institution" -> S.string.hub_s_institution
    "admissions" -> S.string.hub_s_admissions
    "leads" -> S.string.hub_s_leads
    "office" -> S.string.hub_s_office
    "data" -> S.string.hub_s_data
    else -> S.string.hub_s_team
}

/** Icon, title and one-line description of a tile. */
private fun tileText(key: String): Triple<String, Int, Int> = when (key) {
    "members" -> Triple("👥", S.string.hub_members_t, S.string.hub_members_d)
    "language" -> Triple("🌐", S.string.hub_language_t, S.string.hub_language_d)
    "list:courses" -> Triple("🎓", S.string.hub_courses_t, S.string.hub_courses_d)
    "list:pipeline_stages" -> Triple("🪜", S.string.hub_stages_t, S.string.hub_stages_d)
    "list:lead_sources" -> Triple("📣", S.string.hub_sources_t, S.string.hub_sources_d)
    "notnow" -> Triple("✕", S.string.hub_notnow_t, S.string.hub_notnow_d)
    "list:tags" -> Triple("🏷", S.string.hub_tags_t, S.string.hub_tags_d)
    "list:lead_types" -> Triple("🧑", S.string.hub_types_t, S.string.hub_types_d)
    "templates" -> Triple("💬", S.string.hub_templates_t, S.string.hub_templates_d)
    "calendar" -> Triple("📅", S.string.hub_calendar_t, S.string.hub_calendar_d)
    "import" -> Triple("⬆", S.string.hub_import_t, S.string.hub_import_d)
    "export" -> Triple("⬇", S.string.hub_export_t, S.string.hub_export_d)
    "assignment" -> Triple("🔀", S.string.hub_assignment_t, S.string.hub_assignment_d)
    else -> Triple("📞", S.string.hub_callsync_t, S.string.hub_callsync_d)
}

/** Settings (§2.28): the tiles this person may open, by section, with a search box. */
@Composable
fun SettingsHubScreen(permissions: Collection<String>, writable: Boolean, onOpen: (String) -> Unit, onBack: () -> Unit) {
    var query by rememberSaveable { mutableStateOf("") }
    BackHandler(onBack = onBack)
    val tiles = SettingsHub.visible(permissions, writable)
    // resolve the texts first, so the search can read them
    val texts = tiles.associate { t ->
        val (icon, title, desc) = tileText(t.key)
        t.key to Triple(icon, stringResource(title), stringResource(desc))
    }
    val shown = tiles.filter { t -> texts.getValue(t.key).let { SettingsHub.matches(query, it.second, it.third) } }
    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize().verticalScroll(rememberScrollState())) {
            Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                TextButton(onClick = onBack) { Text("←") }
                Text(stringResource(S.string.home_settings), style = MaterialTheme.typography.titleLarge)
            }
            OutlinedTextField(
                value = query,
                onValueChange = { query = it.take(40) },
                placeholder = { Text(stringResource(S.string.hub_search)) },
                singleLine = true,
                modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp)
            )
            if (shown.isEmpty()) Text(stringResource(S.string.hub_nothing), Modifier.padding(16.dp))
            SettingsHub.sections.forEach { sec ->
                val inSection = shown.filter { it.section == sec }
                if (inSection.isNotEmpty()) {
                    Text(
                        stringResource(section(sec)),
                        style = MaterialTheme.typography.labelLarge,
                        color = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.padding(start = 16.dp, top = 16.dp, bottom = 4.dp)
                    )
                    inSection.forEach { t -> Tile(t, texts.getValue(t.key), onOpen) }
                }
            }
        }
    }
}

@Composable
private fun Tile(t: HubTile, text: Triple<String, String, String>, onOpen: (String) -> Unit) {
    Row(
        Modifier.fillMaxWidth().clickable { onOpen(t.key) }.padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(text.first, style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(end = 12.dp))
        Column(Modifier.weight(1f)) {
            Text(text.second, style = MaterialTheme.typography.titleSmall)
            Text(text.third, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}
