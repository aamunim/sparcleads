package com.sparcleads.atracker

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.data.SecurityRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ExportJob
import com.sparcleads.atracker.core.model.InstitutionLifecycle
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtCard
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtScreen
import com.sparcleads.atracker.core.ui.AtSheet
import com.sparcleads.atracker.core.ui.AtSpace
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.ButtonKind
import com.sparcleads.atracker.core.ui.CapText
import com.sparcleads.atracker.core.ui.Pill
import com.sparcleads.atracker.core.ui.Segmented
import com.sparcleads.atracker.core.ui.Tone
import java.io.File
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonPrimitive

private val dcZone: ZoneId = ZoneId.of("Asia/Dhaka")

/** "26 Dec 2026" from a timestamptz, in Dhaka time. */
internal fun dcDate(iso: String?): String = iso?.let {
    runCatching {
        OffsetDateTime.parse(it).atZoneSameInstant(dcZone).format(DateTimeFormatter.ofPattern("d MMM yyyy", Locale.getDefault()))
    }.getOrNull()
} ?: "—"

@Composable
private fun dcStatus(status: String): Pair<String, Tone> {
    val c = At.colors
    return when (status) {
        "trial" -> stringResource(S.string.dc_st_trial) to c.info
        "active" -> stringResource(S.string.dc_st_active) to c.ok
        "past_due" -> stringResource(S.string.dc_st_past_due) to c.warn
        "grace" -> stringResource(S.string.dc_st_grace) to c.warn
        "read_only" -> stringResource(S.string.dc_st_read_only) to c.warn
        "closing" -> stringResource(S.string.dc_st_closing) to c.danger
        "pending_deletion" -> stringResource(S.string.dc_st_pending_deletion) to c.danger
        else -> status to c.neutral
    }
}

/** Files of one export being fetched. */
internal data class DcDownload(val jobId: String, val done: Int, val total: Int)

/** What waits for the authenticator code. */
private sealed interface DcStep {
    data object Export : DcStep
    data class Close(val typed: String, val now: Boolean) : DcStep
}

