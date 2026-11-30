package com.sparcleads.atracker.core.model

/** Default role keys (decisions D1). Institutions may add custom roles; these keys are fixed. */
enum class Role(val key: String, val isSystem: Boolean) {
    OWNER("owner", true),
    ADMIN("admin", true),
    MANAGER("manager", false),
    TEAM_LEADER("team_leader", true),
    COUNSELLOR("counsellor", true),
    ACCOUNTS("accounts", false),
    VIEWER("viewer", false)
    ;

    companion object {
        fun fromKey(key: String): Role? = entries.firstOrNull { it.key == key }
    }
}
