package com.sparcleads.atracker.core.model

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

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
