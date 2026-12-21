package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

class InstitutionTypesTest {
    private val json = Json { ignoreUnknownKeys = true }

    @Test
    fun primaryAndHighSchoolShareTheSchoolPack() {
        assertEquals("school", InstitutionTypes.packFor("primary"))
        assertEquals("school", InstitutionTypes.packFor("high_school"))
        assertEquals("kg", InstitutionTypes.packFor("kg"))
        assertEquals("coaching", InstitutionTypes.packFor("coaching"))
    }

    @Test
    fun aTakenKeyGetsANumber() {
        assertEquals("college", InstitutionTypes.newKey("college", listOf("high_school")))
        assertEquals("college_2", InstitutionTypes.newKey("college", listOf("college")))
        assertEquals("college_3", InstitutionTypes.newKey("college", listOf("college", "college_2")))
    }

    @Test
    fun theNewestVersionIsAnUpdate() {
        val packs = listOf(
            PackInfo("school", "0.1.0", "School", "স্কুল"),
            PackInfo("school", "0.10.0", "School", "স্কুল"),
            PackInfo("school", "0.9.0", "School", "স্কুল")
        )
        assertEquals("0.10.0", InstitutionTypes.latest(packs, "school")?.version)
        val level = InstitutionLevel("high_school", "Secondary", "high_school", "school", "0.9.0")
        assertEquals("0.10.0", InstitutionTypes.update(level, packs)?.version)
        assertNull(InstitutionTypes.update(level.copy(packVersion = "0.10.0"), packs))
        assertNull(InstitutionTypes.update(level.copy(packId = null), packs))
    }

    @Test
    fun saveSendsEveryLevelAndOnlyNewPresets() {
        val existing = InstitutionTypes.keep(listOf(InstitutionLevel("high_school", "Secondary", "high_school", "school", "0.1.0")))
        val body = InstitutionTypes.saveBody(existing + LevelDraft("college", "college", " Higher secondary ", "college"))
        val levels = body["levels"]!!.jsonArray
        assertEquals(2, levels.size)
        assertFalse("pack_id" in levels[0].jsonObject)
        assertEquals("college", levels[1].jsonObject["pack_id"]!!.jsonPrimitive.content)
        assertEquals("Higher secondary", levels[1].jsonObject["name"]!!.jsonPrimitive.content)
    }

    @Test
    fun previewReadsTheServerAnswer() {
        val p = json.decodeFromString<PackPreview>(
            """{"pack_id": "school", "version": "0.1.0", "name_en": "Primary / high school", "name_bn": "প্রাথমিক / হাই স্কুল",
               "modules": [{"key": "lottery", "name_en": "Lottery", "name_bn": "লটারি", "added": true},
                           {"key": "lead_bank", "name_en": "Lead Bank", "name_bn": "লিড ব্যাংক", "added": false}],
               "stages": [{"key": "new", "name_en": "New", "name_bn": "নতুন", "kind": "open", "exists": true},
                          {"key": "form_bought", "name_en": "Form bought", "name_bn": "ফর্ম কিনেছে", "kind": "open", "exists": false},
                          {"key": "enrolled", "name_en": "Enrolled", "name_bn": "ভর্তি", "kind": "won", "exists": false}],
               "fields": [{"key": "current_class", "type": "text", "label_en": "Current class", "label_bn": "বর্তমান শ্রেণি", "exists": false}],
               "templates": [{"name": "লটারির ফল", "category": "other", "exists": true}],
               "rules": [{"key": "welcome_sms", "name_en": "Welcome SMS", "name_bn": "স্বাগত এসএমএস", "exists": false}],
               "fields_added": 1, "templates_added": 0, "rules_added": 1,
               "modules_added": ["lottery"], "stages_added": 1, "already_applied": false}"""
        )
        assertEquals(1, p.modulesAdded)
        assertEquals("Current class", p.fields.single().labelEn)
        assertEquals(true, p.templates.single().exists)
        assertEquals(1, p.rulesAdded)
        assertEquals(listOf("form_bought"), p.newStages.map { it.key })
    }

    @Test
    fun onboardingGetIgnoresTheRest() {
        val s = json.decodeFromString<TypesState>(
            """{"finished_at": null, "steps": {}, "levels": [{"id": "x", "institution_id": "y", "key": "main", "name": "Coaching",
               "institution_type": "coaching", "pack_id": "coaching", "pack_version": "0.1.0", "pack_applied_at": "2026-12-10T10:00:00Z",
               "sort": 1}], "packs": [{"pack_id": "coaching", "version": "0.1.0", "name_en": "Coaching", "name_bn": "কোচিং",
               "modules": [], "stages": 6}]}"""
        )
        assertEquals("coaching", s.levels.single().packId)
        assertEquals(1, s.packs.size)
    }
}
