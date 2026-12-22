package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Switch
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
    var monthDay by remember { mutableIntStateOf(1) }
    var byEmail by remember { mutableStateOf(false) }
    var files by remember { mutableStateOf<List<String>>(emptyList()) }
    var canEmail by remember { mutableStateOf(false) }
    var hour by remember { mutableIntStateOf(21) }
    var chosen by remember { mutableStateOf<List<String>>(emptyList()) }
    var adding by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(reload) { repo.reportSchedules(reportId).onSuccess { list = it }.onFailure { error = it.message } }
    LaunchedEffect(Unit) {
        val today = LocalDate.now().toString()
        repo.teamActivity(today, today).onSuccess { people = it.people }
        canEmail = repo.emailCanSend().getOrDefault(false)
    }
    val dayNames = stringResource(S.string.bld_weekdays_sun).split(",")
    fun edit(s: ReportSchedule?) {
        editing = s
        frequency = s?.frequency ?: "daily"
        weekday = s?.weekday ?: 6
        monthDay = s?.monthDay ?: 1
        byEmail = s?.byEmail ?: false
        files = s?.files ?: emptyList()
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
                        val whenText = scheduleDay(s.frequency, s.weekday, s.monthDay, dayNames) + " · " + "%02d:00".format(s.hour) +
                            (if (s.byEmail) " · " + scheduleMailText(s.files) else "")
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
                        FilterPill(stringResource(S.string.bld_monthly), selected = frequency == "monthly", onClick = {
                            frequency =
                                "monthly"
                        })
                    }
                    if (frequency == "monthly") MonthDays(monthDay) { monthDay = it }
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
                    // while email is off, a schedule that had it can still be switched off
                    if (canEmail || byEmail) {
                        ScheduleMail(byEmail, files, onFiles = { files = it }) { byEmail = it }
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
                        repo.reportScheduleSave(
                            editing?.id,
                            reportId,
                            frequency,
                            weekday.takeIf { frequency == "weekly" },
                            monthDay.takeIf { frequency == "monthly" },
                            hour,
                            who,
                            byEmail,
                            files.takeIf { byEmail }.orEmpty()
                        )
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

/** "Every day", a weekday's name, or the day of the month (31 is always the last day). */
@Composable
internal fun scheduleDay(frequency: String, weekday: Int?, monthDay: Int?, dayNames: List<String>): String = when (frequency) {
    "weekly" -> dayNames.getOrElse(weekday ?: 0) { "" }
    "monthly" -> if (monthDay == 31) {
        stringResource(S.string.bld_month_last)
    } else {
        stringResource(S.string.bld_month_day_x, monthDay ?: 1)
    }
    else -> stringResource(S.string.bld_daily)
}

/** The days of a month to pick from; 29 and 30 fall on the last day of a shorter month. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun MonthDays(day: Int, onPick: (Int) -> Unit) {
    CapText(stringResource(S.string.bld_schedule_month_day))
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        (1..30).forEach { d -> FilterPill(d.toString(), selected = day == d, onClick = { onPick(d) }) }
        FilterPill(stringResource(S.string.bld_month_last), selected = day == 31, onClick = { onPick(31) })
    }
}

private val scheduleFiles = listOf("xlsx" to S.string.bld_file_xlsx, "pdf" to S.string.bld_file_pdf)

/** "email", or "email (Excel, PDF)". */
@Composable
internal fun scheduleMailText(files: List<String>): String {
    val names = scheduleFiles.filter { it.first in files }.map { stringResource(it.second) }
    return stringResource(S.string.bld_schedule_mail_short) + if (names.isEmpty()) "" else names.joinToString(", ", " (", ")")
}

/** The email copy (D311), and which files go with it (D330). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun ScheduleMail(on: Boolean, files: List<String>, onFiles: (List<String>) -> Unit, onChange: (Boolean) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(stringResource(S.string.bld_schedule_mail), style = At.type.body)
            Text(stringResource(S.string.bld_schedule_mail_hint), style = At.type.bodySmall, color = At.colors.textMuted)
        }
        Switch(checked = on, onCheckedChange = onChange)
    }
    if (on) {
        CapText(stringResource(S.string.bld_schedule_files))
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            scheduleFiles.forEach { (key, name) ->
                val picked = key in files
                FilterPill(stringResource(name), selected = picked, onClick = { onFiles(if (picked) files - key else files + key) })
            }
        }
    }
}
