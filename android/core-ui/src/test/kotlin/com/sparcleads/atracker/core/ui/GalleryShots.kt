package com.sparcleads.atracker.core.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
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

/** Every component in light and dark (§1.34.9 item 1). The PNGs are uploaded by CI. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "w390dp-h1600dp-xhdpi")
class GalleryShots {
    @get:Rule val rule = createComposeRule()

    private fun shot(name: String, dark: Boolean) {
        rule.setContent { AppTheme(darkTheme = dark) { Gallery() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/core-ui/$name.png")
    }

    @Test fun light() = shot("gallery-light", false)

    @Test fun dark() = shot("gallery-dark", true)
}

@Composable
private fun Gallery() {
    val c = At.colors
    Column(Modifier.fillMaxWidth().background(c.background).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        AtTopBar("Leads", count = "1,284", onBack = {}) {
            CircleIconButton(AtIcons.Kanban, "Board", {})
            CircleIconButton(AtIcons.SlidersHorizontal, "Filters", {}, container = c.info.bg, badge = "1")
        }
        AtSearchField("", {}, "Name, phone, note or school")
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            FilterPill("Calls today · 18", true, {})
            FilterPill("Overdue · 5", false, {})
        }
        SectionCard("Today · you") {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                StatTile("18", "Calls due", Modifier.weight(1f), valueColor = c.primary)
                StatTile("1h 42m", "Call time", Modifier.weight(1f))
                StatTile("2", "Admitted", Modifier.weight(1f), valueColor = c.ok.fg)
            }
        }
        Banner("3 concession requests waiting for you", c.warn, action = "Review", onAction = {})
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Pill("Overdue", c.danger)
            Pill("11:30 AM", c.warn)
            Pill("Counselling", c.sky)
            Pill("82%", c.ai)
            Pill("Visited", c.ok)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Avatar("Tanvir Hasan", tone = c.danger, ring = true)
            Avatar("Sumaiya Akter", tone = c.warn, ring = true)
            Avatar("Rafiq Islam", tone = c.info)
            Avatar("Tanvir Hasan", tone = c.danger, ring = true, size = 72.dp, letters = 2)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            ActionCircle(AtIcons.Phone, "Call", {}, c.ok.fg, androidx.compose.ui.graphics.Color.White)
            ActionCircle(AtIcons.MessageCircle, "WhatsApp", {}, c.whatsapp.bg, c.whatsapp.fg)
            ActionCircle(AtIcons.MessageSquare, "SMS", {}, c.info.bg, c.primary)
            ActionCircle(AtIcons.FileText, "Note", {}, c.surface, c.text)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            AtButton("Mark admitted", {}, Modifier.weight(1f), kind = ButtonKind.Ok)
            AtButton("Not Now", {}, Modifier.weight(1f), kind = ButtonKind.DangerOutline)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            AtButton("+ Note", {}, Modifier.weight(1f), kind = ButtonKind.Tonal)
            AtButton("+ Log call", {}, Modifier.weight(1f))
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OptionTile("Connected", c.ok.fg, true, {}, Modifier.weight(1f))
            OptionTile("No answer", c.warn.strong, false, {}, Modifier.weight(1f))
        }
        Segmented(listOf("hot" to "Hot", "warm" to "Warm", "cold" to "Cold"), "hot", {}, selectedColor = { c.danger.fg })
        RowGroup(
            rows = listOf(
                { NavRow("Institution profile", subtitle = "Name, logo, phone, receipts", badge = "P", tone = c.teal, onClick = {}) },
                { NavRow("Members & invitations", subtitle = "6 active · 2 invites waiting", badge = "M", tone = c.ai, onClick = {}) }
            )
        )
        AtCard {
            BarRow("New leads", "412", 1f, c.primary)
            BarRow("Admitted", "63", 0.15f, c.ok.fg)
            DotLine("Connected 3m 20s · 2h ago · Nadia", c.ok.fg)
        }
        EmptyState("No leads yet", body = "Add your first lead to start.", action = "Add a lead", onAction = {})
        Text("বাংলা লেখা: আজকের কল ১৮টি", style = At.type.body, color = c.text)
        CapText("আজ · আপনি")
        AtFab({}, "Add a lead", text = "Add a lead")
        AtBottomBar(
            listOf(
                NavTab("home", "Home", AtIcons.House),
                NavTab("leads", "Leads", AtIcons.Users),
                NavTab("more", "More", AtIcons.LayoutGrid, badge = "3")
            ),
            "home",
            {}
        )
    }
}
