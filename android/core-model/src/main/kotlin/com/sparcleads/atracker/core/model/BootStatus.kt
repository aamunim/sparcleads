package com.sparcleads.atracker.core.model

/**
 * The app's status machine (spec §1.7 §1.1 and its SaaS additions). One status decides which
 * screens can be shown. App lock (1.26.4) and update-required (1.19) join in later steps.
 */
sealed interface BootStatus {
    data object Loading : BootStatus
    data class UpdateRequired(val androidPackage: String?) : BootStatus
    data object SignedOut : BootStatus
    data class Error(val message: String?) : BootStatus

    /** [expired]: the institution's password expiry ran out (D247), not a reset by an admin. */
    data class MustChangePassword(val expired: Boolean = false) : BootStatus
    data object NoInstitution : BootStatus
    data class PendingApproval(val institutionNames: List<String>) : BootStatus
    data class ChooseInstitution(val memberships: List<Membership>) : BootStatus
    data class InstitutionBlocked(val institutionName: String, val reason: BlockReason, val canSwitch: Boolean) : BootStatus
    data class NeedsMfa(val institutionName: String) : BootStatus
    data class Active(val bootstrap: Bootstrap, val canSwitch: Boolean) : BootStatus
}

enum class BlockReason { SUSPENDED, BEING_CLOSED, DELETED }

/** What the app should do next: show a status, or enter an institution first. */
sealed interface BootDecision {
    data class Show(val status: BootStatus) : BootDecision
    data class Enter(val institutionId: String) : BootDecision
}

/** Everything the decision depends on. Pure input, so the rules are unit-tested (BootResolverTest). */
data class BootInput(
    val sessionKnown: Boolean,
    val signedIn: Boolean,
    val bootInfo: BootInfo? = null,
    val bootInfoError: String? = null,
    /** The institution this session entered, if any. */
    val bootstrap: Bootstrap? = null,
    /** Last institution remembered on this device (DataStore), used when the server has none. */
    val deviceLastInstitutionId: String? = null,
    /** The installed versionCode, and the platform's minimum (§1.19). */
    val versionCode: Int = Int.MAX_VALUE,
    val policy: VersionPolicy? = null
)

object BootResolver {
    private val usable = setOf("trial", "active", "past_due", "grace", "read_only", "closing")

    fun decide(input: BootInput): BootDecision {
        // a phone below the minimum version cannot get past the update screen (§1.19 acceptance)
        input.policy?.let { if (input.versionCode < it.minSupportedVersionCode) return show(BootStatus.UpdateRequired(it.androidPackage)) }
        if (!input.sessionKnown) return show(BootStatus.Loading)
        if (!input.signedIn) return show(BootStatus.SignedOut)
        val info = input.bootInfo
            ?: return show(if (input.bootInfoError != null) BootStatus.Error(input.bootInfoError) else BootStatus.Loading)
        if (info.profile.mustChangePassword) return show(BootStatus.MustChangePassword(info.profile.passwordExpired))

        val active = info.memberships.filter { it.membershipStatus == "active" }
        if (active.isEmpty()) {
            val pending = info.memberships.filter { it.membershipStatus == "pending" }.map { it.name }
            return show(if (pending.isNotEmpty()) BootStatus.PendingApproval(pending) else BootStatus.NoInstitution)
        }
        val canSwitch = active.size > 1

        input.bootstrap?.let { b ->
            if (active.none { it.institutionId == b.institution.id }) return@let // membership ended: choose again
            blockReason(b.institution.status, b.isAccountOwner)?.let {
                return show(BootStatus.InstitutionBlocked(b.institution.name, it, canSwitch))
            }
            if (b.mfaRequired) return show(BootStatus.NeedsMfa(b.institution.name))
            return show(BootStatus.Active(b, canSwitch))
        }

        val last = info.profile.lastInstitutionId ?: input.deviceLastInstitutionId
        val target = active.firstOrNull { it.institutionId == last }
            ?: active.singleOrNull()
            ?: return show(BootStatus.ChooseInstitution(active))
        blockReason(target.institutionStatus, target.isAccountOwner)?.let {
            return show(BootStatus.InstitutionBlocked(target.name, it, canSwitch))
        }
        return BootDecision.Enter(target.institutionId)
    }

    /** Null when members may work in the institution (read-only still opens, with a banner). */
    fun blockReason(status: String, isAccountOwner: Boolean): BlockReason? = when {
        status == "suspended" -> BlockReason.SUSPENDED
        status == "deleted" -> BlockReason.DELETED
        status == "pending_deletion" && !isAccountOwner -> BlockReason.BEING_CLOSED
        status == "pending_deletion" -> null
        status in usable -> null
        else -> BlockReason.SUSPENDED
    }

    private fun show(status: BootStatus) = BootDecision.Show(status)
}
