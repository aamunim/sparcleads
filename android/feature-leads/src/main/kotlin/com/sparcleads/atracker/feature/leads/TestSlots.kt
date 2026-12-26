package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.AdmissionTest
import com.sparcleads.atracker.core.model.LeadTest
import com.sparcleads.atracker.core.model.TestSlot
import com.sparcleads.atracker.core.model.latinDigits
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.Button
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.IconAction
import com.sparcleads.atracker.core.ui.ListLine
import com.sparcleads.atracker.core.ui.OutlinedButton
import com.sparcleads.atracker.core.ui.OutlinedTextField
import com.sparcleads.atracker.core.ui.Pill
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import kotlinx.coroutines.launch
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

// The times of an admission test that applicants book from their link, and what they said to the
// offer (§6.4.4 4-5, D317).

/** "2027-01-15" and "10:30" (or "10") in the institution's zone; null when either does not read as one. */
internal fun slotAt(day: String, time: String, zone: ZoneId): String? = runCatching {
    val t = time.trim().split(':', '.')
    LocalDate.parse(day.trim())
        .atTime(LocalTime.of(t[0].toInt(), t.getOrNull(1)?.toInt() ?: 0))
        .atZone(zone).toInstant().toString()
}.getOrNull()

@Composable
internal fun answerLabel(answer: String?): String? = when (answer) {
    "accepted" -> stringResource(S.string.slot_accepted)
    "declined" -> stringResource(S.string.slot_declined)
    else -> null
}

/** The times on the test screen, with how many seats are taken, and the SMS of the evening before. */
@Composable
internal fun TestSlotsBlock(t: AdmissionTest, zone: ZoneId, onRemind: ((Boolean) -> Unit)? = null, onEdit: (() -> Unit)?) {
    val c = At.colors
    AtCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(stringResource(S.string.slot_title), style = At.type.name, modifier = Modifier.weight(1f))
            if (t.slots.isNotEmpty()) {
                Pill(
                    stringResource(if (t.bookingOpen) S.string.slot_open else S.string.slot_closed),
                    if (t.bookingOpen) c.ok else c.neutral
                )
            }
        }
        if (t.slots.isEmpty()) {
            Text(stringResource(S.string.slot_none), style = At.type.bodySmall, color = c.textMuted)
        }
        t.slots.forEach { s ->
            ListLine(title = LeadTime.dayTime(s.startsAt, zone).orEmpty(), sub = s.place) {
                Pill(stringResource(S.string.slot_taken, s.booked, s.capacity), if (s.booked >= s.capacity) c.warn else c.neutral)
            }
        }
        if (onEdit != null) {
            AtButton(
                stringResource(S.string.slot_edit),
                onEdit,
                kind = ButtonKind.Outline,
                icon = AtIcons.Calendar,
                compact = true
            )
        }
        if (onRemind != null) {
            SwitchLine(stringResource(S.string.slot_remind), stringResource(S.string.slot_remind_hint), t.remindSms, onRemind)
        }
    }
}

