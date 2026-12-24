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
import com.sparcleads.atracker.core.model.FilePlan
import com.sparcleads.atracker.core.model.PaperRule
import java.io.ByteArrayOutputStream
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** A picked file, ready to send: JPEG for pictures, the bytes as they are for the rest. */
internal class PreparedFile(val name: String, val mime: String, val extension: String, val bytes: ByteArray) {
    /** The picture could not be made as small as its paper asks. */
    var tooBig = false
}

/** Why a picked file was not prepared: type, big, unreadable, only_image, only_pdf or pdf_big. */
internal class PrepError(val key: String) : Exception(key)

private fun picked(context: Context, uri: Uri): Pair<String, Long?> {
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
 * Pictures are turned upright, made smaller and saved as JPEG; PDF and audio go as they are, up to 35 MB. A paper's
 * [rule] (D378) decides what is taken, the size of a picture and how many KB it may be.
 */
internal suspend fun prepareFile(context: Context, uri: Uri, nameHint: String? = null, rule: PaperRule? = null): PreparedFile =
    withContext(Dispatchers.IO) {
        val (pickedName, size) = picked(context, uri)
        val name = nameHint ?: pickedName
        val type = context.contentResolver.getType(uri)
        val kind = FilePlan.kindOf(type, name) ?: throw PrepError("type")
        rule?.refuses(kind)?.let { throw PrepError(it) }
        if (kind == "image") {
            val bytes = picture(context, uri, rule)
            return@withContext PreparedFile(name.substringBeforeLast('.', name) + ".jpg", "image/jpeg", "jpg", bytes).apply {
                tooBig = rule?.imgKb?.let { bytes.size > it * 1024 } == true
            }
        }
        if ((size ?: 0) > FilePlan.MAX_BYTES) throw PrepError("big")
        val bytes = context.contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: throw PrepError("unreadable")
        if (bytes.isEmpty()) throw PrepError("unreadable")
        if (bytes.size > FilePlan.MAX_BYTES) throw PrepError("big")
        if (kind == "pdf") {
            if (rule?.pdfKb?.let { bytes.size > it * 1024 } == true) throw PrepError("pdf_big")
            PreparedFile(name, "application/pdf", "pdf", bytes)
        } else {
            PreparedFile(name, FilePlan.audioMime(type, name), FilePlan.extension(name).ifEmpty { "m4a" }, bytes)
        }
    }

private fun picture(context: Context, uri: Uri, rule: PaperRule?): ByteArray {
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
    val options = BitmapFactory.Options().apply { inSampleSize = FilePlan.sample(bounds.outWidth, bounds.outHeight) }
    var bmp = resolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, options) } ?: throw PrepError("unreadable")
    if (turn != 0) {
        val turned = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, Matrix().apply { postRotate(turn.toFloat()) }, true)
        if (turned != bmp) bmp.recycle()
        bmp = turned
    }
    val exact = rule?.size
    val limit = rule?.imgKb?.let { it * 1024 }
    var (w, h) = exact ?: FilePlan.fit(bmp.width, bmp.height)
    var best = ByteArray(0)
    // a picture without an exact size may also get smaller when the quality alone is not enough
    repeat(if (exact == null && limit != null) 4 else 1) {
        // white under it: a see-through PNG would turn black
        val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val (x, y, pw, ph) = if (exact == null) listOf(0, 0, w, h) else FilePlan.place(bmp.width, bmp.height, exact)
        Canvas(out).apply {
            drawColor(Color.WHITE)
            drawBitmap(bmp, null, Rect(x, y, x + pw, y + ph), Paint(Paint.FILTER_BITMAP_FLAG))
        }
        for (q in if (limit == null) listOf(FilePlan.JPEG_QUALITY) else FilePlan.QUALITY_STEPS) {
            best = ByteArrayOutputStream().use { s ->
                out.compress(Bitmap.CompressFormat.JPEG, q, s)
                s.toByteArray()
            }
            if (limit == null || best.size <= limit) break
        }
        out.recycle()
        if (limit == null || best.size <= limit) {
            bmp.recycle()
            return best
        }
        w = maxOf(1, w * 4 / 5)
        h = maxOf(1, h * 4 / 5)
    }
    bmp.recycle()
    return best
}
