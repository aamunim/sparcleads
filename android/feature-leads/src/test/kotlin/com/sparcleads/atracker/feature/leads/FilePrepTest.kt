package com.sparcleads.atracker.feature.leads

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.net.Uri
import com.sparcleads.atracker.core.model.PaperRule
import java.io.File
import kotlin.random.Random
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** What a paper's upload rule (D378) does to a picked file. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34])
class FilePrepTest {
    private val context = RuntimeEnvironment.getApplication()

    /** A picture that does not compress well, like a real photo. */
    private fun photo(w: Int, h: Int): Uri {
        val r = Random(1)
        val b = Bitmap.createBitmap(IntArray(w * h) { Color.rgb(r.nextInt(200), 40, r.nextInt(200)) }, w, h, Bitmap.Config.ARGB_8888)
        val f = File(context.cacheDir, "photo.png")
        f.outputStream().use { b.compress(Bitmap.CompressFormat.PNG, 100, it) }
        return Uri.fromFile(f)
    }

    private fun prepare(uri: Uri, rule: PaperRule?) = runBlocking { prepareFile(context, uri, uri.lastPathSegment, rule) }

    @Test
    fun `an exact size keeps the whole photo, with white edges`() {
        val out = prepare(photo(400, 800), PaperRule(width = 300, height = 300))
        val b = BitmapFactory.decodeByteArray(out.bytes, 0, out.bytes.size)
        assertEquals(300 to 300, b.width to b.height)
        assertTrue(Color.green(b.getPixel(5, 150)) > 240)
        assertTrue(Color.green(b.getPixel(150, 150)) < 150)
    }

    @Test
    fun `a picture gets under the limit, or says that it did not`() {
        val small = prepare(photo(800, 600), PaperRule(imgKb = 60))
        assertTrue(small.bytes.size <= 60 * 1024 && !small.tooBig)
        val fixed = prepare(photo(800, 600), PaperRule(width = 1600, height = 1200, imgKb = 10))
        assertTrue(fixed.tooBig)
    }

    @Test
    fun `the wrong kind and a PDF that is too big are refused`() {
        val pdf = Uri.fromFile(File(context.cacheDir, "a.pdf").apply { writeBytes(ByteArray(60 * 1024)) })
        fun why(rule: PaperRule) = (runCatching { prepare(pdf, rule) }.exceptionOrNull() as? PrepError)?.key
        assertEquals("only_image", why(PaperRule(accept = "image")))
        assertEquals("pdf_big", why(PaperRule(pdfKb = 50)))
        assertEquals(null, why(PaperRule(accept = "pdf", pdfKb = 60)))
    }
}
