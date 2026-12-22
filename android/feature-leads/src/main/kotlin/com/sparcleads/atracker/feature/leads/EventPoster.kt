package com.sparcleads.atracker.feature.leads

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** What is printed on the poster at the stall (§6.5.3 D, D320). */
internal data class PosterText(
    val institution: String,
    val event: String,
    /** "15 Jan 2027 · Bashundhara, Dhaka" */
    val whereWhen: String,
    val url: String,
    val accent: Int? = null,
    val logo: Bitmap? = null
)

/**
 * The QR poster as a one-page PDF, A4 or A5. It is for visitors, so it is always in Bangla and
 * English, whatever the app's language. Every size is a share of the page width.
 */
internal object EventPoster {
    private const val BLUE = 0xFF1D4ED8.toInt()
    private const val BLUE_DARKEST = 0.55

    /** White text needs a dark enough colour under it; a light brand colour falls back to blue. */
    fun band(accent: Int?): Int {
        val a = accent ?: return BLUE
        val light = (0.299 * Color.red(a) + 0.587 * Color.green(a) + 0.114 * Color.blue(a)) / 255
        return if (light > BLUE_DARKEST) BLUE else a
    }

    private fun text(
        c: Canvas,
        s: String,
        x: Float,
        y: Float,
        width: Float,
        size: Float,
        color: Int,
        bold: Boolean = false,
        lines: Int = 2
    ): Float {
        if (s.isBlank()) return 0f
        val p = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            textSize = size
            this.color = color
            typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
        }
        val l = StaticLayout.Builder.obtain(s, 0, s.length, p, width.toInt())
            .setAlignment(Layout.Alignment.ALIGN_CENTER)
            .setMaxLines(lines)
            .setEllipsize(android.text.TextUtils.TruncateAt.END)
            .build()
        c.save()
        c.translate(x, y)
        l.draw(c)
        c.restore()
        return l.height.toFloat()
    }

    fun draw(c: Canvas, w: Float, h: Float, t: PosterText) {
        val accent = band(t.accent)
        val ink = Color.rgb(17, 24, 39)
        val soft = Color.rgb(75, 85, 99)
        val fill = Paint(Paint.ANTI_ALIAS_FLAG)
        c.drawColor(Color.WHITE)
        val bandH = h * 0.17f
        fill.color = accent
        c.drawRect(0f, 0f, w, bandH, fill)
        val m = w * 0.07f
        var left = m
        t.logo?.let { b ->
            val box = bandH * 0.6f
            val k = minOf(box / b.width, box / b.height)
            val plate = RectF(m, (bandH - box) / 2, m + box, (bandH + box) / 2)
            fill.color = Color.WHITE
            c.drawRoundRect(RectF(plate).apply { inset(-w * 0.012f, -w * 0.012f) }, w * 0.02f, w * 0.02f, fill)
            val lw = b.width * k
            val lh = b.height * k
            c.drawBitmap(
                b,
                null,
                RectF(
                    plate.centerX() - lw / 2,
                    plate.centerY() - lh / 2,
                    plate.centerX() + lw / 2,
                    plate.centerY() + lh / 2
                ),
                null
            )
            left = m + box + w * 0.03f
        }
        text(c, t.institution, left, bandH * 0.28f, w - left - m, w * 0.05f, Color.WHITE, bold = true)

        val inner = w - 2 * m
        var y = bandH + h * 0.03f
        y += text(c, t.event, m, y, inner, w * 0.055f, ink, bold = true)
        y += text(c, t.whereWhen, m, y, inner, w * 0.03f, soft) + h * 0.015f
        y += text(c, "ভর্তির তথ্য পেতে স্ক্যান করুন", m, y, inner, w * 0.062f, accent, bold = true)
        y += text(c, "Scan to register", m, y, inner, w * 0.04f, ink) + h * 0.02f

        // the QR takes what is left above the steps
        val foot = h * 0.17f
        val side = minOf(w * 0.62f, h - foot - y)
        val x = (w - side) / 2
        val pad = side * 0.035f
        fill.color = accent
        c.drawRoundRect(RectF(x - pad, y - pad, x + side + pad, y + side + pad), pad * 1.5f, pad * 1.5f, fill)
        fill.color = Color.WHITE
        c.drawRect(x, y, x + side, y + side, fill)
        // H: a printed poster gets creased and wet
        val q = QRCodeWriter().encode(
            t.url,
            BarcodeFormat.QR_CODE,
            0,
            0,
            mapOf(EncodeHintType.ERROR_CORRECTION to ErrorCorrectionLevel.H, EncodeHintType.MARGIN to 3)
        )
        val cell = side / q.width
        fill.color = Color.BLACK
        fill.isAntiAlias = false
        for (i in 0 until q.width) {
            for (j in 0 until q.height) {
                if (q.get(i, j)) c.drawRect(x + i * cell, y + j * cell, x + (i + 1) * cell, y + (j + 1) * cell, fill)
            }
        }
        y = h - foot + h * 0.045f
        y += text(c, "১. ফোনের ক্যামেরা খুলুন   ২. কোডের ওপর ধরুন   ৩. নাম ও মোবাইল লিখুন", m, y, inner, w * 0.031f, ink) + h * 0.006f
        y += text(c, "Open the camera, point it at the code, then write your name and mobile.", m, y, inner, w * 0.025f, soft) + h * 0.006f
        text(c, t.url.substringAfter("://"), m, y, inner, w * 0.026f, soft, lines = 1)
    }

    suspend fun write(context: Context, t: PosterText, a5: Boolean): File = withContext(Dispatchers.IO) {
        val (w, h) = if (a5) 420 to 595 else 595 to 842
        val pdf = PdfDocument()
        val page = pdf.startPage(PdfDocument.PageInfo.Builder(w, h, 1).create())
        draw(page.canvas, w.toFloat(), h.toFloat(), t)
        pdf.finishPage(page)
        val dir = File(context.cacheDir, "documents").apply { mkdirs() }
        dir.listFiles()?.forEach { it.delete() }
        val file = File(dir, if (a5) "QR-poster-A5.pdf" else "QR-poster-A4.pdf")
        file.outputStream().use { pdf.writeTo(it) }
        pdf.close()
        file
    }

    fun logo(bytes: ByteArray): Bitmap? = BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
}
