package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject

/** Result of the `boot_info()` RPC (spec §1.7 §1.1 additions). */
@Serializable
data class BootInfo(
    val profile: Profile,
    @SerialName("current_institution_id") val currentInstitutionId: String? = null,
    val memberships: List<Membership> = emptyList()
)

@Serializable
data class Profile(
    val id: String,
    @SerialName("full_name") val fullName: String? = null,
    val email: String? = null,
    val phone: String? = null,
    @SerialName("must_change_password") val mustChangePassword: Boolean = false,
    @SerialName("password_expired") val passwordExpired: Boolean = false,
    @SerialName("last_institution_id") val lastInstitutionId: String? = null
)

@Serializable
data class Membership(
    @SerialName("institution_id") val institutionId: String,
    val slug: String,
    val name: String,
    @SerialName("name_bn") val nameBn: String? = null,
    @SerialName("institution_status") val institutionStatus: String,
    @SerialName("is_account_owner") val isAccountOwner: Boolean = false,
    @SerialName("role_key") val roleKey: String,
    @SerialName("membership_status") val membershipStatus: String
)

/** Result of `switch_institution()`: what the app renders from. */
@Serializable
data class Bootstrap(
    val institution: Institution,
    @SerialName("role_key") val roleKey: String,
    @SerialName("is_account_owner") val isAccountOwner: Boolean = false,
    @SerialName("mfa_required") val mfaRequired: Boolean = false,
    val permissions: List<String> = emptyList()
)

@Serializable
data class Institution(
    val id: String,
    val slug: String,
    val name: String,
    @SerialName("name_bn") val nameBn: String? = null,
    val status: String,
    @SerialName("time_zone") val timeZone: String = "Asia/Dhaka",
    val writable: Boolean = true
)

/** Result of `invitation_preview()`. */
@Serializable
data class InvitePreview(
    val state: String,
    @SerialName("institution_name") val institutionName: String? = null,
    @SerialName("institution_name_bn") val institutionNameBn: String? = null,
    @SerialName("role_name_en") val roleNameEn: String? = null,
    @SerialName("role_name_bn") val roleNameBn: String? = null,
    @SerialName("inviter_name") val inviterName: String? = null,
    @SerialName("target_hint") val targetHint: String? = null,
    @SerialName("expires_at") val expiresAt: String? = null,
    @SerialName("already_member") val alreadyMember: Boolean = false
)

/** Result of `accept_invitation()`. */
@Serializable
data class AcceptResult(
    val joined: Boolean = false,
    @SerialName("already_member") val alreadyMember: Boolean = false,
    @SerialName("institution_id") val institutionId: String? = null,
    @SerialName("institution_name") val institutionName: String? = null,
    val error: String? = null
)

/** One row of `my_notifications()` (spec §1.15 §3.4). */
@Serializable
data class Notice(
    val id: String,
    val kind: String,
    val title: String,
    val body: String = "",
    val data: JsonObject = JsonObject(emptyMap()),
    val urgent: Boolean = false,
    @SerialName("created_at") val createdAt: String,
    @SerialName("read_at") val readAt: String? = null
)

/** `my_unread_counts()`: here, and per other institution (§1.29.5). */
@Serializable
data class UnreadCounts(val current: Int = 0, val elsewhere: List<UnreadElsewhere> = emptyList())

@Serializable
data class UnreadElsewhere(@SerialName("institution_id") val institutionId: String, val name: String, val unread: Int)

/** `app_version_policy()` (§1.19), readable before sign-in. */
@Serializable
data class VersionPolicy(
    @SerialName("min_supported_version_code") val minSupportedVersionCode: Int = 1,
    @SerialName("min_push_version_code") val minPushVersionCode: Int = 1,
    @SerialName("android_package") val androidPackage: String? = null
)

/** `app_brand()` (§1.19): what the login screen and theme may use. */
@Serializable
data class Brand(
    @SerialName("institution_id") val institutionId: String,
    val name: String,
    @SerialName("name_bn") val nameBn: String? = null,
    @SerialName("short_name") val shortName: String? = null,
    @SerialName("login_title") val loginTitle: String? = null,
    @SerialName("login_note") val loginNote: String? = null,
    @SerialName("hero_color") val heroColor: String? = null,
    @SerialName("accent_color") val accentColor: String? = null,
    @SerialName("logo_path") val logoPath: String? = null
)

/** Members screen data (`members_list`). */
@Serializable
data class MemberRow(
    @SerialName("user_id") val userId: String,
    val name: String? = null,
    val email: String? = null,
    val phone: String? = null,
    @SerialName("role_key") val roleKey: String,
    @SerialName("role_name") val roleName: String? = null,
    @SerialName("role_name_bn") val roleNameBn: String? = null,
    val status: String,
    val me: Boolean = false,
    /** The branches and departments this member is limited to (D289); empty = the whole institution. */
    @SerialName("branch_ids") val branchIds: List<String>? = null,
    @SerialName("department_ids") val departmentIds: List<String>? = null
)

@Serializable
data class PendingInvite(
    val id: String,
    val method: String,
    val target: String? = null,
    @SerialName("name_hint") val nameHint: String? = null,
    @SerialName("role_key") val roleKey: String,
    @SerialName("expires_at") val expiresAt: String,
    val uses: Int = 0,
    @SerialName("max_uses") val maxUses: Int = 1
)

@Serializable
data class RoleChoice(
    val key: String,
    val name: String,
    @SerialName("name_bn") val nameBn: String? = null,
    @SerialName("can_offer") val canOffer: Boolean = false
)

@Serializable
data class Members(
    val members: List<MemberRow> = emptyList(),
    val invites: List<PendingInvite> = emptyList(),
    val roles: List<RoleChoice> = emptyList()
)

/** `create_invitation`: shown once (§1.29.2). */
@Serializable
data class CreatedInvite(
    val id: String,
    val token: String,
    val code: String,
    val path: String,
    @SerialName("expires_at") val expiresAt: String,
    @SerialName("institution_name") val institutionName: String? = null
)

/** One active member's sign-in safety (`staff_security`, §1.26): two-step, codes left, devices, last seen. */
@Serializable
data class StaffMember(
    @SerialName("user_id") val userId: String,
    val name: String = "",
    @SerialName("role_key") val roleKey: String = "",
    @SerialName("two_step_required_from") val twoStepRequiredFrom: String? = null,
    @SerialName("recovery_codes_left") val recoveryCodesLeft: Int = 0,
    val sessions: Int = 0,
    @SerialName("other_sessions") val otherSessions: Int = 0,
    @SerialName("last_seen_at") val lastSeenAt: String? = null,
    @SerialName("meets_rules") val meetsRules: Boolean = true
)

@Serializable
data class StaffSecurity(val members: List<StaffMember> = emptyList(), val meeting: Int = 0, val total: Int = 0) {
    /** Members who do not meet the two-step rule come first. */
    val sorted get() = members.sortedBy { it.meetsRules }
}
