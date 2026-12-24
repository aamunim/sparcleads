package com.sparcleads.atracker.feature.leads

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.ShotArea
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Voice notes in the support chat and the picture made with three fingers (D381). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h800dp-xhdpi")
class SupportShots {
    @get:Rule val rule = createComposeRule()

    private fun page(): Bitmap = Bitmap.createBitmap(720, 1500, Bitmap.Config.ARGB_8888).also {
        val canvas = Canvas(it)
        canvas.drawColor(Color.rgb(230, 236, 250))
        val paint = android.graphics.Paint().apply { color = Color.WHITE }
        for (i in 0..5) canvas.drawRect(40f, 120f + i * 220, 680f, 300f + i * 220, paint)
    }

    @Test
    fun report() {
        rule.setContent {
            AppTheme { ScreenReportBody(page().hide(ShotArea(40, 120, 640, 180)), false, null, {}, { _, _ -> }) }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/support-shot.png")
    }

    @Test
    fun voice() {
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.fillMaxWidth().background(At.colors.background).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    SupportVoiceLine("me/a.m4a")
                    VoiceChip(42) {}
                    VoiceRecorderPanel(
                        VoiceDraft("d", VoiceDesk.SUPPORT, VoiceDesk.SUPPORT, VoicePhase.Review, 42),
                        null,
                        {},
                        {},
                        {},
                        {},
                        {},
                        {},
                        S.string.support_voice_add
                    )
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/support-voice.png")
    }

    @Test
    fun coveredAndCut() {
        val p = page()
        val hidden = p.hide(ShotArea(100, 150, 50, 50))
        assertEquals(Color.WHITE, p.getPixel(110, 160))
        assertEquals(Color.DKGRAY, hidden.getPixel(110, 160))
        assertEquals(Color.WHITE, hidden.getPixel(160, 160))
        val cut = hidden.cut(ShotArea(100, 150, 300, 200))
        assertEquals(300 to 200, cut.width to cut.height)
        assertEquals(Color.DKGRAY, cut.getPixel(5, 5))
    }
}
