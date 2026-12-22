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
import com.sparcleads.atracker.core.model.AdmissionTest
import com.sparcleads.atracker.core.model.LeadTest
import com.sparcleads.atracker.core.model.MeritRow
import com.sparcleads.atracker.core.model.TestSlot
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import com.sparcleads.atracker.core.ui.AtCard
import java.time.ZoneId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The times of a test, and what the applicant booked and answered (D317). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h800dp-xhdpi")
class TestSlotsShots {
    @get:Rule val rule = createComposeRule()
    private val zone = ZoneId.of("Asia/Dhaka")

    @Test
    fun readsTheTypedTime() {
        assertEquals("2027-01-15T04:30:00Z", slotAt("2027-01-15", "10:30", zone))
        assertEquals("2027-01-15T04:00:00Z", slotAt("2027-01-15", "10", zone))
        assertNull(slotAt("2027-01-15", "25:00", zone))
        assertNull(slotAt("15-01-2027", "10:00", zone))
    }

    @Test
    fun times() {
        val test = AdmissionTest(
            "t",
            "Science test",
            courseId = "c",
            bookingOpen = true,
            remindSms = true,
            slots = listOf(
                TestSlot("1", "2027-01-15T04:00:00Z", "মূল ক্যাম্পাস", 40, 40),
                TestSlot("2", "2027-01-16T04:00:00Z", null, 40, 12)
            )
        )
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.fillMaxWidth().background(At.colors.background).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    TestSlotsBlock(test, zone, onRemind = {}) {}
                    AtCard {
                        LeadTestLine(
                            LeadTest(
                                "t",
                                "Science test",
                                "2027-01-15T04:00:00Z",
                                admitCardNo = "S0001",
                                marks = 82.0,
                                status = "published",
                                merit = MeritRow(rank = 3, status = "selected"),
                                selfBooked = true,
                                answer = "accepted",
                                answerAt = "2027-01-20T05:00:00Z",
                                answerName = "Afsana Akter"
                            ),
                            zone
                        )
                    }
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/test-slots.png")
    }
}
