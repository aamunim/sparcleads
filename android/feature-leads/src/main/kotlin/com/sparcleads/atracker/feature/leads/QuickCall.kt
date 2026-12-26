package com.sparcleads.atracker.feature.leads

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Column
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.ViewModel
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.initializer
import androidx.lifecycle.viewmodel.viewModelFactory
import com.sparcleads.atracker.core.data.ConnectionException
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.data.PendingCallStore
import com.sparcleads.atracker.core.data.VoiceStore
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.CallLock
import com.sparcleads.atracker.core.model.Lead
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.OnceKey
import com.sparcleads.atracker.core.model.PendingCall
import com.sparcleads.atracker.core.model.RecentContact
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.TextButton
import java.time.ZoneId
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

// Calling straight from the Leads list, the board and the hand-over screen (D281): the same checks as
// the lead page (call lock, double call), the call, then the result sheet over the list. The lead page
// opens only when the person asks for it.

/** The lead being called from the list. */
data class QuickCallTarget(val leadId: String, val phone: String?)

/** The result sheet after a call from the list: the lead as it is now and the estimated length. */
data class QuickCallSheet(val lead: Lead, val estimatedSec: Int?)

data class QuickCallState(
    val target: QuickCallTarget? = null,
    val lockedBy: CallLock? = null,
    val recent: RecentContact? = null,
    /** Checks passed: place the call to this number. */
    val dialNow: String? = null,
    val sheet: QuickCallSheet? = null,
    val busy: Boolean = false,
    val error: String? = null,
    /** A Not Now or cancelled lead answered: offer to reopen it. */
    val reopen: Lead? = null
)

class QuickCallViewModel(private val repo: LeadRepository) : ViewModel() {
    private val callKey = OnceKey()
    private var asking: String? = null

    /** How long the first return says the call was; a later try would count the time since then too. */
    private var away: Pair<Long, Int?>? = null
    private val _state = MutableStateFlow(QuickCallState())
    val state: StateFlow<QuickCallState> = _state

    /** The call lock (2.5 s at most), then the double-call warning (2 s at most), as on the lead page. */
    fun start(target: QuickCallTarget, force: Boolean = false) {
        _state.value = _state.value.copy(target = target, lockedBy = null, recent = null, error = null)
        viewModelScope.launch {
            val phone = target.phone ?: repo.get(target.leadId).getOrNull()?.lead?.phone
            if (phone.isNullOrBlank()) {
                _state.value = _state.value.copy(target = null)
                return@launch
            }
            val t = target.copy(phone = phone)
            _state.value = _state.value.copy(target = t)
            val lock = withTimeoutOrNull(2_500) { repo.startCallLock(t.leadId, force).getOrNull() }
            if (lock != null && !lock.ok) {
                _state.value = _state.value.copy(lockedBy = lock)
                return@launch
            }
            val recent = withTimeoutOrNull(2_000) { repo.recentContact(t.leadId).getOrNull() }
            _state.value = if (recent != null) _state.value.copy(recent = recent) else _state.value.copy(dialNow = phone)
        }
    }

    fun override() {
        _state.value.target?.let { start(it, force = true) }
    }

    fun callAnyway() {
        val s = _state.value
        val r = s.recent ?: return
        val t = s.target ?: return
        _state.value = s.copy(recent = null, dialNow = t.phone)
        if (r.logAnyway) viewModelScope.launch { repo.logDoubleCall(t.leadId, r.userName.orEmpty(), r.minutesAgo, r.kind) }
    }

    fun cancel() {
        val id = _state.value.target?.leadId
        _state.value = QuickCallState(sheet = _state.value.sheet)
        if (id != null) viewModelScope.launch { repo.endCallLock(id) }
    }

    fun dialed() {
        _state.value = _state.value.copy(dialNow = null, target = null)
    }

    /** The phone could not place the call: nothing is pending and others may call. */
    fun failed(leadId: String) {
        viewModelScope.launch { repo.endCallLock(leadId) }
    }

