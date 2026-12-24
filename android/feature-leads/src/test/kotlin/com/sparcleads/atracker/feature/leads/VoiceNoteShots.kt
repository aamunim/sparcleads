package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.VoiceConfig
import com.sparcleads.atracker.core.model.VoiceRow
import com.sparcleads.atracker.core.model.VoiceSegment
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import java.time.ZoneId
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Voice notes (D369): the recorder, the rows on the lead page and the settings, in Bangla. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1100dp-xhdpi")
class VoiceNoteShots {
    @get:Rule val rule = createComposeRule()

    private val zone = ZoneId.of("Asia/Dhaka")
    private val levels = List(VoiceDesk.BARS) { (it * 7 % 10) / 10f }

    @Test
    fun recorder() {
        rule.setContent {
            AppTheme {
                Column(Modifier.background(At.colors.surface).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    listOf(
                        VoiceDraft("a", "l", "call", VoicePhase.Recording, 42, levels),
                        VoiceDraft("b", "l", "call", VoicePhase.Paused, 42, levels),
                        VoiceDraft("c", "l", "call", VoicePhase.Review, 125, levels),
                        VoiceDraft("d", "l", "call", VoicePhase.Review, 600, levels, full = true)
                    ).forEach { VoiceRecorderPanel(it, null, {}, {}, {}, {}, {}, {}) }
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/voice-recorder.png")
    }

    @Test
    fun rows() {
        val row = VoiceRow("a", "visit", null, 95, "2027-03-01T05:10:00Z", "Asha Rahman", "p", canDelete = true)
        rule.setContent {
            AppTheme {
                Column(Modifier.background(At.colors.surface).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    VoiceLine(row, zone, null, true, {}, {}, {}, {}, {})
                    VoiceLine(row, zone, VoicePlaying("a", true, false, 32_000, 95_000, 1.5f), true, {}, {}, {}, {}, {})
                    VoiceLine(row, zone, VoicePlaying("a"), true, {}, {}, {}, null, {})
                    VoiceLine(row.copy(context = "note", by = null, waiting = true), zone, null, true, {}, {}, {}, {}, {})
                    VoiceLine(
                        row.copy(waiting = true, by = null, error = "Voice notes are turned off."),
                        zone,
                        null,
                        true,
                        {},
                        {},
                        {},
                        {},
                        {}
                    )
                    VoiceLine(row, zone, null, false, {}, {}, {}, {}, {})
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/voice-rows.png")
    }

    @Test
    fun transcripts() {
        val lines = listOf(
            VoiceSegment(0.4, 3.0, "বাবার সাথে কথা হয়েছে, শুক্রবার আসবেন।"),
            VoiceSegment(12.0, 16.0, "বেতন নিয়ে একটু চিন্তায় আছেন।"),
            VoiceSegment(17.5, 20.0, "Science নিতে চায়।"),
            VoiceSegment(24.0, 30.0, "ভাইও এখানে পড়ে।"),
            VoiceSegment(33.0, 36.0, "রবিবার আবার কল দিতে হবে।")
        )
        val row = VoiceRow("a", "call", null, 38, "2027-03-01T05:10:00Z", "Asha Rahman", "p", true, transcript = "done", segments = lines)
        rule.setContent {
            AppTheme {
                Column(Modifier.background(At.colors.surface).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    VoiceLine(row, zone, null, true, {}, {}, {}, {}, {}, true)
                    VoiceLine(row, zone, VoicePlaying("a", true, false, 25_000, 38_000), true, {}, {}, {}, {}, {}, true)
                    listOf("pending", "failed", "limit", "off").forEach {
                        VoiceLine(row.copy(transcript = it, segments = emptyList()), zone, null, true, {}, {}, {}, {}, {}, true)
                    }
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/voice-transcripts.png")
    }

    @Test
    fun settings() {
        rule.setContent {
            AppTheme { VoiceSettingsBody(VoiceConfig(), true, null, null, false, false, {}, {}, {}, {}) }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/voice-settings.png")
    }
}
