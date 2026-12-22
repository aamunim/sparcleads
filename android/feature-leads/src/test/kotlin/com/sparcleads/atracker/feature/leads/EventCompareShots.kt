package com.sparcleads.atracker.feature.leads

import android.graphics.Bitmap
import android.graphics.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.EventCompare
import com.sparcleads.atracker.core.model.EventCompareRow
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import java.time.ZoneId
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Events side by side, and the printed QR poster (D320). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h800dp-xhdpi")
class EventCompareShots {
    @get:Rule val rule = createComposeRule()

    @Test
    fun compare() {
        val at = "2027-01-15T04:00:00Z"
        val d = EventCompare(
            listOf(2027, 2026),
            listOf(
                EventCompareRow("1", "Dhaka Education Fair", at, 142, 120, 22, 35, 96, 14, 45000.0, 316.9, 3214.3),
                EventCompareRow("2", "School Seminar, Mirpur", at, 60, 58, 2, 0, 40, 9, 6000.0, 100.0, 666.67),
                EventCompareRow("3", "Open Day", at, 25, 20, 5, 12, 8, 0)
            )
        )
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.fillMaxWidth().background(At.colors.background).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    EventCompareBody(d, null, ZoneId.of("Asia/Dhaka"), onYear = {}, onOpen = {})
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/event-compare.png")
    }

    @Test
    fun poster() {
        val w = 595
        val h = 842
        val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        EventPoster.draw(
            Canvas(bitmap),
            w.toFloat(),
            h.toFloat(),
            PosterText(
                "টেস্ট কলেজ অব এডুকেশন",
                "Dhaka Education Fair 2027",
                "15 Jan, 10:00 AM · Bashundhara",
                "https://app.example/e/ABCD2345"
            )
        )
        rule.setContent { Image(bitmap.asImageBitmap(), null, Modifier.fillMaxWidth()) }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/event-poster.png")
    }
}
