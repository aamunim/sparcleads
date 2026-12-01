package com.sparcleads.atracker.core.model

import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Test

/** The JSON shapes match the RPCs in supabase/migrations (boot_info, switch_institution). */
class TenancyJsonTest {
    private val json = Json { ignoreUnknownKeys = true }

    @Test
    fun bootInfo() {
        val info = json.decodeFromString<BootInfo>(
            """
            {"profile": {"id": "u1", "full_name": "Asha", "email": "a@x.invalid", "phone": null,
                         "must_change_password": false, "last_institution_id": "i1"},
             "current_institution_id": null,
             "memberships": [{"institution_id": "i1", "slug": "one", "name": "One", "name_bn": null,
                              "institution_status": "active", "is_account_owner": true,
                              "role_key": "owner", "membership_status": "active"}]}
            """
        )
        assertEquals("i1", info.profile.lastInstitutionId)
        assertEquals("owner", info.memberships.single().roleKey)
    }

    @Test
    fun bootstrap() {
        val b = json.decodeFromString<Bootstrap>(
            """
            {"institution": {"id": "i1", "slug": "one", "name": "One", "name_bn": null, "status": "read_only",
                             "time_zone": "Asia/Dhaka", "writable": false},
             "role_key": "admin", "is_account_owner": false, "mfa_required": false,
             "permissions": ["leads.view_all", "users.manage"], "settings": {"time_zone": {"value": "Asia/Dhaka", "version": 0}}}
            """
        )
        assertEquals(false, b.institution.writable)
        assertEquals(listOf("leads.view_all", "users.manage"), b.permissions)
    }
}
