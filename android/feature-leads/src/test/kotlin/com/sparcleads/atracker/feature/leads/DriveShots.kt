package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.DriveLink
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import java.time.ZoneId
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Google Drive: not connected, ready, and disconnected at Google (D371). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1100dp-xhdpi")
class DriveShots {
    @get:Rule val rule = createComposeRule()

    private val ready = DriveLink(
        "ready",
        "office@test.invalid",
        at = "2026-12-22T05:00:00Z",
        by = "Asha",
        folder = "https://drive.google.com/drive/folders/1"
    )

    @Composable
    private fun Card(d: DriveLink) = DriveBody(
        d,
        ZoneId.of("Asia/Dhaka"),
        enabled = true,
        asking = false,
        onConnect = {},
        onOpen = {},
        onTest = {},
        onRemove = {}
    )

    @Test
    fun drive() {
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.fillMaxWidth().background(At.colors.background).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Card(DriveLink())
                    Card(ready)
                    Card(ready.copy(state = "broken"))
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/drive.png")
    }
}
