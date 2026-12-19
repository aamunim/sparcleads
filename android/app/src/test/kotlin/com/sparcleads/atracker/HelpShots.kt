package com.sparcleads.atracker

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.HelpArticle
import com.sparcleads.atracker.core.model.HelpBundle
import com.sparcleads.atracker.core.model.HelpNote
import com.sparcleads.atracker.core.model.HelpSettings
import com.sparcleads.atracker.core.model.HelpTip
import com.sparcleads.atracker.core.model.HelpTour
import com.sparcleads.atracker.core.model.PracticeStatus
import com.sparcleads.atracker.core.model.TourStep
import com.sparcleads.atracker.core.ui.AppTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Help, tours and practice mode (D245) in Bangla, with made-up sample data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h1800dp-xhdpi")
class HelpShots {
    @get:Rule val rule = createComposeRule()

    private fun shot(name: String, dark: Boolean = false, content: @Composable () -> Unit) {
        rule.setContent { AppTheme(darkTheme = dark) { content() } }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/app/$name.png")
    }

    private fun art(key: String, en: String, bn: String, cat: String) =
        HelpArticle(key, en, bn, "Body", "প্রথম অনুচ্ছেদ।\n\nদ্বিতীয় অনুচ্ছেদ: পরের কলের সময় দিন।", cat)

    private val step = TourStep("a", "Your day", "আপনার দিন", "Home shows calls due.", "হোমে আজকের বাকি কল, নতুন লিড আর ভিজিট দেখায়।")
    private val bundle = HelpBundle(
        articles = listOf(
            art("first-day", "Your first day", "আপনার প্রথম দিন", "getting_started"),
            art("add-lead", "Add a lead", "লিড যোগ করা", "leads"),
            art("stages", "Stages", "ধাপ ও এখন না", "leads"),
            art("after-call", "After a call", "কলের পরে", "calls"),
            art("calls-not-saving", "Calls not saved", "কল সেভ হচ্ছে না", "troubleshooting")
        ),
        tips = listOf(
            HelpTip("lead.next_call", "Next call", "সবসময় পরের কল দিন", "x", "পরের কল না দিলে লিডটি হোমে আর ফিরে আসে না।", "after-call")
        ),
        tours = listOf(HelpTour("home", "home", 1, listOf(step, step, step, step)), HelpTour("lead", "lead", 1, listOf(step, step, step))),
        notes = listOf(HelpNote("n1", "Our fee rules", "আমাদের ফি-এর নিয়ম", status = "published"))
    )
    private val practice = PracticeStatus(
        inPractice = false,
        available = true,
        checklistOn = true,
        liveId = "i1",
        liveName = "Greenfield College",
        liveNameBn = "গ্রিনফিল্ড কলেজ",
        tasks = mapOf("call_new_lead" to "2026-12-19T10:00:00Z")
    )

    @Test fun help() = shot("help-home") {
        HelpBody(bundle, practice, "", null, false, null, {}, {}, {}, {}, {}, {}, {}, {}, {})
    }

    @Test fun helpInPractice() = shot("help-in-practice", dark = true) {
        HelpBody(
            bundle, practice.copy(inPractice = true, myLeads = 12, tasks = practice.tasks + ("move_to_visit" to "x")),
            "", null, false, null, {}, {}, {}, {}, {}, {}, {}, {}, {}
        )
    }

    @Test fun search() = shot("help-search") {
        HelpBody(bundle, practice, "কল", null, false, null, {}, {}, {}, {}, {}, {}, {}, {}, {})
    }

    @Config(qualifiers = "bn-w390dp-h900dp-xhdpi")
    @Test
    fun article() = shot("help-article") {
        HelpArticleBody("কলের পরে", "কল থেকে ফিরলে অ্যাপ জানতে চায় কী হলো।\n\nশিট বন্ধ করার আগে পরের কলের সময় দিন।", null, true, null, {
                _,
                _
            ->
        }, {})
    }

    @Config(qualifiers = "bn-w390dp-h900dp-xhdpi")
    @Test
    fun tour() = shot("help-tour") {
        TourSheet(bundle.tours.first(), startAt = 1) {}
    }

    @Config(qualifiers = "bn-w390dp-h900dp-xhdpi")
    @Test
    fun banner() = shot("help-practice-banner") {
        androidx.compose.foundation.layout.Column { PracticeBanner(practice.copy(inPractice = true)) {} }
    }

    @Test fun settings() = shot("help-settings") {
        HelpSettingsBody(
            HelpSettings(toursOn = true, practiceOn = true, checklistOn = false, showTips = true),
            bundle.notes + HelpNote("n2", "Office hours", "অফিসের সময়", status = "draft"),
            null, false, null, {}, {}, {}, {}, {}
        )
    }

    @Config(qualifiers = "bn-w390dp-h1100dp-xhdpi")
    @Test
    fun noteSheet() = shot("help-note-sheet") {
        HelpNoteSheet(HelpNote("n1", "Our fee rules", "আমাদের ফি-এর নিয়ম", "", "ভর্তির সময় অর্ধেক ফি দিতে হয়।"), false, null, {}, {})
    }
}
