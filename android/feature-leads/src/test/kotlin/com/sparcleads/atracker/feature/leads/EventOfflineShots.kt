package com.sparcleads.atracker.feature.leads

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
import com.sparcleads.atracker.core.model.WaitingCapture
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Leads captured at an event without internet, waiting on the phone (D319). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h800dp-xhdpi")
class EventOfflineShots {
    @get:Rule val rule = createComposeRule()

    @Test
    fun waitingLeads() {
        fun lead(id: String, name: String, phone: String, error: String? = null) = WaitingCapture(
            id,
            "e1",
            "Dhaka Education Fair",
            "2027-01-15T05:57:00Z",
            buildJsonObject {
                put("name", name)
                put("phone", phone)
            },
            error
        )
        val rows = listOf(
            lead("1", "Afsana Akter", "01300000511"),
            lead("2", "", "01300000512"),
            lead("3", "Chaity Roy", "01300000513", "This was saved on the phone when the event was not open.")
        )
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.fillMaxWidth().background(At.colors.background).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    WaitingCaptures(rows, onSend = {}, onDelete = {})
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/event-offline.png")
    }
}