@Composable
internal fun TestSlotsSheet(repo: LeadRepository, test: AdmissionTest, zone: ZoneId, onDone: () -> Unit, onDismiss: () -> Unit) {
    var slots by remember { mutableStateOf(test.slots) }
    var open by remember { mutableStateOf(test.bookingOpen || test.slots.isEmpty()) }
    var hours by remember { mutableStateOf(test.changeHours.toString()) }
    var day by remember { mutableStateOf("") }
    var time by remember { mutableStateOf("10:00") }
    var seats by remember { mutableStateOf("") }
    var place by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val at = slotAt(day, time, zone)
    val capacity = seats.toIntOrNull()?.takeIf { it in 1..MAX_SEATS }
    val canAdd = at != null && capacity != null && slots.size < MAX_SLOTS
    AtSheet(title = stringResource(S.string.slot_title), onDismiss = onDismiss, buttons = {
        OutlinedButton(onClick = onDismiss) { Text(stringResource(S.string.common_cancel)) }
        // a time that is typed but not added would be lost, so Save waits for it
        Button(enabled = !busy && day.isBlank(), onClick = {
            busy = true
            error = null
            scope.launch {
                val row = buildJsonObject {
                    put("open", open && slots.isNotEmpty())
                    put("change_hours", hours.toIntOrNull()?.coerceIn(0, MAX_HOURS) ?: test.changeHours)
                    put(
                        "slots",
                        buildJsonArray {
                            slots.forEach { s ->
                                add(
                                    buildJsonObject {
                                        if (s.id.isNotEmpty()) put("id", s.id)
                                        put("starts_at", s.startsAt)
                                        put("place", s.place)
                                        put("capacity", s.capacity)
                                    }
                                )
                            }
                        }
                    )
                }
                repo.saveTestSlots(test.id, row).onSuccess { onDone() }.onFailure { error = it.message }
                busy = false
            }
        }) { Text(stringResource(S.string.common_save)) }
    }) {
        SwitchLine(stringResource(S.string.slot_allow), stringResource(S.string.slot_allow_hint), open) { open = it }
        slots.forEach { s ->
            ListLine(
                title = LeadTime.dayTime(s.startsAt, zone).orEmpty(),
                sub = listOfNotNull(stringResource(S.string.slot_taken, s.booked, s.capacity), s.place).joinToString(" · ")
            ) {
                if (s.booked == 0) {
                    IconAction(AtIcons.Trash2, stringResource(S.string.sel_remove), { slots = slots - s }, enabled = !busy)
                }
            }
        }
        CapText(stringResource(S.string.slot_new))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(
                day,
                { v -> day = v.latinDigits().filter { it.isDigit() || it == '-' }.take(10) },
                label = { Text(stringResource(S.string.sel_test_day)) },
                placeholder = { Text("2027-01-15") },
                singleLine = true,
                modifier = Modifier.weight(2f)
            )
            OutlinedTextField(
                time,
                { v -> time = v.latinDigits().filter { it.isDigit() || it == ':' }.take(5) },
                label = { Text(stringResource(S.string.slot_time)) },
                singleLine = true,
                modifier = Modifier.weight(1f)
            )
            OutlinedTextField(
                seats,
                { v -> seats = v.latinDigits().filter { it.isDigit() }.take(4) },
                label = { Text(stringResource(S.string.sel_seats)) },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                modifier = Modifier.weight(1f)
            )
        }
        OutlinedTextField(place, {
            place = it.take(200)
        }, label = { Text(stringResource(S.string.slot_place)) }, singleLine = true, modifier = Modifier.fillMaxWidth())
        AtButton(stringResource(S.string.slot_add), {
            if (at != null && capacity != null) {
                slots = (slots + TestSlot(startsAt = at, place = place.trim().ifEmpty { null }, capacity = capacity))
                    .sortedBy { LeadTime.parse(it.startsAt) }
                day = ""
            }
        }, kind = ButtonKind.Outline, icon = AtIcons.Plus, enabled = canAdd, compact = true)
        OutlinedTextField(
            hours,
            { v -> hours = v.latinDigits().filter { it.isDigit() }.take(3) },
            label = { Text(stringResource(S.string.slot_change_hours)) },
            singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
            modifier = Modifier.fillMaxWidth()
        )
        error?.let { Text(it, color = At.colors.danger.fg) }
    }
}

private const val MAX_SLOTS = 60
private const val MAX_SEATS = 5000
private const val MAX_HOURS = 720

/** One test on the lead page: the seat, the result, and the applicant's answer to the offer. */
@Composable
internal fun LeadTestLine(t: LeadTest, zone: ZoneId) {
    val c = At.colors
    ListLine(
        title = t.name,
        sub = listOfNotNull(
            stringResource(S.string.sel_admit_n, t.admitCardNo),
            t.room,
            LeadTime.dayTime(t.heldAt, zone),
            if (t.selfBooked) stringResource(S.string.slot_by_applicant) else null,
            if (t.absent) stringResource(S.string.sel_m_absent) else t.marks?.let { "${marksText(it)}/${marksText(t.totalMarks)}" },
            t.merit?.rank?.let { stringResource(S.string.sel_rank_n, it) }
        ).joinToString(" · ")
    ) {
        t.merit?.status?.let { s ->
            Pill(
                meritLabel(s),
                when (s) {
                    "selected" -> c.ok
                    "waitlist" -> c.warn
                    else -> c.neutral
                }
            )
        }
    }
    answerLabel(t.answer)?.let { said ->
        Text(
            listOfNotNull(said, t.answerName ?: t.answerReason, LeadTime.dayTime(t.answerAt, zone)).joinToString(" · "),
            style = At.type.bodySmall,
            color = if (t.answer == "accepted") c.ok.fg else c.danger.fg
        )
    }
}