/** Settings → Institution → Data & closing (§1.27, D244): full export with downloads, request and cancel closing. */
@Composable
fun DataClosingScreen(leads: LeadRepository, security: SecurityRepository, onSecurity: () -> Unit, onBack: () -> Unit) {
    BackHandler(onBack = onBack)
    var view by remember { mutableStateOf<InstitutionLifecycle?>(null) }
    var loadError by remember { mutableStateOf<String?>(null) }
    var tries by remember { mutableIntStateOf(0) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var message by remember { mutableStateOf<String?>(null) }
    var need2fa by remember { mutableStateOf(false) }
    var codeFor by remember { mutableStateOf<DcStep?>(null) }
    var codeError by remember { mutableStateOf<String?>(null) }
    var closeSheet by remember { mutableStateOf(false) }
    var cancelAsk by remember { mutableStateOf(false) }
    var downloading by remember { mutableStateOf<DcDownload?>(null) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val wrongCode = stringResource(S.string.mfa_wrong_code)
    val startedMsg = stringResource(S.string.dc_export_started)
    val cancelledMsg = stringResource(S.string.dc_closing_cancelled)
    val closingSetMsg = stringResource(S.string.dc_closing_set)
    val shareTitle = stringResource(S.string.dc_share_title)

    LaunchedEffect(tries) {
        leads.institutionLifecycle().onSuccess {
            view = it
            loadError = null
        }.onFailure { loadError = it.message }
    }
    // while an export is being prepared, look again every 5 seconds
    LaunchedEffect(view?.running?.id, view?.running?.progress) {
        if (view?.running != null) {
            delay(5_000)
            tries++
        }
    }

    suspend fun run(step: DcStep) {
        when (step) {
            DcStep.Export -> leads.exportStart().onSuccess { message = startedMsg }.onFailure { error = it.message }
            is DcStep.Close -> leads.requestClosing(step.typed, step.now).onSuccess { r ->
                closeSheet = false
                message = closingSetMsg.format(dcDate((r["closing_at"] as? JsonPrimitive)?.content))
            }.onFailure { error = it.message }
        }
        tries++
    }

    /** Runs a step now when this sign-in passed two-step, otherwise asks for the code first. */
    fun confirmThen(step: DcStep) {
        error = null
        message = null
        if (view?.confirmed == true) {
            busy = true
            scope.launch {
                run(step)
                busy = false
            }
            return
        }
        busy = true
        scope.launch {
            val factor = security.verifiedAuthenticator().getOrNull()
            busy = false
            if (factor == null) need2fa = true else codeFor = step
        }
    }

    codeFor?.let { step ->
        CodeDialog(
            title = stringResource(S.string.dc_confirm_title),
            busy = busy,
            error = codeError,
            onDismiss = {
                codeFor = null
                codeError = null
            },
            onConfirm = { code ->
                busy = true
                codeError = null
                scope.launch {
                    val factor = security.verifiedAuthenticator().getOrNull()
                    val ok = factor != null && security.verify(factor, code).isSuccess
                    if (ok) {
                        codeFor = null
                        run(step)
                    } else {
                        codeError = wrongCode
                    }
                    busy = false
                }
            }
        )
    }
    if (cancelAsk) {
        AlertDialog(
            onDismissRequest = { cancelAsk = false },
            title = { Text(stringResource(S.string.dc_cancel_closing_q)) },
            text = { Text(stringResource(S.string.dc_cancel_closing_body)) },
            confirmButton = {
                TextButton(onClick = {
                    cancelAsk = false
                    busy = true
                    scope.launch {
                        leads.cancelClosing().onSuccess { message = cancelledMsg }.onFailure { error = it.message }
                        busy = false
                        tries++
                    }
                }) { Text(stringResource(S.string.dc_cancel_closing)) }
            },
            dismissButton = { TextButton(onClick = { cancelAsk = false }) { Text(stringResource(S.string.dc_keep_open)) } }
        )
    }
    val v = view
    if (closeSheet && v != null) {
        DcCloseSheet(v, busy, error, onConfirm = { typed, now ->
            confirmThen(DcStep.Close(typed, now))
        }, onDismiss = { closeSheet = false })
    }

    DataClosingBody(
        view = v,
        loadError = loadError,
        busy = busy,
        error = if (closeSheet) null else error,
        message = message,
        need2fa = need2fa,
        downloading = downloading,
        onRetry = {
            loadError = null
            tries++
        },
        onExport = { confirmThen(DcStep.Export) },
        onCancelExport = { job ->
            busy = true
            scope.launch {
                leads.exportCancel(job.id).onFailure { error = it.message }
                busy = false
                tries++
            }
        },
        onDownload = { job ->
            error = null
            downloading = DcDownload(job.id, 0, job.files.size)
            scope.launch {
                val files = dcDownload(context, leads, job) { done -> downloading = DcDownload(job.id, done, job.files.size) }
                downloading = null
                files.onSuccess { list -> dcShare(context, list, shareTitle) }.onFailure { error = it.message }
                tries++
            }
        },
        onClose = {
            error = null
            closeSheet = true
        },
        onCancelClosing = { cancelAsk = true },
        onSecurity = onSecurity,
        onBack = onBack
    )
}

/** Fetches every file of a ready export into the shared cache folder. */
private suspend fun dcDownload(context: Context, leads: LeadRepository, job: ExportJob, onProgress: (Int) -> Unit): Result<List<File>> {
    leads.exportMarkDownloaded(job.id).onFailure { return Result.failure(it) }
    val stamp = job.readyAt?.let { runCatching { OffsetDateTime.parse(it).atZoneSameInstant(dcZone).toLocalDate() }.getOrNull() }
        ?: LocalDate.now(dcZone)
    val dir = withContext(Dispatchers.IO) {
        File(context.cacheDir, "exports").apply {
            mkdirs()
            listFiles()?.filter { it.name.startsWith("institution-") }?.forEach { it.delete() }
        }
    }
    val out = mutableListOf<File>()
    job.files.forEachIndexed { i, f ->
        val bytes = leads.exportFile(f.path).getOrElse { return Result.failure(it) }
        out += withContext(Dispatchers.IO) { File(dir, "institution-$stamp-${f.name}").apply { writeBytes(bytes) } }
        onProgress(i + 1)
    }
    return Result.success(out)
}

private fun dcShare(context: Context, files: List<File>, title: String) {
    val uris = ArrayList<Uri>(files.map { FileProvider.getUriForFile(context, context.packageName + ".files", it) })
    val send = Intent(if (uris.size == 1) Intent.ACTION_SEND else Intent.ACTION_SEND_MULTIPLE).apply {
        type = "text/csv"
        if (uris.size == 1) putExtra(Intent.EXTRA_STREAM, uris[0]) else putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    runCatching { context.startActivity(Intent.createChooser(send, title)) }
}

@Composable
internal fun DataClosingBody(
    view: InstitutionLifecycle?,
    loadError: String?,
    busy: Boolean,
    error: String?,
    message: String?,
    need2fa: Boolean,
    downloading: DcDownload?,
    onRetry: () -> Unit,
    onExport: () -> Unit,
    onCancelExport: (ExportJob) -> Unit,
    onDownload: (ExportJob) -> Unit,
    onClose: () -> Unit,
    onCancelClosing: () -> Unit,
    onSecurity: () -> Unit,
    onBack: () -> Unit
) {
    val c = At.colors
    AtScreen(stringResource(S.string.dc_title), onBack = onBack, subtitle = stringResource(S.string.dc_sub)) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(AtSpace.screen),
            verticalArrangement = Arrangement.spacedBy(AtSpace.gap)
        ) {
            if (loadError != null) SetLoadFailed(loadError, onRetry)
            if (view == null && loadError == null) SetLoading()
            if (view != null) {
                if (need2fa) {
                    Banner(
                        stringResource(S.string.dc_need_2fa),
                        c.warn,
                        icon = AtIcons.ShieldCheck,
                        action = stringResource(S.string.dc_open_security),
                        onAction = onSecurity
                    )
                }
                if (message != null) Banner(message, c.ok, icon = AtIcons.CircleCheck)
                if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)

                CapText(stringResource(S.string.dc_status), Modifier.padding(start = 4.dp))
                AtCard {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(view.name, style = At.type.title, color = c.text, modifier = Modifier.weight(1f))
                        val (label, tone) = dcStatus(view.status)
                        Pill(label, tone)
                    }
                    if (view.paidUntil != null && !view.closing) {
                        Text(stringResource(S.string.dc_paid_until, dcDate(view.paidUntil)), style = At.type.bodySmall, color = c.textMuted)
                    }
                    if (view.closing) {
                        Banner(
                            stringResource(S.string.dc_closing_banner, dcDate(view.closingAt), dcDate(view.deletionAfter)),
                            c.danger,
                            icon = AtIcons.TriangleAlert
                        )
                        if (view.canClose) {
                            AtButton(
                                stringResource(S.string.dc_cancel_closing),
                                onCancelClosing,
                                Modifier.fillMaxWidth(),
                                kind = ButtonKind.Outline,
                                icon = AtIcons.RotateCcw,
                                enabled = !busy
                            )
                        }
                    }
                }

                CapText(stringResource(S.string.dc_export), Modifier.padding(start = 4.dp, top = 4.dp))
                AtCard {
                    if (!view.canExport) {
                        Text(stringResource(S.string.dc_export_owner_only), style = At.type.body, color = c.textMuted)
                    } else {
                        Text(stringResource(S.string.dc_export_body, view.keepDays), style = At.type.body, color = c.textBody)
                        Text(stringResource(S.string.dc_export_today, view.exportsToday), style = At.type.caption, color = c.textMuted)
                        when {
                            view.running != null -> Text(
                                stringResource(S.string.dc_export_running),
                                style = At.type.bodySmall,
                                color = c.info.fg
                            )
                            view.exportsToday >= InstitutionLifecycle.MAX_EXPORTS_A_DAY ->
                                Text(stringResource(S.string.dc_export_limit), style = At.type.bodySmall, color = c.warn.fg)
                        }
                        AtButton(
                            stringResource(S.string.dc_export_start),
                            onExport,
                            Modifier.fillMaxWidth(),
                            icon = AtIcons.Download,
                            enabled = view.canStartExport && !busy
                        )
                        if (!view.confirmed) Text(stringResource(S.string.dc_code_note), style = At.type.caption, color = c.textMuted)
                    }
                }
                if (view.canExport) {
                    CapText(stringResource(S.string.dc_exports), Modifier.padding(start = 4.dp, top = 4.dp))
                    if (view.jobs.isEmpty()) {
                        Text(
                            stringResource(S.string.dc_no_exports),
                            style = At.type.bodySmall,
                            color = c.textMuted,
                            modifier = Modifier.padding(start = 4.dp)
                        )
                    }
                    view.jobs.forEach { job ->
                        DcJobCard(job, busy || downloading != null, downloading?.takeIf { it.jobId == job.id }, onCancelExport, onDownload)
                    }
                }

                CapText(stringResource(S.string.dc_close), Modifier.padding(start = 4.dp, top = 4.dp))
                AtCard(border = c.danger.fg.copy(alpha = 0.35f)) {
                    when {
                        !view.canClose -> Text(stringResource(S.string.dc_close_owner_only), style = At.type.body, color = c.textMuted)
                        view.closing -> Text(
                            stringResource(S.string.dc_closing_banner, dcDate(view.closingAt), dcDate(view.deletionAfter)),
                            style = At.type.body,
                            color = c.textBody
                        )
                        else -> {
                            Text(stringResource(S.string.dc_close_body, view.pendingDays), style = At.type.body, color = c.textBody)
                            if (!view.canCloseNow) {
                                Text(
                                    stringResource(S.string.dc_close_not_now),
                                    style = At.type.bodySmall,
                                    color = c.textMuted
                                )
                            }
                            AtButton(
                                stringResource(S.string.dc_close_button),
                                onClose,
                                Modifier.fillMaxWidth(),
                                kind = ButtonKind.DangerOutline,
                                icon = AtIcons.Ban,
                                enabled = view.canCloseNow && !busy
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun DcJobCard(
    job: ExportJob,
    busy: Boolean,
    downloading: DcDownload?,
    onCancel: (ExportJob) -> Unit,
    onDownload: (ExportJob) -> Unit
) {
    val c = At.colors
    val (label, tone) = when (job.status) {
        "queued" -> stringResource(S.string.dc_job_queued) to c.neutral
        "running" -> stringResource(S.string.dc_job_running, job.progress) to c.info
        "ready" -> stringResource(S.string.dc_job_ready) to c.ok
        "failed" -> stringResource(S.string.dc_job_failed) to c.danger
        "cancelled" -> stringResource(S.string.dc_job_cancelled) to c.neutral
        else -> stringResource(S.string.dc_job_expired) to c.neutral
    }
    AtCard {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(dcDate(job.createdAt), style = At.type.name, color = c.text, modifier = Modifier.weight(1f))
            Pill(label, tone)
        }
        if (job.running) {
            Box(Modifier.fillMaxWidth().height(6.dp).clip(RoundedCornerShape(3.dp)).background(c.surfaceMuted)) {
                Box(Modifier.fillMaxWidth(job.progress.coerceIn(2, 100) / 100f).fillMaxHeight().background(c.info.fg))
            }
        }
        if (job.ready) {
            Text(
                stringResource(S.string.dc_job_files, job.files.size, job.rows.toInt(), InstitutionLifecycle.size(job.bytes)),
                style = At.type.bodySmall,
                color = c.textBody
            )
            Text(
                listOfNotNull(
                    stringResource(S.string.dc_job_kept, dcDate(job.expiresAt)),
                    if (job.downloads > 0) stringResource(S.string.dc_job_downloads, job.downloads) else null
                ).joinToString(" · "),
                style = At.type.caption,
                color = c.textMuted
            )
        }
        if (job.status == "failed" && !job.error.isNullOrBlank()) Text(job.error.orEmpty(), style = At.type.caption, color = c.danger.fg)
        if (job.by.isNotBlank()) Text(stringResource(S.string.dc_job_by, job.by), style = At.type.caption, color = c.textMuted)
        when {
            job.running -> AtButton(stringResource(S.string.dc_cancel_export), {
                onCancel(job)
            }, kind = ButtonKind.Outline, enabled = !busy, compact = true)
            job.ready && downloading != null -> Text(
                stringResource(S.string.dc_downloading, downloading.done, downloading.total),
                style = At.type.bodySmall,
                color = c.info.fg
            )
            job.ready -> AtButton(
                stringResource(S.string.dc_download),
                { onDownload(job) },
                Modifier.fillMaxWidth(),
                kind = ButtonKind.Tonal,
                icon = AtIcons.Share2,
                enabled = !busy
            )
        }
    }
}

/** Type the name, pick when, then the authenticator code. */
@Composable
internal fun DcCloseSheet(
    view: InstitutionLifecycle,
    busy: Boolean,
    error: String?,
    onConfirm: (String, Boolean) -> Unit,
    onDismiss: () -> Unit
) {
    var typed by remember { mutableStateOf("") }
    var now by remember { mutableStateOf(view.paidUntil == null) }
    val c = At.colors
    AtSheet(
        stringResource(S.string.dc_close),
        onDismiss = onDismiss,
        buttons = {
            AtButton(
                stringResource(S.string.dc_close_confirm),
                { onConfirm(typed, now) },
                Modifier.fillMaxWidth(),
                kind = ButtonKind.Danger,
                enabled = view.nameMatches(typed) && !busy
            )
        }
    ) {
        Text(stringResource(S.string.dc_close_body, view.pendingDays), style = At.type.body, color = c.textBody)
        if (view.paidUntil != null) {
            Text(stringResource(S.string.dc_close_when), style = At.type.label, color = c.text)
            Segmented(
                listOf(
                    "end" to stringResource(S.string.dc_close_at_end, dcDate(view.paidUntil)),
                    "now" to stringResource(S.string.dc_close_now)
                ),
                if (now) "now" else "end",
                { now = it == "now" }
            )
        }
        Text(stringResource(S.string.dc_close_type, view.name), style = At.type.label, color = c.text)
        SetField(stringResource(S.string.dc_close_name), typed, { typed = it.take(120) })
        if (!view.confirmed) Text(stringResource(S.string.dc_code_note), style = At.type.caption, color = c.textMuted)
        if (error != null) Banner(error, c.danger, icon = AtIcons.TriangleAlert)
    }
}
