package com.sparcleads.atracker.feature.leads

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.sparcleads.atracker.core.data.LeadQuery
import com.sparcleads.atracker.core.model.DuplicateLead
import com.sparcleads.atracker.core.model.FbOption
import com.sparcleads.atracker.core.model.FieldCondition
import com.sparcleads.atracker.core.model.FieldDef
import com.sparcleads.atracker.core.model.FieldMode
import com.sparcleads.atracker.core.model.FormRules
import com.sparcleads.atracker.core.model.FormSection
import com.sparcleads.atracker.core.model.LeadDraft
import com.sparcleads.atracker.core.model.LeadForm
import com.sparcleads.atracker.core.model.LeadGroup
import com.sparcleads.atracker.core.model.LeadRow
import com.sparcleads.atracker.core.model.LookupItem
import com.sparcleads.atracker.core.model.Lookups
import com.sparcleads.atracker.core.model.NumberLead
import com.sparcleads.atracker.core.model.PhoneEntry
import com.sparcleads.atracker.core.model.PhoneGroup
import com.sparcleads.atracker.core.model.PhoneNumbers
import com.sparcleads.atracker.core.model.RawContact
import com.sparcleads.atracker.core.model.Stage
import com.sparcleads.atracker.core.ui.AppTheme
import com.sparcleads.atracker.core.ui.At
import java.time.Instant
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The Leads list with sample leads (mockup #3). Names and numbers are made up. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "w390dp-h1100dp-xhdpi")
class LeadsShots {
    @get:Rule val rule = createComposeRule()

    private val zone = ZoneId.of("Asia/Dhaka")
    private val now = Instant.now()
    private fun at(hours: Long) = now.plus(hours, ChronoUnit.HOURS).toString()

    private val lookups = Lookups(
        stages = listOf(
            Stage("s1", "new", "New", color = "#2A47B8"),
            Stage("s2", "counselling", "Counselling", color = "#0369A1"),
            Stage("s3", "visited", "Visited", color = "#15803D")
        ),
        sources = listOf(LookupItem("f", "Facebook ad"), LookupItem("r", "Referral"), LookupItem("w", "Walk-in")),
        courses = listOf(LookupItem("bba", "BBA"), LookupItem("cse", "CSE"), LookupItem("eee", "EEE"))
    )

    private val rows = listOf(
        LeadRow(
            "1", "Tanvir Hasan", phone = "01300004521", stageId = "s2", rating = "hot", score = 82, sourceId = "f",
            courseIds = listOf(
                "bba"
            ),
            nextFollowUpAt = at(-20), lastContactedAt = at(-2), createdAt = at(-200), starred = true,
            papers = com.sparcleads.atracker.core.model.PaperCount(required = 9, received = 3),
            lastTouch = com.sparcleads.atracker.core.model.LastTouch(
                "call",
                at(-2),
                by = "Karim",
                outcome = "connected",
                durationSec = 95,
                text = "Wants the hostel; father will visit on Sunday with the papers."
            )
        ),
        LeadRow(
            "2", "Sumaiya Akter", phone = "01300004522", stageId = "s1", rating = "warm", sourceId = "r", courseIds = listOf("cse"),
            nextFollowUpAt = at(1), lastContactedAt = at(-5), createdAt = at(-100),
            lastTouch = com.sparcleads.atracker.core.model.LastTouch("note", at(-5), by = "Rina", text = "Asked about the scholarship.")
        ),
        LeadRow(
            "3",
            "Rafiq Islam",
            phone = "01300004523",
            stageId = "s1",
            sourceId = "w",
            courseIds = listOf("eee"),
            nextFollowUpAt = at(30),
            createdAt = at(-10)
        ),
        LeadRow(
            "4", "Nusrat Jahan", phone = "01300004524", stageId = "s3", rating = "hot", score = 64, sourceId = "w",
            courseIds = listOf(
                "bba"
            ),
            nextFollowUpAt = at(80), lastContactedAt = at(-240), createdAt = at(-300)
        ),
        LeadRow(
            "5",
            "Jannatul Ferdous",
            phone = "01300004525",
            stageId = "s1",
            courseIds = listOf("cse"),
            createdAt = at(-400),
            closedAt = at(-48)
        )
    )

    private fun shot(name: String, dark: Boolean = false, state: LeadsState) {
        rule.setContent {
            AppTheme(darkTheme = dark) {
                LeadsContent(state, LeadsActions(), zone, canAdd = true, onOpen = {
                }, onAdd = {}, onBack = {}, onHandovers = {}, onDuplicates = {}, onCall = {})
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/$name.png")
    }

    @Test fun list() = shot(
        "leads",
        state = LeadsState(rows = rows, total = 1284, lookups = lookups, loading = false, counters = LeadCounters(5, 14, 8, 21))
    )

    @Test fun listByStage() = shot(
        "leads-grouped",
        state = LeadsState(
            rows = rows.sortedBy { it.stageId }.map { r -> r.copy(groupKey = r.stageId, groupN = rows.count { it.stageId == r.stageId }) },
            query = LeadQuery(group = LeadGroup.STAGE),
            total = 5,
            lookups = lookups,
            loading = false
        )
    )

    @Test fun listDark() = shot(
        "leads-dark",
        dark = true,
        state = LeadsState(rows = rows, total = 1284, lookups = lookups, loading = false, counters = LeadCounters(5, 14, 8, 21))
    )

    /** The classic list design (D227): dense rows, set on the profile. */
    @Test fun listClassic() {
        val context = org.robolectric.RuntimeEnvironment.getApplication()
        com.sparcleads.atracker.core.data.ListDesignPrefs.save(context, "classic")
        try {
            shot(
                "leads-classic",
                state = LeadsState(rows = rows, total = 1284, lookups = lookups, loading = false, counters = LeadCounters(5, 14, 8, 21))
            )
        } finally {
            com.sparcleads.atracker.core.data.ListDesignPrefs.save(context, "new")
        }
    }

    /** The Filters chip with two filters picked (D236). */
    @Test fun listFiltered() = shot(
        "leads-filtered",
        state = LeadsState(
            rows = rows.take(2),
            total = 42,
            lookups = lookups,
            loading = false,
            query = com.sparcleads.atracker.core.data.LeadQuery(
                filters = com.sparcleads.atracker.core.model.LeadFilters(ratings = listOf("hot"), nextCall = "today")
            )
        )
    )

    /** The ⚡ 3× no answer quick chip (D238): the strip says what it looks for, each card what it found. */
    @Test fun listActivity() = shot(
        "leads-activity",
        state = LeadsState(
            rows = rows.take(3).mapIndexed { i, r ->
                r.copy(
                    activity = com.sparcleads.atracker.core.model.ActivityHit(n = 5 - i, at = at(-2L - i), by = "Karim", info = "no_answer")
                )
            },
            total = 3,
            lookups = lookups,
            loading = false,
            query = com.sparcleads.atracker.core.data.LeadQuery(
                filters = com.sparcleads.atracker.core.model.LeadFilters(
                    activity = com.sparcleads.atracker.core.model.ActivityFilter.QUICK[2].second
                )
            )
        )
    )

    /** ⚡ WhatsApp opens · sent (D242): today's opens on each card ("📲 আজ ×3 (✓2)"). */
    @Test fun listWaOpens() = shot(
        "leads-wa-opens",
        state = LeadsState(
            rows = rows.take(3).mapIndexed { i, r ->
                r.copy(
                    activity = com.sparcleads.atracker.core.model.ActivityHit(n = 3 - i, at = at(-1L - i), by = "Karim", info = "sent"),
                    wa = com.sparcleads.atracker.core.model.WaToday(opens = 3 - i, sent = 2 - i)
                )
            },
            total = 3,
            lookups = lookups,
            loading = false,
            query = com.sparcleads.atracker.core.data.LeadQuery(
                filters = com.sparcleads.atracker.core.model.LeadFilters(
                    activity = com.sparcleads.atracker.core.model.ActivityFilter("wa_open", outcome = "sent", whenSel = "7d")
                )
            )
        )
    )

    /** The sort sheet (D278): one row per sort with its icon. */
    @Test fun sortSheet() {
        rule.setContent {
            AppTheme {
                androidx.compose.foundation.layout.Box(
                    androidx.compose.ui.Modifier.background(com.sparcleads.atracker.core.ui.At.colors.surface).padding(16.dp)
                ) {
                    SortOptions(com.sparcleads.atracker.core.model.LeadSort.RECENTLY_CONTACTED, aiChance = true) {}
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/leads-sort.png")
    }

    /** 📌 kept in place, with the 🔥 Hot and Today's calls quick chips on (D278). */
    @Test fun listPinned() = shot(
        "leads-pinned",
        state = LeadsState(
            rows = rows.take(2),
            total = 2,
            lookups = lookups,
            loading = false,
            pinned = true,
            query = com.sparcleads.atracker.core.data.LeadQuery(
                sort = com.sparcleads.atracker.core.model.LeadSort.RECENTLY_CONTACTED,
                filters = com.sparcleads.atracker.core.model.LeadFilters(ratings = listOf("hot"), nextCall = "today")
            )
        )
    )

    @Test fun listCounterPicked() = shot(
        "leads-late",
        state = LeadsState(
            rows = rows.take(2),
            total = 5,
            lookups = lookups,
            loading = false,
            counters = LeadCounters(5, 14, 8, 21),
            query = com.sparcleads.atracker.core.data.LeadQuery(filters = LeadCounters.LATE)
        )
    )

    @Test fun empty() = shot("leads-empty", state = LeadsState(lookups = lookups, loading = false))

    // Add lead, Import numbers and Drafts (D224)

    private class FixedEditor(form: LeadForm, lookups: Lookups, rules: FormRules = FormRules(), fields: List<FieldDef> = emptyList()) :
        LeadEditor {
        override val state = MutableStateFlow(LeadEditState(form = form, lookups = lookups, fields = fields, rules = rules))
        override fun edit(change: (LeadForm) -> LeadForm) {
            state.value = state.value.copy(form = change(state.value.form))
        }
        override fun flushDraft() = false
        override fun discardDraft(): LeadDraft? = null
        override fun dropOtherDraft(id: String) {}
        override fun pasteNumbers(text: String) = 0
        override fun saveAnyway() {}
        override fun addNumberTo(duplicate: DuplicateLead, onOpen: (String) -> Unit) {}
        override fun save(next: Boolean, onSaved: (String) -> Unit, onNext: () -> Unit) {}
        override fun reload() {}
    }

    private val form = LeadForm(
        name = "Abdul Hannan",
        phone = "01300001234",
        phoneIntro = "Principal of Badda College",
        guardianPhone = "01300004412",
        guardianPhoneIntro = "Son, runs a shop in Badda",
        courseIds = setOf("bba"),
        rating = "hot",
        sourceId = "w"
    )

    private fun addLead(name: String, dark: Boolean) {
        rule.setContent {
            AppTheme(darkTheme = dark) {
                LeadEditScreen(FixedEditor(form, lookups), isNew = true, onSaved = {}, onOpenLead = {}, onBack = {}, onImport = {})
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/$name.png")
    }

    @Test fun addLead() = addLead("add-lead", false)

    @Test fun addLeadDark() = addLead("add-lead-dark", true)

    // Sections and conditional fields of the layout (D255): Group shows for class 9 or 10, Room only with a hostel
    @Config(qualifiers = "bn-w390dp-h2400dp-xhdpi")
    @Test
    fun addLeadSections() {
        val opts = """{"options":[{"key":"c9","label_en":"Nine","label_bn":"নবম"},{"key":"c10","label_en":"Ten","label_bn":"দশম"},""" +
            """{"key":"c6","label_en":"Six","label_bn":"ষষ্ঠ"}]}"""
        val fields = listOf(
            FieldDef("1", "class", "dropdown", "Class", "শ্রেণি", sort = 1, config = Json.parseToJsonElement(opts).jsonObject),
            FieldDef("2", "group_name", "text", "Group", "বিভাগ", sort = 2),
            FieldDef("3", "hostel", "yes_no", "Needs hostel", "হোস্টেল লাগবে", sort = 3),
            FieldDef("4", "room", "text", "Room type", "রুমের ধরন", sort = 4),
            FieldDef("5", "blood_group", "text", "Blood group", "রক্তের গ্রুপ", sort = 5)
        )
        val rules = FormRules(
            mapOf("group_name" to FieldMode.REQUIRED),
            listOf("class", "group_name", "hostel", "room", "blood_group"),
            conditions = mapOf(
                "group_name" to FieldCondition("class", listOf("c9", "c10")),
                "room" to FieldCondition("hostel", listOf("true"))
            ),
            sections = mapOf(
                "hostel" to FormSection("থাকা", "Stay"),
                "blood_group" to FormSection("স্বাস্থ্য", "Health", collapsed = true)
            )
        )
        rule.setContent {
            AppTheme {
                LeadEditScreen(
                    FixedEditor(form.copy(custom = mapOf("class" to "c9", "hostel" to "false")), lookups, rules, fields),
                    isNew = true,
                    onSaved = {},
                    onOpenLead = {},
                    onBack = {},
                    onImport = {}
                )
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/add-lead-sections.png")
    }

    private val hour = 60L * 60 * 1000
    private val entries = listOf(
        PhoneEntry("01300001234", "", PhoneNumbers.INCOMING, now.toEpochMilli() - hour, 192, 1, 0),
        PhoneEntry("01300007781", "", PhoneNumbers.MISSED, now.toEpochMilli() - 2 * hour, 0, 2, 2),
        PhoneEntry("01300005520", "", PhoneNumbers.OUTGOING, now.toEpochMilli() - 26 * hour, 65, 1, 0),
        PhoneEntry("01300003309", "", PhoneNumbers.INCOMING, now.toEpochMilli() - 27 * hour, 40, 1, 0)
    )

    private fun importShot(name: String, dark: Boolean) {
        rule.setContent {
            AppTheme(darkTheme = dark) {
                ImportNumbersBody(
                    tab = "calls", onTab = {}, canRead = true, denied = false, onAllow = {}, onSettings = {},
                    query = "", onQuery = {}, filters = setOf(PhoneNumbers.Filter.WEEK), onFilter = {},
                    shown = entries,
                    leads = mapOf("01300003309" to NumberLead("01300003309", "l9", "Ria")),
                    picked = mapOf(
                        "01300001234" to ("Abdul Hannan" to "Principal of Badda College"),
                        "01300007781" to ("" to "")
                    ),
                    zone = zone, onToggle = {}, onEdit = { _, _, _ -> }, onOpenLead = {}, onDrafts = {}, onMakeLeads = {}, onBack = {}
                )
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/$name.png")
    }

    @Test fun importNumbers() = importShot("import-numbers", false)

    @Test fun importNumbersDark() = importShot("import-numbers-dark", true)

    @Test fun importGroups() {
        val list = PhoneNumbers.fromContacts(
            listOf(
                RawContact("Afsana Akter", "01300001111", 1),
                RawContact("Babul Mia", "01300002222", 2),
                RawContact("Ria", "01300003309", 3)
            )
        )
        val groups = listOf(PhoneGroup("Seminar 2026", setOf(1, 2, 3)), PhoneGroup("Badda College", setOf(2)))
        rule.setContent {
            AppTheme {
                ImportNumbersBody(
                    tab = "contacts", onTab = {}, canRead = true, denied = false, onAllow = {}, onSettings = {},
                    query = "", onQuery = {}, groups = groups, group = groups[0], filters = emptySet(), onFilter = {}, shown = list,
                    leads = mapOf("01300003309" to NumberLead("01300003309", "l9", "Ria")),
                    picked = mapOf("01300001111" to ("Afsana Akter" to ""), "01300002222" to ("Babul Mia" to "")),
                    zone = zone, onToggle = {}, onEdit = { _, _, _ -> }, onOpenLead = {}, onDrafts = {}, onMakeLeads = {}, onBack = {}
                )
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/import-groups.png")
    }

    @Test fun saveNumbersSheet() {
        rule.setContent {
            AppTheme {
                Column(Modifier.background(At.colors.surface).padding(16.dp)) {
                    SaveNumbersBody(
                        SaveChoices(
                            courses = listOf(FbOption("c1", "Science"), FbOption("c2", "Commerce")),
                            sources = listOf(FbOption("s1", "Facebook"), FbOption("s2", "Phone contact")),
                            tags = listOf(FbOption("t1", "Seminar"))
                        ),
                        setOf("c1"), "s2", "warm", emptySet(), {}, {}, {}, {}
                    )
                }
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/save-numbers.png")
    }

    @Test fun importContactsOff() {
        rule.setContent {
            AppTheme {
                ImportNumbersBody(
                    tab = "contacts", onTab = {}, contactsOff = true, canRead = true, denied = false, onAllow = {}, onSettings = {},
                    query = "", onQuery = {}, filters = emptySet(), onFilter = {}, shown = emptyList(), leads = emptyMap(),
                    picked = emptyMap(), zone = zone, onToggle = {}, onEdit = { _, _, _ -> }, onOpenLead = {}, onDrafts = {},
                    onMakeLeads = {}, onBack = {}
                )
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/import-contacts-off.png")
    }

    private fun draftsShot(name: String, dark: Boolean) {
        val t = now.toEpochMilli()
        val drafts = listOf(
            LeadDraft(
                "a",
                t - hour,
                t - hour,
                LeadForm(name = "Abdul Hannan", phone = "01300001234", phoneIntro = "Principal of Badda College")
            ),
            LeadDraft(
                "b",
                t - 2 * hour,
                t - 2 * hour,
                LeadForm(phone = "01300007781"),
                LeadDraft.ORIGIN_CALL_LOG,
                callType = PhoneNumbers.MISSED,
                callAt = t - 2 * hour,
                calls = 2
            ),
            LeadDraft(
                "c",
                t - 3 * hour,
                t - 3 * hour,
                LeadForm(name = "Nusrat Jahan", phone = "01300002211", phoneIntro = "Friend's daughter"),
                LeadDraft.ORIGIN_CONTACTS
            )
        )
        rule.setContent {
            AppTheme(darkTheme = dark) {
                DraftsScreen(hook = null, zone = zone, onContinue = {}, onDiscarded = {}, onBack = {}, onImport = {}, initial = drafts)
            }
        }
        rule.onRoot().captureRoboImage("build/outputs/roborazzi/feature-leads/$name.png")
    }

    @Test fun drafts() = draftsShot("drafts", false)

    @Test fun draftsDark() = draftsShot("drafts-dark", true)
}
