package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class RolesTest {
    private val json = Json { ignoreUnknownKeys = true }

    @Test
    fun overviewDecodesAndGroupsInOrder() {
        val ov = json.decodeFromString<RolesOverview>(
            """{"can_edit":true,"is_owner":false,"my_rank":90,
               "roles":[{"key":"owner","name":"Owner","name_bn":"মালিক","rank":100,"acts_as":"admin","is_system":true,
                         "permissions":["*"],"people":1,"invites":0,"can_edit":false}],
               "permissions":[{"key":"config.roles","group":"config","label":"Roles","label_bn":"রোল"},
                              {"key":"zz.thing","group":"zz","label":"Thing","label_bn":"জিনিস"},
                              {"key":"leads.view_own","group":"leads","label":"See own leads","label_bn":"নিজের লিড দেখা"}]}"""
        )
        assertTrue(ov.roles.single().everything)
        assertEquals(listOf("leads", "config", "zz"), ov.groups().map { it.first })
    }

    @Test
    fun draftsStartSafeAndCopiesDropEverything() {
        val d = RoleDraft()
        assertNull(d.key)
        assertEquals("caller", d.actsAs)
        assertFalse(d.nameOk)
        assertTrue(d.copy(nameEn = "Front desk").nameOk)
        val owner = RoleRow("owner", "Owner", "মালিক", permissions = listOf("*", "leads.view_all"), isSystem = true, actsAs = "admin")
        val copy = RoleDraft.copyOf(owner, "(copy)")
        assertNull(copy.key)
        assertFalse(copy.isSystem)
        assertEquals("Owner (copy)", copy.nameEn)
        assertEquals(setOf("leads.view_all"), copy.permissions)
        assertEquals(setOf("leads.view_all", "x.y"), copy.toggle("x.y", true).permissions)
    }

    @Test
    fun outcomeReadsErrors() {
        val o = RoleOutcome.from(
            JsonObject(mapOf("error" to JsonPrimitive("more_rights"), "keys" to JsonArray(listOf(JsonPrimitive("billing.view")))))
        )
        assertEquals("more_rights", o.error)
        assertEquals(listOf("billing.view"), o.keys)
        assertTrue(RoleOutcome.from(JsonObject(mapOf("ok" to JsonPrimitive(true), "invites" to JsonPrimitive(2)))).ok)
        assertEquals("front_desk", RoleOutcome.from(JsonObject(mapOf("key" to JsonPrimitive("front_desk")))).key)
    }
}
