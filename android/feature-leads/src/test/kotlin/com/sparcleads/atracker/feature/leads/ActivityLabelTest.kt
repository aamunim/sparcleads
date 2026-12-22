package com.sparcleads.atracker.feature.leads

import com.sparcleads.atracker.core.i18n.R as S
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test

class ActivityLabelTest {
    /** What the server writes on a lead's timeline: each says what happened, not just "Change". */
    private val actions = """
        admitted admission_cancelled admission_approval_cleared placement_changed
        external_id_set student_fields_changed year_changed year_carried
        workflow_done workflow_undone approval_requested approval_approved
        approval_rejected approval_escalated approval_expired negotiation_started
        negotiation_event discount_requested discount_approved discount_rejected
        discount_cancelled final_fee_changed payment_received payment_refunded
        payment_voided payment_link_sent refund_sent college_receipt_set
        paper_received paper_not_needed paper_unticked paper_returned
        paper_back_with_us paper_folder_set paper_folder_removed document_issued
        document_voided guardian_added guardian_changed guardian_removed
        waitlist_added waitlist_offered waitlist_expired waitlist_declined
        waitlist_removed lottery_entered lottery_result lottery_called
        lottery_confirmed lottery_withdrawn lottery_expired test_registered
        test_marks_changed merit_result portal_applied portal_result
        event_captured event_met_again referral shares_set
        double_call call_lock_override re_enquiry api
    """.trim().split(Regex("\\s+"))

    @Test fun everyActionHasItsOwnName() {
        actions.forEach { assertNotEquals(it, S.string.act_other, activityLabel(it)) }
        assertEquals(actions.size, actions.map(::activityLabel).toSet().size)
    }

    @Test fun anUnknownActionIsAChange() = assertEquals(S.string.act_other, activityLabel("something_new"))
}