    /**
     * Back from a call placed from the list: load the lead and ask for the result. With no internet it is tried a few
     * times, and the call stays on the phone ([onKnown] forgets it), so the next return to the app asks again (D395).
     */
    fun back(call: PendingCall, estimatedSec: Int?, onKnown: () -> Unit) {
        if (asking == call.leadId) return
        asking = call.leadId
        val seconds = (away?.takeIf { it.first == call.startedAt } ?: (call.startedAt to estimatedSec).also { away = it }).second
        viewModelScope.launch {
            repo.endCallLock(call.leadId)
            var got = repo.get(call.leadId)
            var tries = 1
            while (got.exceptionOrNull() is ConnectionException && tries < 5) {
                delay(3_000L * tries++)
                got = repo.get(call.leadId)
            }
            asking = null
            if (got.exceptionOrNull() is ConnectionException) return@launch
            onKnown()
            val lead = got.getOrNull()?.lead ?: return@launch
            _state.value = _state.value.copy(sheet = QuickCallSheet(lead, seconds), error = null)
        }
    }

    fun estimate(sec: Int) {
        val s = _state.value.sheet ?: return
        _state.value = _state.value.copy(sheet = s.copy(estimatedSec = sec))
    }

    fun closeSheet() {
        _state.value = _state.value.copy(sheet = null, error = null)
    }

    /** The same writes as the lead page (LeadPageViewModel.saveCall). */
    fun save(call: CallDraft, onDone: () -> Unit) {
        val lead = _state.value.sheet?.lead ?: return
        if (_state.value.busy) return
        val id = lead.id
        _state.value = _state.value.copy(busy = true, error = null)
        viewModelScope.launch {
            val request = callKey.of(call.sameCall(id))
            repo.logCall(id, call.outcome, call.note.ifBlank { null }, call.durationSec, call.direction, call.channel, call.media, request)
                .mapCatching { callId ->
                    VoiceStore.existing()?.callSaved(repo, id, callId)
                    when {
                        call.noMoreCalls -> repo.cancelFollowUp(id).getOrThrow()
                        call.nextAt != null -> repo.scheduleFollowUp(id, call.nextAt, call.note.ifBlank { null }).getOrThrow()
                    }
                    if (call.rating != lead.rating) {
                        val fresh = repo.get(id).getOrThrow().lead ?: lead
                        repo.update(id, mapOf("rating" to call.rating), fresh.version, null).getOrThrow()
                    }
                }
                .onSuccess {
                    callKey.done()
                    val talked = call.outcome == "connected" || (call.channel == "whatsapp" && call.direction == "incoming")
                    _state.value = _state.value.copy(busy = false, sheet = null, reopen = if (talked && call.wasLost) lead else null)
                    onDone()
                }
                .onFailure { _state.value = _state.value.copy(busy = false, error = it.message) }
        }
    }

    fun reopen(onDone: () -> Unit) {
        val lead = _state.value.reopen ?: return
        if (_state.value.busy) return
        _state.value = _state.value.copy(busy = true, error = null)
        viewModelScope.launch {
            repo.reopen(lead.id, null, "Talked on a call")
                .onSuccess {
                    _state.value = _state.value.copy(busy = false, reopen = null)
                    onDone()
                }
                .onFailure { _state.value = _state.value.copy(busy = false, error = it.message) }
        }
    }

    fun dismissReopen() {
        _state.value = _state.value.copy(reopen = null, error = null)
    }

    companion object {
        fun factory(repo: LeadRepository) = viewModelFactory { initializer { QuickCallViewModel(repo) } }
    }
}

/**
 * The call from the list, end to end: the warnings, the call itself (straight away when the app may
 * place calls, else the dial pad) and the result sheet when the person comes back to the app.
 */
