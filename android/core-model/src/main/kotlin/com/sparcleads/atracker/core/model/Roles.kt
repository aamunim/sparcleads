package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull

// Settings → Roles (§2.4, D249).

/** One role as `roles_overview()` sends it. */
@Serializable
data class RoleRow(
    val key: String,
    val name: String,
    @SerialName("name_bn") val nameBn: String = name,
    val description: String? = null,
    val rank: Int = 0,
    @SerialName("acts_as") val actsAs: String = "caller",
    @SerialName("is_system") val isSystem: Boolean = false,
    val permissions: List<String> = emptyList(),
    val people: Int = 0,
    val invites: Int = 0,
    @SerialName("can_edit") val canEdit: Boolean = false
) {
    val everything: Boolean get() = "*" in permissions
}

/** A permission an institution can give. */
@Serializable
data class PermissionItem(val key: String, val group: String, val label: String, @SerialName("label_bn") val labelBn: String = label)

@Serializable
data class RolesOverview(
    @SerialName("can_edit") val canEdit: Boolean = false,
    @SerialName("is_owner") val isOwner: Boolean = false,
    @SerialName("my_rank") val myRank: Int = 0,
    val roles: List<RoleRow> = emptyList(),
    val permissions: List<PermissionItem> = emptyList()
) {
    /** Permissions by group, groups in a fixed order (unknown groups last, by name). */
    fun groups(): List<Pair<String, List<PermissionItem>>> = permissions.groupBy { it.group }.toList()
        .sortedWith(compareBy({ GROUP_ORDER.indexOf(it.first).let { i -> if (i < 0) Int.MAX_VALUE else i } }, { it.first }))

    companion object {
        val GROUP_ORDER = listOf(
            "leads", "pipeline", "team", "people", "reports", "messaging", "forms", "admission", "fees", "money",
            "billing", "structure", "config", "security", "admin", "help"
        )
    }
}

/** What the editor holds. `key` null = a new role. */
data class RoleDraft(
    val key: String? = null,
    val nameEn: String = "",
    val nameBn: String = "",
    val description: String = "",
    val actsAs: String = "caller",
    val permissions: Set<String> = DEFAULT_PERMISSIONS,
    val isSystem: Boolean = false
) {
    val nameOk: Boolean get() = nameEn.trim().length in 2..40 && nameBn.trim().length <= 40
    val descriptionOk: Boolean get() = description.trim().length <= 200

    fun toggle(perm: String, on: Boolean) = copy(permissions = if (on) permissions + perm else permissions - perm)

    companion object {
        val DEFAULT_PERMISSIONS = setOf("leads.view_own", "leads.edit_own")
        val ACTS = listOf("caller", "team_lead", "admin")

        fun of(r: RoleRow) = RoleDraft(r.key, r.name, r.nameBn, r.description.orEmpty(), r.actsAs, r.permissions.toSet(), r.isSystem)

        /** A copy is a new custom role with the same rights; the name gets a suffix the person edits. */
        fun copyOf(r: RoleRow, suffix: String) = of(r).copy(
            key = null,
            nameEn = "${r.name} $suffix".take(40),
            nameBn = "${r.nameBn} $suffix".take(40),
            isSystem = false,
            actsAs = r.actsAs,
            permissions = r.permissions.toSet() - "*"
        )
    }
}

/** The answer of `save_role` / `delete_role`: a key or ok, or an error code with details. */
data class RoleOutcome(
    val key: String? = null,
    val ok: Boolean = false,
    val error: String? = null,
    val keys: List<String> = emptyList(),
    val people: Int = 0,
    val invites: Int = 0
) {
    companion object {
        fun from(o: JsonObject) = RoleOutcome(
            key = (o["key"] as? JsonPrimitive)?.contentOrNull,
            ok = (o["ok"] as? JsonPrimitive)?.contentOrNull == "true",
            error = (o["error"] as? JsonPrimitive)?.contentOrNull,
            keys = (o["keys"] as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.orEmpty(),
            people = (o["people"] as? JsonPrimitive)?.intOrNull ?: 0,
            invites = (o["invites"] as? JsonPrimitive)?.intOrNull ?: 0
        )
    }
}
