package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class StructureTest {
    private val json = Json { ignoreUnknownKeys = true }

    private val sample = """
        {"settings": {"use_departments": true, "show_batches": false, "staff_many_branches": true},
         "branches": [{"id": "b1", "name": "Mirpur", "code": "MIR", "active": true},
                      {"id": "b2", "name": "Uttara", "code": null, "active": true}],
         "departments": [{"id": "d1", "branch_id": "b1", "level_id": null, "name": "Bangla version", "code": "BV", "active": true, "sort": 0},
                         {"id": "d2", "branch_id": "b2", "level_id": null, "name": "Bangla version", "code": null, "active": true, "sort": 0}],
         "classes": [{"id": "c1", "name": "Class 6", "name_bn": "ক্লাস ৬", "branch_id": "b1", "department_id": "d1", "level_id": null,
                      "active": true, "sort": 0, "batches": 1, "seats": 120, "taken": 90},
                     {"id": "c2", "name": "Class 7", "name_bn": null, "branch_id": "b1", "department_id": null, "level_id": null,
                      "active": true, "sort": 1, "batches": 1, "seats": null, "taken": 0},
                     {"id": "c3", "name": "Spoken English", "name_bn": null, "branch_id": null, "department_id": null, "level_id": null,
                      "active": true, "sort": 2, "batches": 2, "seats": 60, "taken": 5}],
         "sections": [{"id": "s1", "class_id": "c1", "batch_id": "x1", "batch_name": "Main", "name": "A", "active": true, "taken": 40},
                      {"id": "s2", "class_id": "c1", "batch_id": "x1", "batch_name": "Main", "name": "B", "active": true, "taken": 50},
                      {"id": "s3", "class_id": "c2", "batch_id": "x2", "batch_name": "Main", "name": "A", "active": true, "taken": 0}]}
    """.trimIndent()

    private val s = json.decodeFromString(Structure.serializer(), sample)

    @Test
    fun readsTheServerShape() {
        assertTrue(s.settings.useDepartments)
        assertFalse(s.settings.showBatches)
        assertEquals(120, s.classes.first().seats)
        assertNull(s.classes[1].seats)
        assertEquals("ক্লাস ৬", s.classes.first().label(bangla = true))
        assertEquals("Class 7", s.classes[1].label(bangla = true))
    }

    @Test
    fun placesClassesByBranchAndDepartment() {
        assertEquals(listOf("d1"), s.departmentsIn("b1").map { it.id })
        assertEquals(listOf("c1"), s.classesIn("b1", "d1").map { it.id })
        assertEquals(listOf("c2"), s.classesIn("b1", null).map { it.id })
        assertEquals(listOf("c3"), s.classesIn(null, null).map { it.id })
        // with departments off, every class of the branch shows together
        val flat = s.copy(settings = s.settings.copy(useDepartments = false))
        assertEquals(listOf("c1", "c2"), flat.classesIn("b1", null).map { it.id })
    }

    @Test
    fun countsOneBranchOrAll() {
        assertEquals(StructCounts(2, 1, 2, 3), s.counts("b1"))
        assertEquals(StructCounts(2, 2, 3, 3), s.counts(null, all = true))
        assertEquals(2, s.sectionsOf("c1").size)
    }

    @Test
    fun aSecondClassWithTheSameNameInOnePlaceIsTaken() {
        assertTrue(s.nameTaken(" class 6 ", "b1", "d1"))
        assertFalse(s.nameTaken("Class 6", "b2", "d2"))
        assertFalse(s.nameTaken("Class 6", "b1", "d1", exceptId = "c1"))
    }

    @Test
    fun splitsNamesAndChecksCodes() {
        assertEquals(listOf("Class 6", "Class 7", "Class 8"), Structure.splitNames("Class 6, class 6,Class 7\n Class 8 ,"))
        assertEquals("", Structure.code("  "))
        assertEquals("BV-1", Structure.code("bv-1"))
        assertNull(Structure.code("B V"))
        assertNull(Structure.code("ABCDEFGHIJKLM"))
    }

    @Test
    fun settingsRoundTripWithDefaults() {
        val d = StructureSettings.from(JsonObject(emptyMap()))
        assertEquals(StructureSettings(), d)
        assertTrue(d.staffManyBranches)
        val o = StructureSettings(useDepartments = true, showBatches = false, staffManyBranches = false).toJson()
        assertEquals(false, (o["show_batches"] as JsonPrimitive).booleanOrNull)
        assertEquals(StructureSettings(true, false, false), StructureSettings.from(o))
    }

    @Test
    fun presetsAndTermsGiveFourLevels() {
        StructurePresets.all.forEach { p -> assertEquals(StructurePresets.LEVEL_KEYS, p.names.map { it.key }) }
        assertFalse(StructurePresets.of("coaching")!!.useDepartments)
        val names = StructurePresets.fromTerms(mapOf("term.course" to TermValue("Grade", "Grades", "শ্রেণি", overridden = true)))
        assertEquals("Grade", names[2].en)
        assertEquals("ব্রাঞ্চ", names[0].bn)
    }

    @Test
    fun copyResultKnowsWhenNothingIsMissing() {
        assertTrue(StructCopyResult().nothing)
        assertFalse(StructCopyResult(classes = 1).nothing)
    }

    @Test
    fun aClassFitsItsBranchAndDepartment() {
        assertTrue(s.allows("c1", "b1", "d1"))
        assertFalse(s.allows("c1", "b2", null))
        assertFalse(s.allows("c2", "b1", "d1"))
        assertTrue(s.allows("c3", "b2", null))
        assertTrue(s.allows("unknown", "b2", "d2"))
        assertEquals(30, s.free("c1"))
        assertNull(s.free("c2"))
        assertEquals("b1", s.branchOf("c1"))
        assertTrue(s.asksBranch)
        assertTrue(s.asksDepartment)
        assertTrue(s.hasPlaces)
    }

    @Test
    fun aMemberAreaKeepsDepartmentsOfItsBranches() {
        val a = MemberArea().toggleBranch(s, "b1", many = true).toggleDepartment("d1")
        assertEquals(MemberArea(listOf("b1"), listOf("d1")), a)
        assertEquals(MemberArea(listOf("b2"), emptyList()), a.toggleBranch(s, "b2", many = false))
        assertEquals(listOf("b1", "b2"), a.toggleBranch(s, "b2", many = true).branchIds)
        assertTrue(MemberArea().whole)
        val one = s.copy(settings = s.settings.copy(staffManyBranches = false))
        assertFalse(MemberArea(listOf("b1", "b2")).ok(one))
        assertTrue(MemberArea(listOf("b1", "b2")).ok(s))
    }

    @Test
    fun aMemberIsOfferedTheirOwnBranches() {
        val mirpur = s.copy(mine = listOf("b1"))
        assertEquals(listOf(true, false, true), listOf("b1", "b2", null).map(mirpur::worksIn))
        assertTrue(s.worksIn("b2"))
        assertTrue(mirpur.offers("c1", null, null))
        assertTrue(mirpur.offers("c3", "b1", null))
        assertFalse(s.copy(mine = listOf("b2")).offers("c1", null, null))
        // the institution still has two, so a needed branch stays needed
        assertTrue(mirpur.asksBranch)
    }

    @Test
    fun filtersAndTheFormCarryTheBranch() {
        val f = LeadFilters(branchIds = listOf("b1"), departmentIds = listOf("d1"))
        assertEquals(listOf("branch", "department"), f.active())
        assertEquals(f, LeadFilters.from(f.toJson()))
        assertEquals(LeadFilters(departmentIds = listOf("d1")), f.without("branch"))
        assertEquals("b1", LeadForm(name = "Rahim", branchId = "b1").toRow(forEdit = false)["branch_id"])
        assertFalse(LeadForm(name = "Rahim").toRow(forEdit = false).containsKey("branch_id"))
        assertTrue(LeadForm(name = "Rahim").toRow(forEdit = true).containsKey("branch_id"))
        assertEquals("b1", LeadForm(branchId = "b1", departmentId = "d1").next().branchId)
    }

    @Test
    fun aNewInstitutionsTypesPickItsStructure() {
        assertNull(StructurePresets.forTypes(emptyList()))
        val school = StructurePresets.forTypes(listOf("high_school"))!!
        assertEquals("school", school.key)
        assertFalse(school.showBatches)
        assertEquals("college", StructurePresets.forTypes(listOf("polytechnic"))!!.key)
        val mixed = StructurePresets.forTypes(listOf("primary", "coaching"))!!
        assertEquals("school", mixed.key)
        assertTrue(mixed.showBatches)
        assertEquals("coaching", StructurePresets.keyForType("anything"))
    }
}
