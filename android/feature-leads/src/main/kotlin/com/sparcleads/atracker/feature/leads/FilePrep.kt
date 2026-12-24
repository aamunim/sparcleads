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
import java.io.ByteArrayOutputStream
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** A picked file, ready to send: JPEG for pictures, the bytes as they are for the rest. */
internal class PreparedFile(val name: String, val mime: String, val extension: String, val bytes: ByteArray)

/** Why a picked file was not prepared: type, big or unreadable. */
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

/** Pictures are turned upright, made smaller and saved as JPEG; PDF and audio go as they are, up to 35 MB. */
internal suspend fun prepareFile(context: Context, uri: Uri, nameHint: String? = null): PreparedFile = withContext(Dispatchers.IO) {
    val (pickedName, size) = picked(context, uri)
    val name = nameHint ?: pickedName
    val type = context.contentResolver.getType(uri)
    val kind = FilePlan.kindOf(type, name) ?: throw PrepError("type")
    if (kind == "image") {
        return@withContext PreparedFile(name.substringBeforeLast('.', name) + ".jpg", "image/jpeg", "jpg", picture(context, uri))
    }
    if ((size ?: 0) > FilePlan.MAX_BYTES) throw PrepError("big")
    val bytes = context.contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: throw PrepError("unreadable")
    if (bytes.isEmpty()) throw PrepError("unreadable")
    if (bytes.size > FilePlan.MAX_BYTES) throw PrepError("big")
    if (kind == "pdf") {
        PreparedFile(name, "application/pdf", "pdf", bytes)
    } else {
        PreparedFile(name, FilePlan.audioMime(type, name), FilePlan.extension(name).ifEmpty { "m4a" }, bytes)
    }
}

private fun picture(context: Context, uri: Uri): ByteArray {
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
    val (w, h) = FilePlan.fit(bmp.width, bmp.height)
    // white under it: a see-through PNG would turn black
    val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
    Canvas(out).apply {
        drawColor(Color.WHITE)
        drawBitmap(bmp, null, Rect(0, 0, w, h), Paint(Paint.FILTER_BITMAP_FLAG))
    }
    bmp.recycle()
    return ByteArrayOutputStream().use { s ->
        out.compress(Bitmap.CompressFormat.JPEG, FilePlan.JPEG_QUALITY, s)
        out.recycle()
        s.toByteArray()
    }
}
