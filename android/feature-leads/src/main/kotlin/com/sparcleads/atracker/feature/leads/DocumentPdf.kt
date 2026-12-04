package com.sparcleads.atracker.feature.leads

import android.content.Context
import android.content.Intent
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import androidx.core.content.FileProvider
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel
import com.sparcleads.atracker.core.model.DocBlock
import com.sparcleads.atracker.core.model.DocumentText
import com.sparcleads.atracker.core.model.IssuedDocument
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject

/**
 * Draws a document (§3.16) as a PDF with Android's [PdfDocument]. Text goes through [StaticLayout], so
 * the system fonts shape Bangla conjuncts. A4 and A5 break onto more pages; 80 mm is one long page.
 */
internal object DocumentPdf {
    private class Item(val height: Float, val draw: (Canvas, Float, Float) -> Unit)

    private fun pageSize(page: String): Pair<Int, Int> = when (page) {
        "A4" -> 595 to 842
        "80mm" -> 227 to 0
        else -> 420 to 595
    }

    private fun paint(size: Float, bold: Boolean = false, color: Int = Color.BLACK) = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = size
        this.color = color
        typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
    }

    private fun text(s: String, width: Int, p: TextPaint, align: Layout.Alignment = Layout.Alignment.ALIGN_NORMAL): Item {
        val layout = StaticLayout.Builder.obtain(s, 0, s.length, p, width).setAlignment(align).setIncludePad(false).build()
        return Item(layout.height.toFloat() + 4f) { c, x, y ->
            c.save()
            c.translate(x, y)
            layout.draw(c)
            c.restore()
        }
    }

    private fun align(a: String?) = when (a) {
        "center" -> Layout.Alignment.ALIGN_CENTER
        "end" -> Layout.Alignment.ALIGN_OPPOSITE
        else -> Layout.Alignment.ALIGN_NORMAL
    }

    private fun row(left: String, right: String, width: Int, p: TextPaint): Item {
        val l = text(left, (width * 0.65f).toInt(), p)
        val r = text(right, (width * 0.35f).toInt(), p, Layout.Alignment.ALIGN_OPPOSITE)
        return Item(maxOf(l.height, r.height)) { c, x, y ->
            l.draw(c, x, y)
            r.draw(c, x + width * 0.65f, y)
        }
    }

    private fun line(width: Int): Item = Item(8f) { c, x, y ->
        c.drawLine(
            x,
            y + 4f,
            x + width,
            y + 4f,
            Paint().apply {
                color = Color.GRAY
                strokeWidth = 0.6f
            }
        )
    }

    private fun qr(content: String, size: Int, caption: String, width: Int): Item {
        val m = QRCodeWriter().encode(
            content,
            BarcodeFormat.QR_CODE,
            0,
            0,
            mapOf(
                EncodeHintType.ERROR_CORRECTION to ErrorCorrectionLevel.M,
                EncodeHintType.MARGIN to 1
            )
        )
        val cell = size.toFloat() / m.width
        val cap = text(caption, width, paint(7f, color = Color.DKGRAY), Layout.Alignment.ALIGN_CENTER)
        val black = Paint().apply {
            color = Color.BLACK
            style = Paint.Style.FILL
        }
        return Item(size + cap.height + 4f) { c, x, y ->
            val left = x + (width - size) / 2f
            for (i in 0 until m.width) {
                for (j in 0 until m.height) {
                    if (m.get(i, j)) c.drawRect(left + i * cell, y + j * cell, left + (i + 1) * cell, y + (j + 1) * cell, black)
                }
            }
            cap.draw(c, x, y + size + 2f)
        }
    }

    private fun items(doc: IssuedDocument, v: Map<String, String>, width: Int, narrow: Boolean, copy: String?): List<Item> {
        val bn = doc.template.language == "bn"
        fun t(en: String, b: String) = if (bn) b else en
        val scale = if (narrow) 0.85f else 1f
        val out = mutableListOf<Item>()
        copy?.let { out += text(it, width, paint(8f * scale, color = Color.DKGRAY), Layout.Alignment.ALIGN_OPPOSITE) }
        if (doc.status == "void") {
            out += text(t("VOID", "বাতিল"), width, paint(22f * scale, true, Color.rgb(185, 28, 28)), Layout.Alignment.ALIGN_CENTER)
        }
        doc.template.blocks.forEach { b: DocBlock ->
            when (b.type) {
                "header" -> {
                    out += text(v["institute"].orEmpty(), width, paint(16f * scale, true), Layout.Alignment.ALIGN_CENTER)
                    listOf(v["address"], v["office_phone"]).filter {
                        !it.isNullOrBlank()
                    }.joinToString(" · ").takeIf { it.isNotEmpty() }?.let {
                        out += text(it, width, paint(9f * scale, color = Color.DKGRAY), Layout.Alignment.ALIGN_CENTER)
                    }
                    out += line(width)
                }
                "text", "footer" -> {
                    val size = when (b.size) {
                        "title" -> 15f
                        "small" -> 8.5f
                        else -> if (b.type == "footer") 8.5f else 11f
                    } * scale
                    val s = DocumentText.fill(b.text.orEmpty(), v).trim()
                    if (s.isNotEmpty()) {
                        if (b.type == "footer") out += line(width)
                        out += text(s, width, paint(size, b.bold == true), align(b.align ?: if (b.type == "footer") "center" else null))
                    }
                }
                "table" -> out += table(b.table, doc, width, paint(9.5f * scale), paint(9.5f * scale, true), bn)
                "qr" -> v["qr_verify"]?.takeIf { it.isNotEmpty() }?.let {
                    out += qr(it, if (narrow) 70 else 80, t("Scan to verify", "যাচাই করতে স্ক্যান করুন"), width)
                }
                "signature" -> out += Item(46f) { c, x, y ->
                    val w = width * 0.4f
                    c.drawLine(
                        x + width - w,
                        y + 30f,
                        x + width,
                        y + 30f,
                        Paint().apply {
                            color = Color.BLACK
                            strokeWidth = 0.6f
                        }
                    )
                    text(t("Signature", "স্বাক্ষর"), w.toInt(), paint(8.5f * scale), Layout.Alignment.ALIGN_CENTER).draw(
                        c,
                        x + width - w,
                        y + 32f
                    )
                }
                else -> out += Item(12f) { _, _, _ -> }
            }
        }
        return out
    }

    private fun table(kind: String?, doc: IssuedDocument, width: Int, p: TextPaint, bold: TextPaint, bn: Boolean): List<Item> {
        fun t(en: String, b: String) = if (bn) b else en
        fun num(o: JsonObject?, k: String) = DocumentText.text(o?.get(k))
        val out = mutableListOf<Item>()
        when (kind) {
            "payments" -> {
                out += row(t("Receipt · method", "রসিদ · মাধ্যম"), t("Amount", "পরিমাণ"), width, bold)
                (doc.tables["payments"] as? JsonArray)?.forEach { e ->
                    val o = e as? JsonObject
                    val sign = if (DocumentText.text(o?.get("kind")) == "refund") "−" else ""
                    out += row(num(o, "receipt_no") + " · " + num(o, "method"), sign + "৳" + num(o, "amount"), width, p)
                }
            }
            "fees" -> (doc.tables["fees"] as? JsonArray)?.forEach { e ->
                val o = e as? JsonObject
                out += row(num(o, "name"), "৳" + num(o, "amount"), width, p)
            }
            else -> {
                val o = doc.tables["totals"] as? JsonObject
                listOf(
                    t("Full fee", "পূর্ণ ফি") to "full",
                    t("Discount", "ছাড়") to "discount",
                    t("Final fee", "চূড়ান্ত ফি") to "final",
                    t("Paid", "পরিশোধিত") to "paid",
                    t("Due", "বাকি") to "due"
                ).forEach { (label, key) ->
                    num(o, key).takeIf { it.isNotEmpty() }?.let { out += row(label, "৳$it", width, if (key == "due") bold else p) }
                }
            }
        }
        return out + line(width)
    }

    /** Writes the PDF into the shared documents folder and returns it. */
    suspend fun write(context: Context, doc: IssuedDocument, verifyBase: String?): File = withContext(Dispatchers.IO) {
        val (pw, ph) = pageSize(doc.template.page)
        val narrow = doc.template.page == "80mm"
        val margin = if (narrow) 10f else 32f
        val width = (pw - 2 * margin).toInt()
        val v = DocumentText.documentValues(doc, verifyBase)
        val bn = doc.template.language == "bn"
        val copies = if (doc.template.copies == 2) {
            listOf(if (bn) "অফিস কপি" else "Office copy", if (bn) "শিক্ষার্থীর কপি" else "Student copy")
        } else {
            listOf(null)
        }
        val pdf = PdfDocument()
        var pageNo = 0
        copies.forEach { copy ->
            val list = items(doc, v, width, narrow, copy)
            val height = if (ph == 0) (list.sumOf { it.height.toDouble() } + 2 * margin).toInt() else ph
            var page = pdf.startPage(PdfDocument.PageInfo.Builder(pw, height, ++pageNo).create())
            var y = margin
            list.forEach { item ->
                if (ph > 0 && y + item.height > ph - margin && y > margin) {
                    pdf.finishPage(page)
                    page = pdf.startPage(PdfDocument.PageInfo.Builder(pw, height, ++pageNo).create())
                    y = margin
                }
                item.draw(page.canvas, margin, y)
                y += item.height
            }
            pdf.finishPage(page)
        }
        val dir = File(context.cacheDir, "documents").apply { mkdirs() }
        dir.listFiles()?.forEach { it.delete() } // only the newest document is kept on the phone
        val file = File(dir, doc.number.replace(Regex("[^A-Za-z0-9_-]"), "_") + ".pdf")
        file.outputStream().use { pdf.writeTo(it) }
        pdf.close()
        file
    }

    fun share(context: Context, file: File, chooserTitle: String) {
        val uri = FileProvider.getUriForFile(context, context.packageName + ".files", file)
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "application/pdf"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_SUBJECT, file.nameWithoutExtension)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        context.startActivity(Intent.createChooser(send, chooserTitle).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}
