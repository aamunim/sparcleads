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
import com.sparcleads.atracker.core.model.OnlinePay
import com.sparcleads.atracker.core.model.OnlineRefund
import com.sparcleads.atracker.core.model.PayAttempt
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import java.time.ZoneId
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Settings → Online payment: the state and the last tries (D318). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h800dp-xhdpi")
class OnlinePayShots {
    @get:Rule val rule = createComposeRule()

    @Test
    fun onlinePay() {
        val at = "2026-12-22T05:00:00Z"
        val d = OnlinePay(
            provider = "bkash",
            live = false,
            ready = true,
            moduleOn = true,
            recent = listOf(
                PayAttempt(at, "1", "Afsana Akter", 5000.0, "succeeded"),
                PayAttempt(at, "2", "Babul Mia", 1200.0, "failed", "Cancelled by the payer."),
                PayAttempt(at, "4", "Dipa Das", 5000.0, "succeeded", "Paid twice: this link was already paid.", id = "a4", loose = true),
                PayAttempt(at, "5", "Emon Ali", 800.0, "succeeded", id = "a5", refund = OnlineRefund("r", 800.0, "done")),
                PayAttempt(at, "3", "Chaity Roy", 100.0, "pending", live = false)
            )
        )
        rule.setContent {
            AppTheme {
                Column(
                    Modifier.fillMaxWidth().background(At.colors.background).padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    OnlinePayStatus(d)
                    OnlinePayStatus(d.copy(live = true))
                    OnlinePayRecent(d, ZoneId.of("Asia/Dhaka"))
                    listOf("working", "failed", "unknown").forEach { s ->
                        OnlineRefundState(OnlineRefund("r", 1000.0, s, "Insufficient Balance", gateway = "bKash")) {}
                    }
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/online-pay.png")
    }
}
