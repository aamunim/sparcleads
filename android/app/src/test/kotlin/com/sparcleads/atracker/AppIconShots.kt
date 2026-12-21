package com.sparcleads.atracker

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.colorResource
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The launcher icon (D299) as launchers mask it: circle, rounded square, and the splash; plus the notification icon. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "w600dp-h260dp-xhdpi")
class AppIconShots {
    @get:Rule val rule = createComposeRule()

    @Test
    fun appIcon() {
        rule.setContent {
            val blue = colorResource(R.color.ic_launcher_background)
            Row(
                Modifier.background(Color(0xFFF4F6FA)).padding(24.dp),
                horizontalArrangement = Arrangement.spacedBy(24.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                listOf(CircleShape, RoundedCornerShape(28.dp)).forEach { shape ->
                    Image(
                        painterResource(R.drawable.ic_launcher_foreground),
                        null,
                        Modifier.size(108.dp).clip(shape).background(blue)
                    )
                }
                // the splash: the same cap on the full blue
                Box(Modifier.size(120.dp, 200.dp).background(blue), contentAlignment = Alignment.Center) {
                    Image(painterResource(R.drawable.ic_launcher_foreground), null, Modifier.size(108.dp))
                }
                Box(Modifier.size(48.dp).background(Color(0xFF333333)), contentAlignment = Alignment.Center) {
                    Image(painterResource(R.drawable.ic_stat_notify), null, Modifier.size(24.dp))
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/app-icon.png")
    }
}
