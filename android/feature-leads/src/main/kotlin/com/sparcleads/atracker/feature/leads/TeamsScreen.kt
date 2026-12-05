package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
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
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.Team
import com.sparcleads.atracker.core.model.TeamList
import com.sparcleads.atracker.core.model.TeamPick
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.ListLine
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** Settings → Teams (§4.8.1): teams with one Team Leader; a person is in one team at a time and the history is kept. */
@Composable
fun TeamsScreen(repo: LeadRepository, onBack: () -> Unit) {
    var data by remember { mutableStateOf<TeamList?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var reload by remember { mutableIntStateOf(0) }
    var editing by remember { mutableStateOf<Team?>(null) }
    var adding by remember { mutableStateOf(false) }
    var archiving by remember { mutableStateOf<Team?>(null) }
    val scope = rememberCoroutineScope()
    BackHandler(onBack = onBack)
    LaunchedEffect(reload) { repo.teams().onSuccess { data = it }.onFailure { error = it.message } }
    fun act(block: suspend () -> Result<*>) {
        error = null
        scope.launch { block().onSuccess { reload++ }.onFailure { error = it.message } }
    }
    val c = At.colors
    Column(Modifier.fillMaxSize().background(c.background).safeDrawingPadding()) {
        AtTopBar(stringResource(S.string.teams_title), onBack = onBack)
        val d = data
        if (d == null) {
            error?.let { Banner(it, c.danger, Modifier.padding(16.dp), icon = AtIcons.TriangleAlert) }
                ?: Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Column
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            Text(stringResource(S.string.teams_hint), style = At.type.bodySmall, color = c.textMuted)
            if (d.teams.isEmpty()) Text(stringResource(S.string.teams_none), style = At.type.body, color = c.textMuted)
            d.teams.forEach { t ->
                AtCard(Modifier.fillMaxWidth(), onClick = if (d.canManage) ({ editing = t }) else null) {
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(t.name, style = At.type.name, color = c.text)
                        Text(
                            stringResource(S.string.teams_leader_x, t.leaderName ?: "—") + " · " +
                                stringResource(S.string.teams_members_x, t.members.size) +
                                (t.branchName?.let { " · $it" } ?: ""),
                            style = At.type.bodySmall,
                            color = c.textMuted
                        )
                        if (t.members.isNotEmpty()) {
                            Text(t.members.joinToString { it.name }, style = At.type.bodySmall, color = c.textBody, maxLines = 3)
                        }
                    }
                }
            }
            if (d.canManage) {
                Button(onClick = { adding = true }, modifier = Modifier.fillMaxWidth()) { Text(stringResource(S.string.teams_add)) }
            }
        }
    }
    val people = data?.people.orEmpty()
    if (adding || editing != null) {
        TeamDialog(
            editing,
            people,
            onDismiss = {
                adding = false
                editing = null
            },
            onArchive = editing?.let { t ->
                {
                    editing = null
                    archiving = t
                }
            }
        ) { name, leader, members ->
            val id = editing?.id
            val branch = editing?.branchId
            adding = false
            editing = null
            act {
                repo.teamSave(
                    id,
                    buildJsonObject {
                        put("name", name)
                        put("leader_id", leader)
                        put("member_ids", JsonArray(members.map { JsonPrimitive(it) }))
                        branch?.let { put("branch_id", it) }
                    }
                )
            }
        }
    }
    archiving?.let { t ->
        AlertDialog(
            onDismissRequest = { archiving = null },
            text = { Text(stringResource(S.string.teams_archive_q, t.name)) },
            confirmButton = {
                TextButton(onClick = {
                    archiving = null
                    act { repo.teamArchive(t.id) }
                }) { Text(stringResource(S.string.teams_archive)) }
            },
            dismissButton = { TextButton(onClick = { archiving = null }) { Text(stringResource(S.string.common_close)) } }
        )
    }
}

@Composable
private fun TeamDialog(
    t: Team?,
    people: List<TeamPick>,
    onDismiss: () -> Unit,
    onArchive: (() -> Unit)?,
    onSave: (String, String, List<String>) -> Unit
) {
    var name by remember { mutableStateOf(t?.name ?: "") }
    var leader by remember { mutableStateOf(t?.leaderId) }
    var members by remember { mutableStateOf(t?.members?.map { it.userId }?.toSet() ?: emptySet()) }
    val c = At.colors
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(if (t == null) S.string.teams_add else S.string.teams_edit)) },
        text = {
            Column(
                Modifier.heightIn(max = 520.dp).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                OutlinedTextField(name, { name = it.take(60) }, label = { Text(stringResource(S.string.teams_name)) }, singleLine = true)
                CapText(stringResource(S.string.teams_leader))
                people.filter { it.canLead }.forEach { p ->
                    ListLine(p.name, null, onClick = { leader = p.userId }) {
                        if (leader == p.userId) Icon(AtIcons.Check, null, tint = c.primary)
                    }
                }
                CapText(stringResource(S.string.teams_members))
                Text(stringResource(S.string.teams_one_team), style = At.type.bodySmall, color = c.textMuted)
                people.forEach { p ->
                    val on = p.userId in members
                    val elsewhere = !on && p.teamId != null && p.teamId != t?.id
                    ListLine(
                        p.name,
                        if (elsewhere) stringResource(S.string.teams_in_other) else null,
                        onClick = { members = if (on) members - p.userId else members + p.userId }
                    ) { if (on) Icon(AtIcons.Check, null, tint = c.primary) }
                }
                onArchive?.let { a -> TextButton(onClick = a) { Text(stringResource(S.string.teams_archive), color = c.danger.fg) } }
            }
        },
        confirmButton = {
            TextButton(enabled = name.isNotBlank() && leader != null, onClick = {
                onSave(name.trim(), leader!!, members.toList())
            }) { Text(stringResource(S.string.common_save)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_close)) } }
    )
}
