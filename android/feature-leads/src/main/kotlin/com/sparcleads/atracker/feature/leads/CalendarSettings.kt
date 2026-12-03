package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.Holiday
import com.sparcleads.atracker.core.model.OfficeCalendar
import com.sparcleads.atracker.core.ui.BackButton
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.FilterChip
import com.sparcleads.atracker.core.ui.TextButton
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** Saturday first, as offices in Bangladesh count the week. ISO numbers. */
private val WEEK = listOf(6, 7, 1, 2, 3, 4, 5)

private fun dayLabel(iso: Int): Int = when (iso) {
    1 -> S.string.cal_mon
    2 -> S.string.cal_tue
    3 -> S.string.cal_wed
    4 -> S.string.cal_thu
    5 -> S.string.cal_fri
    6 -> S.string.cal_sat
    else -> S.string.cal_sun
}

/** Reloads the calendar the date chips use (this year and the next). */
internal suspend fun refreshOfficeDays(repo: LeadRepository, zone: ZoneId) {
    val today = LocalDate.now(zone)
    repo.officeCalendar(today.toString(), today.plusDays(400).toString()).onSuccess { OfficeDays.calendar = it }
}

/**
 * Settings → Working days & holidays (§2.46): the office week and hours, and the holidays of a year.
 * Next-call and date chips skip days off and closed holidays (D127).
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun CalendarSettingsScreen(repo: LeadRepository, zone: ZoneId, onBack: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var days by remember { mutableStateOf<List<Int>?>(null) }
    var opens by remember { mutableStateOf("09:00") }
    var closes by remember { mutableStateOf("18:00") }
    var version by remember { mutableIntStateOf(0) }
    var year by rememberSaveable { mutableIntStateOf(LocalDate.now(zone).year) }
    var holidays by remember { mutableStateOf<List<Holiday>?>(null) }
    var editing by remember { mutableStateOf<Holiday?>(null) }
    var adding by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf<Holiday?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var reload by remember { mutableIntStateOf(0) }
    BackHandler(onBack = onBack)
    LaunchedEffect(reload) {
        repo.settings().onSuccess { all ->
            val (v, ver) = all["office_calendar"] ?: (JsonObject(emptyMap()) to 0)
            days = (v["working_days"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.content?.toIntOrNull() }
                ?: OfficeCalendar().workingDays
            opens = (v["opens"] as? JsonPrimitive)?.content ?: "09:00"
            closes = (v["closes"] as? JsonPrimitive)?.content ?: "18:00"
            version = ver
        }.onFailure { error = it.message }
    }
    LaunchedEffect(year, reload) {
        holidays = null
        repo.officeCalendar("$year-01-01", "$year-12-31").onSuccess { holidays = it.holidays }.onFailure { error = it.message }
    }

    val problemText = days?.let { d ->
        when (OfficeCalendar(workingDays = d, opens = opens, closes = closes).problem()) {
            "days" -> stringResource(S.string.cal_problem_days)
            "format" -> stringResource(S.string.cal_problem_format)
            "order" -> stringResource(S.string.cal_problem_order)
            else -> null
        }
    }

    deleting?.let { h ->
        AlertDialog(
            onDismissRequest = { deleting = null },
            text = { Text(stringResource(S.string.cal_delete_confirm, h.name)) },
            confirmButton = {
                TextButton(onClick = {
                    deleting = null
                    scope.launch {
                        repo.holidayDelete(h.id).onSuccess {
                            message = context.getString(S.string.cal_deleted)
                            refreshOfficeDays(repo, zone)
                            reload++
                        }.onFailure { error = it.message }
                    }
                }) { Text(stringResource(S.string.cal_delete)) }
            },
            dismissButton = { TextButton(onClick = { deleting = null }) { Text(stringResource(S.string.common_cancel)) } }
        )
    }
    if (adding || editing != null) {
        HolidayEditor(
            repo = repo,
            holiday = editing,
            year = year,
            onDismiss = {
                adding = false
                editing = null
            },
            onSaved = { saved ->
                adding = false
                editing = null
                message = listOfNotNull(
                    context.getString(S.string.cal_holiday_saved),
                    saved.overlaps?.let { context.getString(S.string.cal_overlaps, it) },
                    if (saved.followUps + saved.visits > 0) {
                        context.getString(S.string.cal_on_holiday, saved.followUps, saved.visits)
                    } else {
                        null
                    }
                ).joinToString(" ")
                scope.launch { refreshOfficeDays(repo, zone) }
                reload++
            }
        )
    }

    Surface(Modifier.fillMaxSize()) {
        Column(Modifier.safeDrawingPadding().fillMaxSize().verticalScroll(rememberScrollState())) {
            Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                BackButton(onBack)
                Text(stringResource(S.string.cal_title), style = MaterialTheme.typography.titleLarge)
            }
            Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                message?.let { Text(it, color = MaterialTheme.colorScheme.primary) }
                error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
                Text(stringResource(S.string.cal_week), style = MaterialTheme.typography.titleMedium)
                val d = days
                if (d == null) {
                    CircularProgressIndicator()
                } else {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        WEEK.forEach { iso ->
                            FilterChip(
                                selected = iso in d,
                                onClick = { days = if (iso in d) d - iso else (d + iso).sorted() },
                                label = { Text(stringResource(dayLabel(iso))) }
                            )
                        }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedTextField(opens, {
                            opens = it.take(5)
                        }, label = { Text(stringResource(S.string.cal_opens)) }, singleLine = true, modifier = Modifier.width(120.dp))
                        OutlinedTextField(closes, {
                            closes = it.take(5)
                        }, label = { Text(stringResource(S.string.cal_closes)) }, singleLine = true, modifier = Modifier.width(120.dp))
                    }
                    Text(stringResource(S.string.cal_week_hint), style = MaterialTheme.typography.bodySmall)
                    problemText?.let { Text(it, color = MaterialTheme.colorScheme.error) }
                    Button(enabled = !busy && problemText == null, onClick = {
                        busy = true
                        error = null
                        val value = buildJsonObject {
                            put("working_days", JsonArray(d.sorted().map { JsonPrimitive(it) }))
                            put("opens", opens)
                            put("closes", closes)
                        }
                        scope.launch {
                            repo.setSetting("office_calendar", value, version).onSuccess {
                                message = context.getString(S.string.cal_week_saved)
                                refreshOfficeDays(repo, zone)
                                reload++
                            }.onFailure { error = it.message }
                            busy = false
                        }
                    }) { Text(stringResource(S.string.common_save)) }
                }
                HorizontalDivider()
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        stringResource(S.string.cal_holidays),
                        style = MaterialTheme.typography.titleMedium,
                        modifier = Modifier.weight(1f)
                    )
                    TextButton(onClick = { year-- }) { Text("‹") }
                    Text("$year")
                    TextButton(onClick = { year++ }) { Text("›") }
                }
                TextButton(onClick = { adding = true }) { Text(stringResource(S.string.cal_add)) }
                val list = holidays
                when {
                    list == null -> CircularProgressIndicator()
                    list.isEmpty() -> Text(stringResource(S.string.cal_none, year))
                    else -> list.forEach { h -> HolidayRow(h, onEdit = { editing = h }, onDelete = { deleting = h }) }
                }
            }
        }
    }
}

@Composable
private fun HolidayRow(h: Holiday, onEdit: () -> Unit, onDelete: () -> Unit) {
    val dates = if (h.startDate == h.endDate) h.startDate else "${h.startDate} – ${h.endDate}"
    val kind = if (h.kind == "half_day") {
        stringResource(S.string.cal_half_day_hours, h.opens.orEmpty(), h.closes.orEmpty())
    } else {
        stringResource(S.string.cal_closed)
    }
    Row(Modifier.fillMaxWidth().clickable(onClick = onEdit).padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(h.name + if (h.isActive) "" else " · " + stringResource(S.string.cal_off), style = MaterialTheme.typography.titleSmall)
            Text("$dates · $kind", style = MaterialTheme.typography.bodySmall)
        }
        TextButton(onClick = onDelete) { Text(stringResource(S.string.cal_delete)) }
    }
}

@Composable
private fun HolidayEditor(
    repo: LeadRepository,
    holiday: Holiday?,
    year: Int,
    onDismiss: () -> Unit,
    onSaved: (com.sparcleads.atracker.core.model.HolidaySaved) -> Unit
) {
    val scope = rememberCoroutineScope()
    var name by remember { mutableStateOf(holiday?.name.orEmpty()) }
    var start by remember { mutableStateOf(holiday?.startDate ?: "$year-") }
    var end by remember { mutableStateOf(holiday?.endDate.orEmpty()) }
    var halfDay by remember { mutableStateOf(holiday?.kind == "half_day") }
    var opens by remember { mutableStateOf(holiday?.opens ?: "09:00") }
    var closes by remember { mutableStateOf(holiday?.closes ?: "13:00") }
    var active by remember { mutableStateOf(holiday?.isActive ?: true) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(if (holiday == null) S.string.cal_add else S.string.cal_edit)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                OutlinedTextField(name, { name = it.take(60) }, label = { Text(stringResource(S.string.cal_name)) }, singleLine = true)
                OutlinedTextField(start, { start = it.take(10) }, label = { Text(stringResource(S.string.cal_start)) }, singleLine = true)
                OutlinedTextField(
                    end,
                    { end = it.take(10) },
                    label = { Text(stringResource(S.string.cal_end)) },
                    supportingText = { Text(stringResource(S.string.cal_end_hint)) },
                    singleLine = true
                )
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(S.string.cal_half_day), modifier = Modifier.weight(1f))
                    Switch(checked = halfDay, onCheckedChange = { halfDay = it })
                }
                if (halfDay) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedTextField(opens, {
                            opens = it.take(5)
                        }, label = { Text(stringResource(S.string.cal_opens)) }, singleLine = true, modifier = Modifier.width(110.dp))
                        OutlinedTextField(closes, {
                            closes = it.take(5)
                        }, label = { Text(stringResource(S.string.cal_closes)) }, singleLine = true, modifier = Modifier.width(110.dp))
                    }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(S.string.cal_active), modifier = Modifier.weight(1f))
                    Switch(checked = active, onCheckedChange = { active = it })
                }
                error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            }
        },
        confirmButton = {
            TextButton(enabled = !busy && name.isNotBlank(), onClick = {
                busy = true
                error = null
                val row = buildJsonObject {
                    put("name", name.trim())
                    put("start_date", start.trim())
                    put("end_date", end.trim().ifEmpty { start.trim() })
                    put("kind", if (halfDay) "half_day" else "closed")
                    if (halfDay) {
                        put("opens", opens.trim())
                        put("closes", closes.trim())
                    }
                    put("is_active", active)
                }
                scope.launch {
                    repo.holidaySave(holiday?.id, row).onSuccess(onSaved).onFailure { error = it.message }
                    busy = false
                }
            }) { Text(stringResource(S.string.common_save)) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) } }
    )
}
