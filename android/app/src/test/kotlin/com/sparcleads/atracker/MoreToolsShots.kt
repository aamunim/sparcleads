package com.sparcleads.atracker

import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.FormEntry
import com.sparcleads.atracker.core.model.MyPushStatus
import com.sparcleads.atracker.core.model.OptOut
import com.sparcleads.atracker.core.model.PushDevice
import com.sparcleads.atracker.core.model.PushHealthRow
import com.sparcleads.atracker.core.model.PushLast
import com.sparcleads.atracker.core.model.PushWeek
import com.sparcleads.atracker.core.model.SpeedStep
import com.sparcleads.atracker.core.model.WhatsNewEntry
import com.sparcleads.atracker.core.ui.AppTheme
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** More tab tools (D227) in Bangla, with made-up sample data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1100dp-xhdpi")
class MoreToolsShots {
    @get:Rule val rule = createComposeRule()

    private val now = Instant.parse("2026-12-10T10:00:00Z")

    private fun shot(name: String, dark: Boolean = false, content: @Composable () -> Unit) {
        rule.setContent { AppTheme(darkTheme = dark) { content() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/$name.png")
    }

    @Config(qualifiers = "bn-w390dp-h2600dp-xhdpi")
    @Test
    fun more() = shot("more-tools") {
        MoreScreen(
            MoreData(
                "গ্রিনফিল্ড কলেজ", "অ্যাডমিন", 3, 0,
                canSwitch = true, callSyncOn = true, canBank = true, canSeeChanges = true, canRestore = true,
                personName = "রাফিদ হাসান", email = "rafid@example.com", twoStepOn = true, version = "1.4.0",
                formHeld = 3, canSeeOptOuts = true, canSeePushHealth = true, listDesign = "new", whatsNewUnseen = true,
                speedCheck = true
            ),
            {}
        )
    }

    private val searchData = MoreData(
        "গ্রিনফিল্ড কলেজ", "অ্যাডমিন", 3, 0,
        canSwitch = true, callSyncOn = true, canBank = true, canSeeChanges = true, canRestore = true,
        canSendSms = true, permissions = listOf("*")
    )

    @Test fun moreSearch() = shot("more-search") { MoreScreen(searchData, {}, startQuery = "sms") }

    @Test fun moreSearchNothing() = shot("more-search-nothing") { MoreScreen(searchData, {}, startQuery = "কখগঘ") }

    /** The search opens a tile of Settings, finds English words in the Bangla app, and shows only what the person may open. */
    @Test
    fun moreSearchOpens() {
        val opened = mutableListOf<String>()
        var data by mutableStateOf(searchData)
        rule.setContent { AppTheme { MoreScreen(data, { opened += it }) } }
        rule.onNode(hasSetTextAction()).performTextInput("holidays")
        rule.onNode(hasClickAction() and hasText(text("hub_calendar_t"))).performScrollTo().performClick()
        assertEquals(listOf("set:calendar"), opened)
        // Templates is a tile of More and of Settings: one page, listed once
        rule.onNode(hasSetTextAction()).performTextReplacement("templates")
        rule.onNodeWithText(text("more_templates")).assertExists()
        rule.onNodeWithText(text("hub_templates_t")).assertDoesNotExist()
        rule.onNode(hasSetTextAction()).performTextReplacement("holidays")
        data = searchData.copy(permissions = emptyList())
        rule.onNodeWithText(text("hub_calendar_t")).assertDoesNotExist()
        rule.onNodeWithText(text("more_nothing")).assertExists()
    }

    private fun text(name: String): String {
        val context = ApplicationProvider.getApplicationContext<android.content.Context>()
        return context.getString(com.sparcleads.atracker.core.i18n.R.string::class.java.getField(name).getInt(null))
    }

    @Test fun pushCheck() = shot("push-check") {
        PushCheckBody(
            PushCheckView(
                permission = true,
                channelOn = false,
                server = MyPushStatus(
                    phones = 2,
                    devices = listOf(PushDevice(label = "Xiaomi Redmi 13", permission = "granted", hasToken = true)),
                    last = null,
                    lastTest = PushLast("test", "delivered", "2026-12-10T09:30:00Z")
                ),
                brand = "Xiaomi",
                updateVersion = "1.2.0"
            ),
            loadError = null,
            busy = false,
            message = "পাঠানো হয়েছে, এই ফোনসহ ২টা ফোনে।" to true,
            onFixPermission = {}, onFixChannel = {}, onAppSettings = {}, onTest = {}, onAgain = {}, onBack = {}
        )
    }

    private val health = listOf(
        PushHealthRow(
            "u1",
            "নুসরাত জাহান",
            "counsellor",
            tokens = 0,
            devices = listOf(PushDevice(label = "Redmi Note 12", appVersion = "1.4.0", permission = "denied")),
            week = PushWeek(14, 0, 0, 14),
            appOpenAt = "2026-12-10T07:00:00Z"
        ),
        PushHealthRow(
            "u2", "তানভীর আহমেদ", "team_leader", tokens = 1, lastError = "UNREGISTERED",
            devices = listOf(PushDevice(label = "Galaxy A15", appVersion = "1.3.2", permission = "granted", hasToken = true)),
            lastPush = PushLast(status = "failed", at = "2026-12-10T08:00:00Z"),
            week = PushWeek(22, 4, 18, 0), appOpenAt = "2026-12-09T15:00:00Z"
        ),
        PushHealthRow(
            "u3", "রাফিদ হাসান", "admin", tokens = 2, lastOkAt = "2026-12-10T09:50:00Z",
            devices = listOf(PushDevice(label = "Samsung A15", appVersion = "1.4.0", permission = "granted", hasToken = true)),
            lastPush = PushLast(status = "delivered", at = "2026-12-10T09:50:00Z"),
            week = PushWeek(30, 30, 0, 0), appOpenAt = "2026-12-10T09:58:00Z"
        )
    )

    @Test fun pushHealth() = shot("push-health") {
        PushHealthBody(health, null, all = false, onAll = {}, onRetry = {}, roleName = { it }, onBack = {}, now = now)
    }

    @Test fun pushHealthDark() = shot("push-health-all-dark", dark = true) {
        PushHealthBody(health, null, all = true, onAll = {}, onRetry = {}, roleName = { it }, onBack = {}, now = now)
    }

    private val entries = listOf(
        WhatsNewEntry(
            "more-tools",
            "2026-12-12",
            1,
            "Notification check and more",
            "নোটিফিকেশন পরীক্ষা আর আরো",
            itemsBn = listOf("নোটিফিকেশন পরীক্ষা: ফোনে নোটিফিকেশন কেন আসে না, জানুন", "More-এ ফর্ম ইনবক্স আর মেসেজ বন্ধ যাদের তালিকা")
        ),
        WhatsNewEntry(
            "my-account",
            "2026-12-11",
            1,
            "My account",
            "আমার অ্যাকাউন্ট",
            itemsBn = listOf("নাম, নম্বর আর পাসওয়ার্ড অ্যাপ থেকেই বদলান", "অথেনটিকেটর অ্যাপ দিয়ে দুই ধাপে সাইন-ইন"),
            seen = true
        )
    )

    @Test fun whatsNew() = shot("whats-new") { WhatsNewBody(entries, null, {}, {}) }

    @Test fun whatsNewSheet() = shot("whats-new-sheet") { WhatsNewSheet(entries.first(), {}, {}) }

    @Test fun optOuts() = shot("opted-out") {
        OptOutsBody(
            rows = listOf(
                OptOut("c1", "phone", "sms", "opted_out", "sms_keyword", "2026-12-09T10:00:00Z", "013•••••112", "l1", "আরিফ হোসেন"),
                OptOut(
                    "c2", "phone", "sms", "opted_out_all", "staff_verbal", "2026-12-07T10:00:00Z", "013•••••147", "l2",
                    "সুমাইয়া আক্তার"
                ),
                OptOut("c3", "wa", "whatsapp", "opted_out", "optout_page", "2026-12-05T10:00:00Z", "013•••••103")
            ),
            error = null, channel = null, search = "", hasMore = false,
            onChannel = {}, onSearch = {}, onMore = {}, onRetry = {}, onOpenLead = {}, onBack = {},
            onExport = {}
        )
    }

    @Test fun storeUpdateCard() = shot("store-update-card") {
        androidx.compose.foundation.layout.Box(androidx.compose.ui.Modifier.padding(16.dp)) {
            StoreUpdateCard("1.2.0", onOpen = {}, onLater = {})
        }
    }

    @Test fun formInbox() = shot("form-inbox") {
        FormInboxBody(
            tab = "held",
            rows = listOf(
                FormEntry(
                    "f1",
                    "public_apply",
                    "মাহিন রহমান",
                    "ভর্তি সম্পর্কে জানতে চাই www.cheap-offer.example",
                    "01300000121",
                    45,
                    listOf("link_in_note"),
                    "2026-12-10T09:30:00Z"
                ),
                FormEntry(
                    "f2",
                    "public_apply",
                    "Test Test",
                    "asdf asdf",
                    "01300000199",
                    85,
                    listOf("bad_name", "busy_device"),
                    "2026-12-10T09:00:00Z"
                ),
                FormEntry(
                    "f3",
                    "public_refer",
                    "ফারহানা ইসলাম",
                    "আমার বোনের জন্য",
                    "01300000155",
                    40,
                    listOf("number_other_name"),
                    "2026-12-09T09:00:00Z"
                )
            ),
            error = null,
            marked = setOf("f2", "f3"),
            busy = false,
            canBlock = true,
            onTab = {}, onMark = {}, onAct = { _, _ -> }, onRetry = {}, onBack = {}, now = now
        )
    }

    @Test fun speed() = shot("speed-check") {
        SpeedCheckBody(
            steps = listOf(
                SpeedStep("ping", 180),
                SpeedStep("home", 640),
                SpeedStep("lists", 410),
                SpeedStep("leads", 1450),
                SpeedStep("calls", 1020)
            ),
            running = false,
            network = "mobile data",
            sent = null,
            sending = false,
            onAgain = {},
            onSend = {},
            onBack = {}
        )
    }
}
