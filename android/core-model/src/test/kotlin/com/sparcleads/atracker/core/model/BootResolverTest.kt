package com.sparcleads.atracker.core.model

import org.junit.Assert.assertEquals
import org.junit.Test

class BootResolverTest {
    private fun membership(id: String, status: String = "active", inst: String = "active", owner: Boolean = false) =
        Membership(id, "slug-$id", "Inst $id", null, inst, owner, "counsellor", status)

    private fun info(vararg m: Membership, last: String? = null, mustChange: Boolean = false) =
        BootInfo(Profile("u1", mustChangePassword = mustChange, lastInstitutionId = last), null, m.toList())

    private fun bootstrap(id: String, status: String = "active", mfa: Boolean = false, owner: Boolean = false) =
        Bootstrap(Institution(id, "slug-$id", "Inst $id", null, status), "counsellor", owner, mfa)

    private fun decide(input: BootInput) = BootResolver.decide(input)
    private fun show(s: BootStatus) = BootDecision.Show(s)
    private val signedIn = BootInput(sessionKnown = true, signedIn = true)

    @Test fun loadingUntilTheSessionIsRead() = assertEquals(
        show(BootStatus.Loading),
        decide(BootInput(sessionKnown = false, signedIn = false))
    )

    @Test fun signedOut() = assertEquals(show(BootStatus.SignedOut), decide(BootInput(true, false)))

    @Test fun errorWhenBootInfoFailed() = assertEquals(show(BootStatus.Error("offline")), decide(signedIn.copy(bootInfoError = "offline")))

    @Test fun mustChangePasswordComesFirst() =
        assertEquals(show(BootStatus.MustChangePassword()), decide(signedIn.copy(bootInfo = info(membership("a"), mustChange = true))))

    @Test fun noInstitution() = assertEquals(show(BootStatus.NoInstitution), decide(signedIn.copy(bootInfo = info())))

    @Test fun pendingJoinRequest() = assertEquals(
        show(BootStatus.PendingApproval(listOf("Inst a"))),
        decide(signedIn.copy(bootInfo = info(membership("a", status = "pending"))))
    )

    @Test fun oneMembershipIsEnteredDirectly() = assertEquals(
        BootDecision.Enter("a"),
        decide(signedIn.copy(bootInfo = info(membership("a"))))
    )

    @Test fun lastInstitutionIsEntered() =
        assertEquals(BootDecision.Enter("b"), decide(signedIn.copy(bootInfo = info(membership("a"), membership("b"), last = "b"))))

    @Test fun deviceLastInstitutionIsUsedWhenServerHasNone() = assertEquals(
        BootDecision.Enter("b"),
        decide(signedIn.copy(bootInfo = info(membership("a"), membership("b")), deviceLastInstitutionId = "b"))
    )

    @Test fun severalMembershipsWithoutLastOneOpenTheSwitcher() {
        val a = membership("a")
        val b = membership("b")
        assertEquals(show(BootStatus.ChooseInstitution(listOf(a, b))), decide(signedIn.copy(bootInfo = info(a, b))))
    }

    @Test fun anEndedLastMembershipOpensTheSwitcher() {
        val a = membership("a")
        val b = membership("b")
        assertEquals(show(BootStatus.ChooseInstitution(listOf(a, b))), decide(signedIn.copy(bootInfo = info(a, b, last = "gone"))))
    }

    @Test fun suspendedInstitutionIsBlocked() = assertEquals(
        show(BootStatus.InstitutionBlocked("Inst a", BlockReason.SUSPENDED, canSwitch = true)),
        decide(signedIn.copy(bootInfo = info(membership("a", inst = "suspended"), membership("b"), last = "a")))
    )

    @Test fun pendingDeletionOpensOnlyForTheOwner() {
        assertEquals(
            show(BootStatus.InstitutionBlocked("Inst a", BlockReason.BEING_CLOSED, canSwitch = false)),
            decide(signedIn.copy(bootInfo = info(membership("a", inst = "pending_deletion"))))
        )
        assertEquals(
            BootDecision.Enter("a"),
            decide(signedIn.copy(bootInfo = info(membership("a", inst = "pending_deletion", owner = true))))
        )
    }

    @Test fun enteredInstitutionIsActive() {
        val b = bootstrap("a")
        assertEquals(show(BootStatus.Active(b, canSwitch = false)), decide(signedIn.copy(bootInfo = info(membership("a")), bootstrap = b)))
    }

    @Test fun readOnlyStillOpens() {
        val b = bootstrap("a", status = "read_only")
        assertEquals(show(BootStatus.Active(b, canSwitch = false)), decide(signedIn.copy(bootInfo = info(membership("a")), bootstrap = b)))
    }

    @Test fun secondFactorNeeded() = assertEquals(
        show(BootStatus.NeedsMfa("Inst a")),
        decide(signedIn.copy(bootInfo = info(membership("a")), bootstrap = bootstrap("a", mfa = true)))
    )

    @Test fun enteredInstitutionWhoseMembershipEndedIsLeft() = assertEquals(
        BootDecision.Enter("b"),
        decide(signedIn.copy(bootInfo = info(membership("b")), bootstrap = bootstrap("a")))
    )

    @Test fun anOldVersionMustUpdateEvenBeforeSignIn() {
        val policy = VersionPolicy(minSupportedVersionCode = 1200, androidPackage = "com.sparcleads.admissiontracker")
        assertEquals(
            show(BootStatus.UpdateRequired("com.sparcleads.admissiontracker")),
            decide(BootInput(sessionKnown = true, signedIn = false, versionCode = 1100, policy = policy))
        )
        assertEquals(
            show(BootStatus.SignedOut),
            decide(BootInput(sessionKnown = true, signedIn = false, versionCode = 1200, policy = policy))
        )
    }
}
