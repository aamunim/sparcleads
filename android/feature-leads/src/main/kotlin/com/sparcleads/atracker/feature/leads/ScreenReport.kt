package com.sparcleads.atracker.feature.leads

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.os.Build
import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.sparcleads.atracker.core.data.CrashReporter
import com.sparcleads.atracker.core.data.LeadRepository
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ShotArea
import com.sparcleads.atracker.core.model.SupportFile
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtButton
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.AtTopBar
import com.sparcleads.atracker.core.ui.Banner
import com.sparcleads.atracker.core.ui.FilterPill
import com.sparcleads.atracker.core.ui.OutlinedTextField
import java.io.ByteArrayOutputStream
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Covers a part of the picture for good: the pixels under it are not sent. */
internal fun Bitmap.hide(a: ShotArea): Bitmap = copy(Bitmap.Config.ARGB_8888, true).also {
    val paint = Paint().apply { color = Color.DKGRAY }
    Canvas(it).drawRect(
        a.left.toFloat(),
        a.top.toFloat(),
        (a.left + a.width).toFloat(),
        (a.top + a.height).toFloat(),
        paint
    )
}

internal fun Bitmap.cut(a: ShotArea): Bitmap = Bitmap.createBitmap(this, a.left, a.top, a.width, a.height)

/**
 * The picture made with three fingers (§8.3, D381), over the page it shows, so nothing typed there is lost.
 * Parts can be covered or cut away; Send opens a 🐞 topic in the support chat.
 */
@Composable
fun ScreenReport(repo: LeadRepository, shot: Bitmap, onClose: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var sending by remember(shot) { mutableStateOf(false) }
    var error by remember(shot) { mutableStateOf<String?>(null) }
    val sentText = stringResource(S.string.shot_sent)
    val noText = stringResource(S.string.shot_no_text)
    ScreenReportBody(shot, sending, error, onClose) { picture, text ->
        sending = true
        error = null
        scope.launch {
            val bytes = withContext(Dispatchers.Default) {
                ByteArrayOutputStream().use {
                    picture.compress(Bitmap.CompressFormat.JPEG, 80, it)
                    it.toByteArray()
                }
            }
            val version = runCatching { context.packageManager.getPackageInfo(context.packageName, 0).versionName }.getOrNull()
            val info = mapOf(
                "app" to (version ?: "?"),
                "android" to Build.VERSION.RELEASE,
                "device" to "${Build.MANUFACTURER} ${Build.MODEL}",
                "screen" to (CrashReporter.screen ?: "")
            )
            repo.supportUpload(bytes, "jpg", "image/jpeg").mapCatching { path ->
                repo.supportSend(text.ifBlank { noText }, listOf(SupportFile(path, "image")), null, "bug", info).getOrThrow()
            }.onSuccess {
                Toast.makeText(context, sentText, Toast.LENGTH_LONG).show()
                onClose()
            }.onFailure { error = it.message }
            sending = false
        }
    }
}

@Composable
internal fun ScreenReportBody(shot: Bitmap, sending: Boolean, error: String?, onClose: () -> Unit, onSend: (Bitmap, String) -> Unit) {
    val c = At.colors
    // the picture after each change, the newest last
    var steps by remember(shot) { mutableStateOf(listOf(shot)) }
    var cutting by remember { mutableStateOf(false) }
    var text by remember(shot) { mutableStateOf("") }
    var box by remember(shot) { mutableStateOf<Pair<Offset, Offset>?>(null) }
    val now = steps.last()
    BackHandler(onBack = onClose)
    Column(
        Modifier.fillMaxSize().background(c.background)
            // the page underneath must not feel these touches
            .pointerInput(Unit) { awaitPointerEventScope { while (true) awaitPointerEvent() } }
            .safeDrawingPadding().imePadding()
    ) {
        AtTopBar(stringResource(S.string.shot_title), onBack = onClose)
        Column(Modifier.weight(1f).padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Banner(stringResource(S.string.shot_warning), c.warn, icon = AtIcons.TriangleAlert)
            error?.let { Banner(it, c.danger, icon = AtIcons.TriangleAlert) }
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                FilterPill(stringResource(S.string.shot_hide), !cutting, { cutting = false }, icon = AtIcons.EyeOff)
                FilterPill(stringResource(S.string.shot_cut), cutting, { cutting = true }, icon = AtIcons.Square)
                if (steps.size > 1) {
                    FilterPill(stringResource(S.string.shot_undo), false, { steps = steps.dropLast(1) }, icon = AtIcons.Undo2)
                }
            }
            Text(
                stringResource(if (cutting) S.string.shot_cut_d else S.string.shot_hide_d),
                style = At.type.bodySmall,
                color = c.textMuted
            )
            Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                Image(
                    remember(now) { now.asImageBitmap() },
                    stringResource(S.string.shot_title),
                    Modifier
                        .aspectRatio(now.width.toFloat() / now.height, matchHeightConstraintsFirst = now.height > now.width)
                        .pointerInput(now, cutting, sending) {
                            if (sending) return@pointerInput
                            detectDragGestures(
                                onDragStart = { box = it to it },
                                onDragCancel = { box = null },
                                onDragEnd = {
                                    val area = box?.let { (a, b) ->
                                        ShotArea.of(a.x to a.y, b.x to b.y, size.width, size.height, now.width, now.height)
                                    }
                                    box = null
                                    if (area != null) steps = (steps + if (cutting) now.cut(area) else now.hide(area)).takeLast(6)
                                }
                            ) { change, _ ->
                                change.consume()
                                box = box?.copy(second = change.position)
                            }
                        }
                        .drawWithContent {
                            drawContent()
                            box?.let { (a, b) ->
                                val at = Offset(minOf(a.x, b.x), minOf(a.y, b.y))
                                val area = Size(maxOf(a.x, b.x) - at.x, maxOf(a.y, b.y) - at.y)
                                drawRect(c.primary, at, area, alpha = 0.25f)
                                drawRect(c.primary, at, area, style = Stroke(2.dp.toPx()))
                            }
                        },
                    contentScale = ContentScale.FillBounds
                )
            }
        }
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            OutlinedTextField(
                value = text,
                onValueChange = { text = it.take(4000) },
                placeholder = { Text(stringResource(S.string.shot_what)) },
                maxLines = 4,
                modifier = Modifier.fillMaxWidth()
            )
            AtButton(
                stringResource(if (sending) S.string.shot_sending else S.string.shot_send),
                { onSend(now, text.trim()) },
                Modifier.fillMaxWidth(),
                enabled = !sending,
                icon = AtIcons.Send
            )
        }
    }
}
