package com.sparcleads.atracker.feature.leads

import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import androidx.compose.foundation.layout.Column
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import androidx.core.content.FileProvider
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.Csv
import com.sparcleads.atracker.core.model.Xlsx
import com.sparcleads.atracker.core.ui.AtIcons
import com.sparcleads.atracker.core.ui.ListLine
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** A report as a table, ready to share as CSV, Excel or PDF (§4.7 "export CSV / Excel / PDF"). */
internal class ReportTable(
    val title: String,
    val subtitle: String,
    val header: List<String>,
    val rows: List<List<Any?>>,
    /** More sheets, in an Excel file only. */
    val more: List<ReportTable> = emptyList()
)

internal object ReportExport {
    /** Writes the table in [format] ("csv", "xlsx" or "pdf") under the cache and opens the share sheet. */
    suspend fun share(context: Context, t: ReportTable, baseName: String, format: String) {
        val safe = baseName.replace(Regex("[^A-Za-z0-9._-]+"), "-").trim('-').ifBlank { "report" }
        val file = withContext(Dispatchers.IO) {
            val dir = File(context.cacheDir, "exports").apply { mkdirs() }
            dir.listFiles()?.forEach { it.delete() }
            File(dir, "$safe.$format").apply {
                when (format) {
                    "xlsx" -> writeBytes(Xlsx.write((listOf(t) + t.more).map { Xlsx.Sheet(it.title, listOf(it.header) + it.rows) }))
                    "pdf" -> writePdf(this, t)
                    else -> writeText(Csv.write(t.header, t.rows.map { r -> r.map { it?.toString() } }), Charsets.UTF_8)
                }
            }
        }
        val uri = FileProvider.getUriForFile(context, context.packageName + ".files", file)
        val send = Intent(Intent.ACTION_SEND).apply {
            type = when (format) {
                "xlsx" -> "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
                "pdf" -> "application/pdf"
                else -> "text/csv"
            }
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_SUBJECT, t.title)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        context.startActivity(Intent.createChooser(send, context.getString(S.string.exp_share)))
    }

    private fun paint(size: Float, bold: Boolean = false, color: Int = Color.BLACK) = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = size
        this.color = color
        typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
    }

    private fun layout(s: String, width: Int, p: TextPaint, align: Layout.Alignment = Layout.Alignment.ALIGN_NORMAL, lines: Int = 3) =
        StaticLayout.Builder.obtain(s, 0, s.length, p, width.coerceAtLeast(1)).setAlignment(align).setIncludePad(false)
            .setMaxLines(lines).setEllipsize(TextUtils.TruncateAt.END).build()

    /**
     * A4 landscape, the header row repeated on every page, numbers to the right. Text goes through [StaticLayout],
     * so Bangla is shaped by the system fonts. The first column gets more room; long cells wrap to three lines.
     */
    private fun writePdf(file: File, t: ReportTable) {
        val pw = 842
        val ph = 595
        val margin = 28
        val width = pw - 2 * margin
        val cols = t.header.size.coerceAtLeast(1)
        val firstW = if (cols == 1) width else (width * 0.28f).toInt().coerceAtLeast(width / cols)
        val otherW = if (cols == 1) 0 else (width - firstW) / (cols - 1)
        fun colX(i: Int) = margin + if (i == 0) 0 else firstW + (i - 1) * otherW
        fun colW(i: Int) = if (i == 0) firstW else otherW
        val pTitle = paint(14f, bold = true)
        val pSub = paint(9f, color = Color.DKGRAY)
        val pHead = paint(8.5f, bold = true)
        val pCell = paint(8.5f)
        val pFoot = paint(7.5f, color = Color.GRAY)
        val line = Paint().apply {
            color = Color.LTGRAY
            strokeWidth = 0.5f
        }
        val doc = PdfDocument()
        var pageNo = 0
        var page: PdfDocument.Page? = null
        var y = 0f
        fun cellLayouts(cells: List<Any?>, p: TextPaint) = cells.mapIndexed { i, v ->
            val s = when (v) {
                null -> ""
                is Double -> if (v == Math.floor(v) && kotlin.math.abs(v) < 1e15) "%,d".format(v.toLong()) else "%,.2f".format(v)
                is Number -> "%,d".format(v.toLong())
                else -> v.toString()
            }
            layout(s, colW(i) - 6, p, if (v is Number) Layout.Alignment.ALIGN_OPPOSITE else Layout.Alignment.ALIGN_NORMAL)
        }
        fun drawRow(ls: List<StaticLayout>) {
            val c = page!!.canvas
            ls.forEachIndexed { i, l ->
                c.save()
                c.translate(colX(i) + 3f, y + 3f)
                l.draw(c)
                c.restore()
            }
            y += (ls.maxOfOrNull { it.height } ?: 10) + 6f
            c.drawLine(margin.toFloat(), y, (pw - margin).toFloat(), y, line)
        }
        fun newPage() {
            page?.let { doc.finishPage(it) }
            pageNo++
            page = doc.startPage(PdfDocument.PageInfo.Builder(pw, ph, pageNo).create())
            val c = page!!.canvas
            y = margin.toFloat()
            if (pageNo == 1) {
                val lt = layout(t.title, width, pTitle, lines = 2)
                c.save()
                c.translate(margin.toFloat(), y)
                lt.draw(c)
                c.restore()
                y += lt.height + 4f
                if (t.subtitle.isNotBlank()) {
                    val ls = layout(t.subtitle, width, pSub, lines = 4)
                    c.save()
                    c.translate(margin.toFloat(), y)
                    ls.draw(c)
                    c.restore()
                    y += ls.height + 8f
                }
            }
            val foot = layout("${t.title} · $pageNo", width, pFoot, Layout.Alignment.ALIGN_OPPOSITE, 1)
            c.save()
            c.translate(margin.toFloat(), (ph - margin + 8).toFloat())
            foot.draw(c)
            c.restore()
            drawRow(cellLayouts(t.header, pHead))
        }
        newPage()
        t.rows.forEach { row ->
            val ls = cellLayouts(row, pCell)
            val h = (ls.maxOfOrNull { it.height } ?: 10) + 6f
            if (y + h > ph - margin) newPage()
            drawRow(ls)
        }
        page?.let { doc.finishPage(it) }
        file.outputStream().use { doc.writeTo(it) }
        doc.close()
    }
}

/** Pick CSV, Excel or PDF. */
@Composable
internal fun ExportDialog(onDismiss: () -> Unit, onPick: (String) -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(S.string.rpx_title)) },
        text = {
            Column {
                ListLine(stringResource(S.string.rpx_xlsx), stringResource(S.string.rpx_xlsx_d), leading = {
                    androidx.compose.material3.Icon(AtIcons.FileSpreadsheet, null)
                }, onClick = { onPick("xlsx") })
                ListLine(stringResource(S.string.rpx_pdf), stringResource(S.string.rpx_pdf_d), leading = {
                    androidx.compose.material3.Icon(AtIcons.FileText, null)
                }, onClick = { onPick("pdf") })
                ListLine(stringResource(S.string.rpx_csv), stringResource(S.string.rpx_csv_d), leading = {
                    androidx.compose.material3.Icon(AtIcons.List, null)
                }, onClick = { onPick("csv") })
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(S.string.common_close)) } }
    )
}
