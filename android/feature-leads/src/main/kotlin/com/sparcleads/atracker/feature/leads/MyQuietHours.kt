package com.sparcleads.atracker.feature.leads

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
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
import com.sparcleads.atracker.core.data.NotificationRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.MyQuietHours
import com.sparcleads.atracker.core.model.NoticeKind
import com.sparcleads.atracker.core.model.QuietHours
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.RowGroup
import kotlinx.coroutines.launch

/**
 * More → My quiet hours (§2.35 review additions, D265): a person adds their own quiet window to the
 * institution's. It can only make the quiet time longer; urgent notices still come at once.
 */
@Composable
fun MyQuietHoursScreen(notifications: NotificationRepository, isOwner: Boolean, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    val scope = rememberCoroutineScope()
    var loaded by remember { mutableStateOf<MyQuietHours?>(null) }
    var draft by remember { mutableStateOf<QuietHours?>(null) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var tries by remember { mutableIntStateOf(0) }
    var kinds by remember { mutableStateOf<List<NoticeKind>?>(null) }
    var muted by remember { mutableStateOf(emptySet<String>()) }
    LaunchedEffect(isOwner) {
        if (isOwner) {
            notifications.myMuted().onSuccess { muted = it }
            notifications.noticeKinds().onSuccess { kinds = it }
        }
    }
    LaunchedEffect(tries) {
        notifications.myQuietHours().onSuccess {
            loaded = it
            draft = it.mine?.hours()
            loadError = null
        }.onFailure { loadError = it.message }
    }
    MyQuietHoursBody(
        data = loaded,
        draft = draft,
        changed = loaded != null && draft != loaded?.mine?.hours(),
        loadError = loadError,
        error = error,
        saved = saved,
        busy = busy,
        onChange = {
            draft = it
            saved = false
            error = null
        },
        onSave = {
            busy = true
            scope.launch {
                val d = draft
                notifications.setMyQuietHours(d?.let { QuietHours.clock(it.start) }, d?.let { QuietHours.clock(it.end) })
                    .onSuccess {
                        loaded = it
                        draft = it.mine?.hours()
                        saved = true
                    }.onFailure { error = it.message }
                busy = false
            }
        },
        onRetry = { tries++ },
        onBack = onBack,
        kinds = kinds,
        muted = muted,
        onMute = { key, mute ->
            val before = muted
            val next = if (mute) muted + key else muted - key
            muted = next
            error = null
            scope.launch {
                notifications.setMyMuted(next).onFailure { e ->
                    muted = before
                    error = e.message
                }
            }
        }
    )
}

@Composable
fun MyQuietHoursBody(
    data: MyQuietHours?,
    draft: QuietHours?,
    changed: Boolean,
    loadError: String?,
    error: String?,
    saved: Boolean,
    busy: Boolean,
    onChange: (QuietHours?) -> Unit,
    onSave: () -> Unit,
    onRetry: () -> Unit,
    onBack: () -> Unit,
    kinds: List<NoticeKind>? = null,
    muted: Set<String> = emptySet(),
    onMute: (String, Boolean) -> Unit = { _, _ -> }
) {
    val c = At.colors
    val inst = data?.institution?.hours()
    AtScreen(
        stringResource(S.string.mq_title),
        onBack = onBack,
        subtitle = stringResource(S.string.mq_sub),
        bottomBar = data?.let {
            {
                SettingsSaveBar(
                    saved,
                    if (draft?.off ==
                        true
                    ) {
                        S.string.mq_same
                    } else {
                        null
                    },
                    changed && !busy,
                    onSave,
                    hint = S.string.mq_save_hint
                )
            }
        }
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) LoadFailed(loadError, onRetry)
            if (data == null && loadError == null) Loading()
            if (data != null) {
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
                Banner(
                    if (inst == null) {
                        stringResource(S.string.mq_inst_off)
                    } else {
                        stringResource(S.string.mq_inst, clockText(inst.start), clockText(inst.end))
                    },
                    c.info,
                    icon = AtIcons.Moon
                )
                RowGroup(
                    rows = listOf {
                        SwitchLine(stringResource(S.string.mq_own), stringResource(S.string.mq_own_sub), draft != null) { on ->
                            // a new window starts an hour wider than the institution's on each side
                            onChange(
                                if (on) {
                                    inst?.let { QuietHours(wider(it.start, false), wider(it.end, true)) }
                                        ?: QuietHours(21 * 60, 9 * 60)
                                } else {
                                    null
                                }
                            )
                        }
                    }
                )
                if (draft != null) {
                    CapText(stringResource(S.string.mq_mine_cap))
                    RowGroup(
                        rows = listOf(
                            { ClockStep(stringResource(S.string.rs_quiet_start), draft.start) { onChange(draft.copy(start = it)) } },
                            { ClockStep(stringResource(S.string.rs_quiet_end), draft.end) { onChange(draft.copy(end = it)) } }
                        )
                    )
                }
                Text(stringResource(S.string.mq_note), style = At.type.bodySmall, color = c.textMuted)
                if (!kinds.isNullOrEmpty()) {
                    CapText(stringResource(S.string.mq_kinds_cap))
                    Text(stringResource(S.string.mq_kinds_sub), style = At.type.bodySmall, color = c.textMuted)
                    RowGroup(
                        rows = kinds.map { k ->
                            {
                                SwitchLine(localName(k.titleEn, k.titleBn), null, k.key !in muted) { on -> onMute(k.key, !on) }
                            }
                        }
                    )
                }
            }
        }
    }
}

/** An hour earlier or later, round the clock. */
private fun wider(minutes: Int, later: Boolean) = QuietHours.step(QuietHours.step(minutes, later), later)
