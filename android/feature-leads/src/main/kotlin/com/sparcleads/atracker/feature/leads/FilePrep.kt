package com.sparcleads.atracker.feature.leads

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import android.media.ExifInterface
import android.net.Uri
import android.provider.OpenableColumns
import com.sparcleads.atracker.core.model.EffectiveRule
import com.sparcleads.atracker.core.model.FileKind
import com.sparcleads.atracker.core.model.UploadPlan
import java.io.ByteArrayOutputStream
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** A picked file, ready to upload: JPEG for pictures, the bytes as they are for PDFs. */
internal class PreparedFile(
    val name: String,
    val mime: String,
    val extension: String,
    val bytes: ByteArray,
    val width: Int?,
    val height: Int?,
    val originalBytes: Int?
)

/** Why a picked file was not prepared: the key matches the server's errors where they overlap. */
internal class PrepError(val key: String, val limitKb: Int? = null) : Exception(key)

/** The file's name and size as the picker reports them. */
internal fun pickedInfo(context: Context, uri: Uri): Pair<String, Long?> {
    var name: String? = null
    var size: Long? = null
    runCatching {
        context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                name = c.getString(0)
                if (!c.isNull(1)) size = c.getLong(1)
            }
        }
    }
    return (name ?: uri.lastPathSegment?.substringAfterLast('/') ?: "file") to size
}

/**
 * Makes a picked picture or PDF follow the upload rule (§2.48): pictures are turned upright, cropped to the
 * exact size or shrunk to the longest side, laid on white and saved as JPEG at the highest quality that fits
 * the KB limit; PDFs are checked against their limit (compressing PDFs comes with the PDF tools).
 */
internal suspend fun prepareFile(context: Context, uri: Uri, rule: EffectiveRule, nameHint: String? = null): PreparedFile =
    withContext(Dispatchers.IO) {
        val (pickedName, size) = pickedInfo(context, uri)
        val name = nameHint ?: pickedName
        val kind = UploadPlan.kindOf(context.contentResolver.getType(uri), name)
        UploadPlan.acceptError(rule, kind)?.let { throw PrepError(it) }
        if (kind == FileKind.Pdf) {
            val bytes = context.contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: throw PrepError("unreadable")
            // Over its limit: the server shrinks it when iLovePDF is ready, up to what storage takes.
            val limitKb = if (rule.pdfCompress) UploadPlan.MAX_FILE_KB else rule.pdfMaxKb
            if (bytes.size > limitKb * 1024L) throw PrepError("pdf_too_big", limitKb)
            return@withContext PreparedFile(name, "application/pdf", "pdf", bytes, null, null, null)
        }
        val image = prepareImage(context, uri, rule)
        PreparedFile(
            name = name.substringBeforeLast('.', name) + ".jpg",
            mime = "image/jpeg",
            extension = "jpg",
            bytes = image.first,
            width = image.second.width,
            height = image.second.height,
            originalBytes = size?.coerceAtMost(Int.MAX_VALUE.toLong())?.toInt()
        )
    }

private class Size(val width: Int, val height: Int)

private fun prepareImage(context: Context, uri: Uri, rule: EffectiveRule): Pair<ByteArray, Size> {
    val resolver = context.contentResolver
    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    resolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
    if (bounds.outWidth <= 0 || bounds.outHeight <= 0) throw PrepError("unreadable")
    val turn = runCatching {
        resolver.openInputStream(uri)?.use {
            when (ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)) {
                ExifInterface.ORIENTATION_ROTATE_90 -> 90
                ExifInterface.ORIENTATION_ROTATE_180 -> 180
                ExifInterface.ORIENTATION_ROTATE_270 -> 270
                else -> 0
            }
        } ?: 0
    }.getOrDefault(0)
    val sideways = turn == 90 || turn == 270
    val srcW = if (sideways) bounds.outHeight else bounds.outWidth
    val srcH = if (sideways) bounds.outWidth else bounds.outHeight
    val first = UploadPlan.plan(srcW, srcH, rule)
    val sample = UploadPlan.sampleSize(first.cropW, first.cropH, first.width, first.height)
    var bmp = resolver.openInputStream(uri)?.use {
        BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
    } ?: throw PrepError("unreadable")
    if (turn != 0) {
        val turned = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, Matrix().apply { postRotate(turn.toFloat()) }, true)
        if (turned != bmp) bmp.recycle()
        bmp = turned
    }
    val plan = UploadPlan.plan(bmp.width, bmp.height, rule)
    var outW = plan.width
    var outH = plan.height
    val exact = rule.width != null && rule.height != null
    val limit = rule.imgMaxKb * 1024
    var best: ByteArray? = null
    // Shrink only when no quality step fits and the size is not fixed (at most three times).
    repeat(4) { round ->
        val canvasBmp = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888)
        Canvas(canvasBmp).apply {
            drawColor(Color.WHITE)
            drawBitmap(
                bmp,
                Rect(plan.cropX, plan.cropY, plan.cropX + plan.cropW, plan.cropY + plan.cropH),
                Rect(0, 0, outW, outH),
                Paint(Paint.FILTER_BITMAP_FLAG)
            )
        }
        for (q in UploadPlan.QUALITY_STEPS) {
            val bytes = ByteArrayOutputStream().use { s ->
                canvasBmp.compress(Bitmap.CompressFormat.JPEG, q, s)
                s.toByteArray()
            }
            best = bytes
            if (bytes.size <= limit) break
        }
        canvasBmp.recycle()
        val fits = (best?.size ?: 0) <= limit
        if (fits || exact || round == 3) {
            bmp.recycle()
            return best!! to Size(outW, outH)
        }
        outW = (outW * 0.8).toInt().coerceAtLeast(1)
        outH = (outH * 0.8).toInt().coerceAtLeast(1)
    }
    bmp.recycle()
    return best!! to Size(outW, outH)
}
