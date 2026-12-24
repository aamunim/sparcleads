package com.sparcleads.atracker.feature.leads

import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.model.ActivityFilter
import com.sparcleads.atracker.core.model.BatchChoice
import com.sparcleads.atracker.core.model.Department
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.model.FilterLists
import com.sparcleads.atracker.core.model.HandoverPerson
import com.sparcleads.atracker.core.model.LeadFilters
import com.sparcleads.atracker.core.model.LeadFiltersConfig
import com.sparcleads.atracker.core.model.LookupItem
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.OwnPick
import com.sparcleads.atracker.core.model.SavedFilter
import com.sparcleads.atracker.core.model.Stage
import com.sparcleads.atracker.core.model.StructBranch
import com.sparcleads.atracker.core.model.TagItem
import com.sparcleads.atracker.core.ui.AppTheme
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The Leads filter screen (D236) in Bangla, with made-up sample data. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "bn-w390dp-h2900dp-xhdpi")
class LeadFilterShots {
    @get:Rule val rule = createComposeRule()

    @Test
    fun filters() {
        rule.setContent {
            AppTheme {
                LeadFilterBody(
                    start = LeadFilters(
                        nextCall = "today",
                        ratings = listOf("hot", "warm"),
                        stageIds = listOf("s2"),
                        assignedTo = listOf("u1"),
                        activity = ActivityFilter(
                            "call",
                            outcome = "no_answer",
                            min = 3,
                            by = "u2",
                            whenSel = ActivityFilter.CUSTOM,
                            fromDay = "2026-12-01",
                            toDay = "2026-12-15"
                        ),
                        added = "2026-11-20..2026-12-05",
                        fee = "negotiating",
                        branchIds = listOf("m"),
                        departmentIds = listOf("d1"),
                        fields = mapOf("blood" to OwnPick(values = listOf("a_pos")), "gpa" to OwnPick(min = "4"))
                    ),
                    nextCallCounts = com.sparcleads.atracker.core.model.NextCallCounts(4, 12, 7, 20, 31, 3),
                    countFor = { 38 },
                    order = LeadFiltersConfig.DEFAULT,
                    lookups = Lookups(
                        stages = listOf(
                            Stage("s1", "new", "New", "নতুন", sortOrder = 1),
                            Stage("s2", "counselling", "Counselling", "কাউন্সেলিং", sortOrder = 2),
                            Stage("s3", "visited", "Visited", "ক্যাম্পাসে এসেছে", sortOrder = 3)
                        ),
                        sources = listOf(LookupItem("f", "Facebook ad", "ফেসবুক বিজ্ঞাপন"), LookupItem("r", "Referral", "রেফারেল")),
                        courses = listOf(LookupItem("bba", "BBA"), LookupItem("cse", "CSE")),
                        lostReasons = listOf(LookupItem("l1", "Too far", "অনেক দূরে"), LookupItem("l2", "Fees too high", "ফি বেশি"))
                    ),
                    lists = FilterLists(
                        tags = listOf(TagItem("t1", "বৃত্তি চায়"), TagItem("t2", "হোস্টেল")),
                        people = listOf(HandoverPerson("u1", "রাকিব হাসান", isMe = true), HandoverPerson("u2", "নুসরাত জাহান")),
                        batches = listOf(BatchChoice("b1", "জানুয়ারি ২০২৭", courseId = "bba")),
                        branches = listOf(StructBranch("m", "মিরপুর"), StructBranch("u", "উত্তরা")),
                        departments = listOf(Department("d1", "m", name = "বাংলা ভার্সন"), Department("d2", "u", name = "ইংরেজি ভার্সন")),
                        ownFields = listOf(
                            FieldDef(
                                "o1",
                                "blood",
                                "dropdown",
                                "Blood group",
                                "রক্তের গ্রুপ",
                                config = Json.parseToJsonElement(
                                    """{"options": [{"key": "a_pos", "label_en": "A+", "label_bn": "A+"}, {"key": "b_pos", "label_en": "B+", "label_bn": "B+"}]}"""
                                ).jsonObject
                            ),
                            FieldDef("o2", "gpa", "decimal", "GPA", "জিপিএ"),
                            FieldDef("o3", "born", "date", "Birthday", "জন্মতারিখ"),
                            FieldDef("o4", "hostel", "yes_no", "Hostel", "হোস্টেল লাগবে")
                        )
                    ),
                    aiChance = true,
                    saved = listOf(
                        SavedFilter("f1", "আজকের হট লিড", ownerId = "u1"),
                        SavedFilter("f2", "BBA · কাগজ বাকি", isShared = true, ownerId = "u2")
                    ),
                    me = "u1",
                    canShare = false,
                    error = null,
                    onApply = {},
                    onSave = {},
                    onDeleteSaved = {},
                    onBack = {}
                )
            }
        }
        // let the Show button's count arrive
        rule.mainClock.advanceTimeBy(1_000)
        rule.waitForIdle()
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/leads-filter-sheet.png")
    }
}
