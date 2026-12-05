package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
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
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ReportSchedule
import com.sparcleads.atracker.core.model.TeamPerson
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.ListLine
import java.time.LocalDate
import kotlinx.coroutines.launch

/** When a saved builder report is sent, and to whom (§4.7 scheduled delivery). Each person gets their own view. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun ScheduleDialog(repo: LeadRepository, reportId: String, reportName: String, onDismiss: () -> Unit) {
    val c = At.colors
    var list by remember { mutableStateOf<List<ReportSchedule>?>(null) }
    var people by remember { mutableStateOf<List<TeamPerson>>(emptyList()) }
    var reload by remember { mutableIntStateOf(0) }
    var error by remember { mutableStateOf<String?>(null) }
    var editing by remember { mutableStateOf<ReportSchedule?>(null) }
    var frequency by remember { mutableStateOf("daily") }
    var weekday by remember { mutableIntStateOf(6) }
    var hour by remember { mutableIntStateOf(21) }
    var chosen by remember { mutableStateOf<List<String>>(emptyList()) }
    var adding by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(reload) { repo.reportSchedules(reportId).onSuccess { list = it }.onFailure { error = it.message } }
    LaunchedEffect(Unit) {
        val today = LocalDate.now().toString()
        repo.teamActivity(today, today).onSuccess { people = it.people }
    }
    val dayNames = stringResource(S.string.bld_weekdays_sun).split(",")
    fun edit(s: ReportSchedule?) {
        editing = s
        frequency = s?.frequency ?: "daily"
        weekday = s?.weekday ?: 6
        hour = s?.hour ?: 21
        chosen = s?.recipients?.map { it.userId } ?: emptyList()
        adding = true
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(S.string.bld_schedule_x, reportName)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                error?.let { Text(it, color = c.danger.fg) }
                if (!adding) {
                    val l = list ?: return@Column
                    if (l.isEmpty()) Text(stringResource(S.string.bld_schedule_none), color = c.textMuted)
                    l.forEach { s ->
                        val whenText =
                            (
                                if (s.frequency ==
                                    "weekly"
                                ) {
                                    dayNames.getOrElse(s.weekday ?: 0) { "" }
                                } else {
                                    stringResource(S.string.bld_daily)
                                }
                                ) +
                                " · " + "%02d:00".format(s.hour)
                        ListLine(whenText, s.recipients.joinToString { it.name }, onClick = if (s.mine) ({ edit(s) }) else null) {
                            if (s.mine) {
                                IconButton(onClick = {
                                    scope.launch { repo.reportScheduleDelete(s.id).onSuccess { reload++ }.onFailure { error = it.message } }
                                }) { Icon(AtIcons.Trash2, stringResource(S.string.cmp_delete), tint = c.textMuted) }
                            }
                        }
                    }
                    TextButton(onClick = { edit(null) }) { Text(stringResource(S.string.bld_schedule_add)) }
                    Text(stringResource(S.string.bld_schedule_note), style = At.type.bodySmall, color = c.textMuted)
                } else {
                    CapText(stringResource(S.string.bld_schedule_when))
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        FilterPill(stringResource(S.string.bld_daily), selected = frequency == "daily", onClick = { frequency = "daily" })
                        // Saturday first, as the week in Bangladesh
                        listOf(6, 0, 1, 2, 3, 4, 5).forEach { d ->
                            FilterPill(dayNames.getOrElse(d) { "" }, selected = frequency == "weekly" && weekday == d, onClick = {
                                frequency = "weekly"
                                weekday = d
                            })
                        }
                    }
                    CapText(stringResource(S.string.bld_schedule_hour))
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        listOf(7, 9, 12, 15, 18, 20, 21, 22).forEach { h ->
                            FilterPill("%02d:00".format(h), selected = hour == h, onClick = { hour = h })
                        }
                    }
                    CapText(stringResource(S.string.bld_schedule_to))
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        FilterPill(stringResource(S.string.bld_me), selected = "me" in chosen || chosen.isEmpty(), onClick = {
                            chosen = if ("me" in chosen) chosen - "me" else chosen + "me"
                        })
                        people.forEach { p ->
                            val on = p.userId in chosen
                            FilterPill(p.name, selected = on, onClick = { chosen = if (on) chosen - p.userId else chosen + p.userId })
                        }
                    }
                }
            }
        },
        confirmButton = {
            if (adding) {
                TextButton(onClick = {
                    scope.launch {
                        val me = repo.currentUserId()
                        val who = (chosen.map { if (it == "me") me else it } + (if (chosen.isEmpty()) listOf(me) else emptyList()))
                            .filterNotNull().distinct()
                        repo.reportScheduleSave(editing?.id, reportId, frequency, if (frequency == "weekly") weekday else null, hour, who)
                            .onSuccess {
                                adding = false
                                error = null
                                reload++
                            }
                            .onFailure { error = it.message }
                    }
                }) { Text(stringResource(S.string.cmp_save)) }
            } else {
                TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_close)) }
            }
        },
        dismissButton = {
            if (adding) TextButton(onClick = { adding = false }) { Text(stringResource(S.string.common_cancel)) }
        }
    )
}