@Composable
internal fun QuickCallHost(vm: QuickCallViewModel, lookups: Lookups, zone: ZoneId, onOpenLead: (String) -> Unit, onSaved: () -> Unit) {
    val state by vm.state.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val couldNotOpen = stringResource(S.string.call_could_not_open)
    val saved = stringResource(S.string.call_saved)

    // back from a call placed here; it is kept on the phone, so this works after the app was closed too
    DisposableEffect(lifecycle) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_START) {
                val now = System.currentTimeMillis()
                val p = PendingCallStore.get(context)
                if (p != null && p.source == PendingCall.SOURCE_LIST && p.ready(now)) {
                    vm.back(p, p.secondsAway(now)) {
                        if (PendingCallStore.get(context)?.startedAt == p.startedAt) PendingCallStore.clear(context)
                    }
                    // the phone's call log knows the real length when the app may read it
                    vm.viewModelScope.launch { PendingCallStore.loggedSeconds(context, p)?.let { vm.estimate(it) } }
                }
            }
        }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }

    val place: (String, String, Boolean) -> Unit = { leadId, phone, direct ->
        val uri = Uri.parse("tel:$phone")
        PendingCallStore.start(context, leadId, phone, PendingCall.SOURCE_LIST)
        try {
            try {
                context.startActivity(Intent(if (direct) Intent.ACTION_CALL else Intent.ACTION_DIAL, uri))
            } catch (e: SecurityException) {
                context.startActivity(Intent(Intent.ACTION_DIAL, uri))
            }
        } catch (e: ActivityNotFoundException) {
            PendingCallStore.clear(context)
            vm.failed(leadId)
            Toast.makeText(context, couldNotOpen, Toast.LENGTH_LONG).show()
        }
    }
    val askCall = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        PendingDial.take()?.let { (id, phone) -> place(id, phone, granted) }
    }
    LaunchedEffect(state.dialNow) {
        val phone = state.dialNow ?: return@LaunchedEffect
        val id = state.target?.leadId ?: return@LaunchedEffect
        vm.dialed()
        if (context.checkSelfPermission(Manifest.permission.CALL_PHONE) == PackageManager.PERMISSION_GRANTED) {
            place(id, phone, true)
        } else {
            PendingDial.set(id to phone)
            askCall.launch(Manifest.permission.CALL_PHONE)
        }
    }

    state.lockedBy?.let { lock ->
        val warn = lock.mode == "warn"
        val who = lock.byName?.trim()?.split(Regex("\\s+"))?.firstOrNull().orEmpty()
        AlertDialog(
            onDismissRequest = vm::cancel,
            title = { Text(stringResource(if (warn) S.string.lock_title_warn else S.string.lock_title, who)) },
            text = { Text(stringResource(if (warn) S.string.lock_body_warn else S.string.lock_body, lock.minutes ?: 0)) },
            confirmButton = {
                if (lock.canOverride) {
                    TextButton(onClick = vm::override) { Text(stringResource(S.string.call_anyway)) }
                } else {
                    TextButton(onClick = vm::cancel) { Text(stringResource(S.string.common_ok)) }
                }
            },
            dismissButton = if (lock.canOverride) {
                { TextButton(onClick = vm::cancel) { Text(stringResource(S.string.common_cancel)) } }
            } else {
                null
            }
        )
    }

    state.recent?.let { r ->
        val ago = if (r.minutesAgo < 1) stringResource(S.string.ago_just_now) else stringResource(S.string.ago_minutes, r.minutesAgo)
        AlertDialog(
            onDismissRequest = vm::cancel,
            title = { Text(stringResource(if (r.kind == "call") S.string.double_called else S.string.double_note, r.firstName, ago)) },
            text = {
                Column {
                    r.lastNote?.let { Text("\u201c" + it + "\u201d") }
                    Text(stringResource(S.string.double_body))
                }
            },
            confirmButton = { TextButton(onClick = vm::callAnyway) { Text(stringResource(S.string.call_anyway)) } },
            dismissButton = { TextButton(onClick = vm::cancel) { Text(stringResource(S.string.common_cancel)) } }
        )
    }

    state.sheet?.let { s ->
        val lead = s.lead
        CallResultSheet(
            name = lead.name,
            phone = lead.phone,
            channel = "phone",
            estimatedSec = s.estimatedSec,
            stageKind = lookups.stage(lead.stageId)?.kind ?: "open",
            rating = lead.rating,
            zone = zone,
            busy = state.busy,
            onSave = { draft ->
                vm.save(draft) {
                    Toast.makeText(context, saved, Toast.LENGTH_SHORT).show()
                    onSaved()
                }
            },
            onSkip = vm::closeSheet,
            onOpenLead = {
                vm.closeSheet()
                onOpenLead(lead.id)
            },
            error = state.error,
            leadId = lead.id
        )
    }

    state.reopen?.let { lead ->
        AlertDialog(
            onDismissRequest = vm::dismissReopen,
            title = { Text(stringResource(S.string.call_reopen_title)) },
            text = {
                Column {
                    Text(stringResource(S.string.call_reopen_body, lead.name))
                    state.error?.let { Text(it, color = At.colors.danger.fg) }
                }
            },
            confirmButton = { TextButton(onClick = { vm.reopen(onSaved) }) { Text(stringResource(S.string.pipe_reopen)) } },
            dismissButton = { TextButton(onClick = vm::dismissReopen) { Text(stringResource(S.string.lost_no)) } }
        )
    }
}

/** The number waiting for the call permission answer (the launcher's callback has no arguments of ours). */
private object PendingDial {
    private var value: Pair<String, String>? = null
    fun set(v: Pair<String, String>) {
        value = v
    }
    fun take(): Pair<String, String>? = value.also { value = null }
}
