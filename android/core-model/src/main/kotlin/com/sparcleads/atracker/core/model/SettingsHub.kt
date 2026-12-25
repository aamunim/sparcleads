package com.sparcleads.atracker.core.model

import java.text.Normalizer

/** One tile of Settings (§2.28): where it opens, its section, and who sees it. */
data class HubTile(
    val key: String,
    val section: String,
    /** Any of these permissions shows the tile; empty = everyone. "*" always does. */
    val anyOf: List<String> = emptyList(),
    /** Hidden while the institution is read-only (closing, suspended). */
    val needsWrite: Boolean = false
)

object SettingsHub {
    val sections = listOf("institution", "admissions", "leads", "rules", "communication", "office", "data", "team")

    val tiles = listOf(
        HubTile("instprofile", "institution", listOf("settings.manage"), needsWrite = true),
        HubTile("branches", "institution", listOf("config.branches"), needsWrite = true),
        HubTile("structure", "institution", listOf("settings.manage"), needsWrite = true),
        HubTile("branding", "institution", listOf("config.branding"), needsWrite = true),
        HubTile("terms", "institution", listOf("config.terminology"), needsWrite = true),
        HubTile("modules", "institution", listOf("config.modules"), needsWrite = true),
        HubTile("securitypolicy", "institution", listOf("security.manage"), needsWrite = true),
        HubTile("helpsettings", "institution", listOf("help.manage"), needsWrite = true),
        HubTile("dataclosing", "institution", listOf("institution.export", "institution.close")),
        HubTile("members", "institution", listOf("members.invite", "users.manage", "members.deactivate")),
        HubTile("language", "institution"),
        HubTile("types", "institution", listOf("onboarding.manage"), needsWrite = true),
        HubTile("list:courses", "admissions", listOf("settings.manage"), needsWrite = true),
        HubTile("years", "admissions", listOf("year.manage"), needsWrite = true),
        HubTile("admission", "admissions", listOf("settings.manage"), needsWrite = true),
        HubTile("papers", "admissions", listOf("settings.manage"), needsWrite = true),
        HubTile("fees", "admissions", listOf("settings.manage"), needsWrite = true),
        HubTile("onlinepay", "admissions", listOf("settings.manage"), needsWrite = true),
        HubTile("selfservice", "admissions", listOf("settings.manage"), needsWrite = true),
        HubTile("workflow", "admissions", listOf("settings.manage"), needsWrite = true),
        HubTile("approvalflows", "admissions", listOf("settings.manage"), needsWrite = true),
        HubTile("numbers", "admissions", listOf("settings.manage"), needsWrite = true),
        HubTile("documents", "admissions", listOf("settings.manage"), needsWrite = true),
        HubTile("concessions", "admissions", listOf("settings.manage"), needsWrite = true),
        HubTile("studentstab", "admissions", listOf("settings.manage"), needsWrite = true),
        HubTile("collection", "data", listOf("payments.manage")),
        HubTile("reportsettings", "data", listOf("settings.manage"), needsWrite = true),
        HubTile("selection", "admissions", listOf("lottery.manage", "tests.manage", "tests.marks_entry", "portal.manage")),
        HubTile("fields", "leads", listOf("config.fields"), needsWrite = true),
        HubTile("blocklist", "leads", listOf("forms.block"), needsWrite = true),
        HubTile("forms", "leads", listOf("config.forms"), needsWrite = true),
        HubTile("list:pipeline_stages", "leads", listOf("settings.manage"), needsWrite = true),
        HubTile("list:lead_sources", "leads", listOf("settings.manage"), needsWrite = true),
        HubTile("boardsettings", "leads", listOf("settings.manage"), needsWrite = true),
        HubTile("visitsettings", "leads", listOf("settings.manage"), needsWrite = true),
        HubTile("voicenotes", "leads", listOf("settings.manage"), needsWrite = true),
        HubTile("leadcards", "leads", listOf("settings.manage"), needsWrite = true),
        HubTile("leadfilters", "leads", listOf("settings.manage")),
        HubTile("notnow", "leads", listOf("settings.manage"), needsWrite = true),
        HubTile("feedbacksettings", "leads", listOf("settings.manage"), needsWrite = true),
        HubTile("list:tags", "leads", listOf("settings.manage"), needsWrite = true),
        HubTile("list:lead_types", "leads", listOf("settings.manage"), needsWrite = true),
        HubTile("templates", "leads", listOf("settings.manage", "config.templates")),
        HubTile("smssettings", "communication", listOf("settings.manage"), needsWrite = true),
        HubTile("emailsettings", "communication", listOf("settings.manage"), needsWrite = true),
        HubTile("messaging", "communication", listOf("config.messaging"), needsWrite = true),
        HubTile("staffsms", "communication", listOf("settings.manage"), needsWrite = true),
        HubTile("referralsettings", "leads", listOf("settings.manage"), needsWrite = true),
        HubTile("aisettings", "leads", listOf("settings.manage"), needsWrite = true),
        HubTile("supsettings", "team", listOf("settings.manage"), needsWrite = true),
        HubTile("calendar", "office", listOf("settings.manage"), needsWrite = true),
        HubTile("import", "data", listOf("import.run"), needsWrite = true),
        HubTile("export", "data", listOf("leads.export")),
        HubTile("contactsaccess", "data", listOf("settings.manage"), needsWrite = true),
        HubTile("confighistory", "data", listOf("settings.manage")),
        HubTile("integrations", "data", listOf("settings.manage")),
        HubTile("facebook", "data", listOf("settings.manage"), needsWrite = true),
        HubTile("sheets", "data", listOf("settings.manage"), needsWrite = true),
        HubTile("drive", "data", listOf("settings.manage"), needsWrite = true),
        HubTile("assignment", "rules", listOf("config.assignment"), needsWrite = true),
        HubTile("automation", "rules", listOf("config.rules", "settings.manage"), needsWrite = true),
        HubTile("scoring", "rules", listOf("settings.manage"), needsWrite = true),
        HubTile("sla", "rules", listOf("config.assignment", "settings.manage"), needsWrite = true),
        HubTile("activity", "team", listOf("settings.manage", "leads.view_all", "leads.view_team")),
        HubTile("teams", "team", listOf("users.manage")),
        HubTile("activitysettings", "team", listOf("settings.manage"), needsWrite = true),
        HubTile("creditsettings", "team", listOf("settings.manage"), needsWrite = true),
        HubTile("roles", "team", listOf("config.roles", "users.manage")),
        HubTile("doublecall", "team", listOf("settings.manage"), needsWrite = true),
        HubTile("calllock", "team", listOf("settings.manage"), needsWrite = true),
        HubTile("notifsettings", "team", listOf("settings.manage"), needsWrite = true),
        HubTile("webaccess", "team", listOf("settings.manage"), needsWrite = true),
        HubTile("callsync", "team")
    )

    /** The tiles this person may open, in hub order. */
    fun visible(permissions: Collection<String>, writable: Boolean): List<HubTile> = tiles.filter { t ->
        (!t.needsWrite || writable) && (t.anyOf.isEmpty() || "*" in permissions || t.anyOf.any { it in permissions })
    }

    /** The search box: every word must appear in the title or the description (any case). */
    fun matches(query: String, title: String, description: String): Boolean {
        val text = plain("$title $description")
        return plain(query).split(' ').filter { it.isNotBlank() }.all { it in text }
    }

    /** Lower case, and one spelling of য়, ড়, ঢ়, which keyboards write in two ways. */
    private fun plain(s: String) = Normalizer.normalize(s, Normalizer.Form.NFC).lowercase()
}
