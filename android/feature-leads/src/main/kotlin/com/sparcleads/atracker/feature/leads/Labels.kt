package com.sparcleads.atracker.feature.leads

import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalConfiguration
import com.sparcleads.atracker.core.i18n.R as S
import com.sparcleads.atracker.core.model.LeadForm
import com.sparcleads.atracker.core.model.LookupItem
import com.sparcleads.atracker.core.model.Stage

/** A list item's name in the app language: the Bangla name when there is one and the app is in Bangla. */
@Composable
internal fun localName(name: String, nameBn: String?): String =
    if (LocalConfiguration.current.locales[0].language == "bn" && !nameBn.isNullOrBlank()) nameBn else name

@Composable
internal fun Stage.displayName(): String = localName(name, nameBn)

@Composable
internal fun LookupItem.displayName(): String = localName(name, nameBn)

internal fun problemText(p: LeadForm.Problem) = when (p) {
    LeadForm.Problem.NAME_MISSING -> S.string.lead_err_name
    LeadForm.Problem.NAME_TOO_LONG -> S.string.lead_err_name_long
    LeadForm.Problem.CONTACT_MISSING -> S.string.lead_err_contact
    LeadForm.Problem.PHONE_INVALID -> S.string.lead_err_phone
    LeadForm.Problem.WHATSAPP_INVALID -> S.string.lead_err_whatsapp
    LeadForm.Problem.USERNAME_INVALID -> S.string.lead_err_username
    LeadForm.Problem.COURSE_MISSING -> S.string.lead_err_course
    LeadForm.Problem.ALT_PHONE_INVALID -> S.string.lead_err_phone
    LeadForm.Problem.GUARDIAN_PHONE_INVALID -> S.string.lead_err_phone
    LeadForm.Problem.EMAIL_INVALID -> S.string.lead_err_email
    LeadForm.Problem.NOTES_TOO_LONG -> S.string.lead_err_notes
    LeadForm.Problem.INTRO_TOO_LONG -> S.string.lead_err_intro
}

internal fun activityLabel(action: String) = when (action) {
    "created" -> S.string.act_created
    "sms_sent" -> S.string.act_sms_sent
    "email_sent" -> S.string.act_email_sent
    "email_bounced" -> S.string.act_email_bounced
    "self_link_sent" -> S.string.act_self_link_sent
    "self_link_revoked" -> S.string.act_self_link_revoked
    "self_opened" -> S.string.act_self_opened
    "self_unlocked" -> S.string.act_self_unlocked
    "self_form_submitted" -> S.string.act_self_form_submitted
    "self_form_reopened" -> S.string.act_self_form_reopened
    "self_paper_uploaded" -> S.string.act_self_paper_uploaded
    "self_slot_booked" -> S.string.act_self_slot_booked
    "self_slot_changed" -> S.string.act_self_slot_changed
    "self_slot_cancelled" -> S.string.act_self_slot_cancelled
    "self_offer_accepted" -> S.string.slot_accepted
    "self_offer_declined" -> S.string.slot_declined
    "self_payment_started" -> S.string.act_self_payment_started
    "test_time_moved" -> S.string.act_test_time_moved
    "paper_file_rejected" -> S.string.act_paper_file_rejected
    "email_unsubscribed" -> S.string.act_email_unsubscribed
    "stage" -> S.string.act_stage
    "rating" -> S.string.act_rating
    "assigned" -> S.string.act_assigned
    "fields" -> S.string.act_fields
    "deleted" -> S.string.act_deleted
    "restored" -> S.string.act_restored
    "web_form" -> S.string.act_web_form
    "follow_up_set" -> S.string.act_follow_up_set
    "follow_up_cancelled" -> S.string.act_follow_up_cancelled
    "call_logged" -> S.string.act_call_logged
    "call_deleted" -> S.string.act_call_deleted
    "call_note_deleted" -> S.string.act_call_note_deleted
    "entry_restored" -> S.string.act_entry_restored
    "merged" -> S.string.act_merged
    "merged_away" -> S.string.act_merged_away
    "unmerged" -> S.string.act_unmerged
    "handover_created" -> S.string.act_handover_created
    "handover_ack" -> S.string.act_handover_ack
    "handover_task_done" -> S.string.act_handover_task_done
    "handover_cancelled" -> S.string.act_handover_cancelled
    "visit_planned" -> S.string.act_visit_planned
    "visit_moved" -> S.string.act_visit_moved
    "visit_done" -> S.string.act_visit_done
    "visit_missed" -> S.string.act_visit_missed
    "visit_cancelled" -> S.string.act_visit_cancelled
    "bank_pulled" -> S.string.act_bank_pulled
    "bank_returned" -> S.string.act_bank_returned
    "shared_whatsapp" -> S.string.act_shared_whatsapp
    "note_added" -> S.string.act_note_added
    "voice_added" -> S.string.act_voice_added
    "voice_deleted" -> S.string.act_voice_deleted
    "voice_restored" -> S.string.act_voice_restored
    "file_added" -> S.string.act_file_added
    "file_deleted" -> S.string.act_file_deleted
    "files_downloaded" -> S.string.act_files_downloaded
    "tag_added" -> S.string.act_tag_added
    "tag_removed" -> S.string.act_tag_removed
    "requirements_skipped" -> S.string.act_requirements_skipped
    "rule_applied" -> S.string.act_rule_applied
    "feedback_sent" -> S.string.act_feedback_sent
    "feedback_received" -> S.string.act_feedback_received
    "admitted" -> S.string.actl_admitted
    "admission_cancelled" -> S.string.act_admission_cancelled
    "admission_approval_cleared" -> S.string.act_admission_approval_cleared
    "placement_changed" -> S.string.act_placement_changed
    "external_id_set" -> S.string.act_external_id_set
    "student_fields_changed" -> S.string.act_student_fields_changed
    "year_changed" -> S.string.act_year_changed
    "year_carried" -> S.string.act_year_carried
    "workflow_done" -> S.string.act_workflow_done
    "workflow_undone" -> S.string.act_workflow_undone
    "approval_requested" -> S.string.act_approval_requested
    "approval_approved" -> S.string.act_approval_approved
    "approval_rejected" -> S.string.act_approval_rejected
    "approval_escalated" -> S.string.act_approval_escalated
    "approval_expired" -> S.string.act_approval_expired
    "negotiation_started" -> S.string.act_negotiation_started
    "negotiation_event" -> S.string.act_negotiation_event
    "discount_requested" -> S.string.act_discount_requested
    "discount_approved" -> S.string.act_discount_approved
    "discount_rejected" -> S.string.act_discount_rejected
    "discount_cancelled" -> S.string.act_discount_cancelled
    "final_fee_changed" -> S.string.act_final_fee_changed
    "payment_received" -> S.string.act_payment_received
    "payment_refunded" -> S.string.act_payment_refunded
    "payment_voided" -> S.string.act_payment_voided
    "payment_link_sent" -> S.string.act_payment_link_sent
    "refund_sent" -> S.string.act_refund_sent
    "college_receipt_set" -> S.string.act_college_receipt_set
    "paper_received" -> S.string.act_paper_received
    "paper_not_needed" -> S.string.act_paper_not_needed
    "paper_unticked" -> S.string.act_paper_unticked
    "paper_returned" -> S.string.act_paper_returned
    "paper_back_with_us" -> S.string.act_paper_back_with_us
    "paper_folder_set" -> S.string.act_paper_folder_set
    "paper_folder_removed" -> S.string.act_paper_folder_removed
    "document_issued" -> S.string.act_document_issued
    "document_voided" -> S.string.act_document_voided
    "guardian_added" -> S.string.act_guardian_added
    "guardian_changed" -> S.string.act_guardian_changed
    "guardian_removed" -> S.string.act_guardian_removed
    "waitlist_added" -> S.string.act_waitlist_added
    "waitlist_offered" -> S.string.act_waitlist_offered
    "waitlist_expired" -> S.string.act_waitlist_expired
    "waitlist_declined" -> S.string.act_waitlist_declined
    "waitlist_removed" -> S.string.act_waitlist_removed
    "lottery_entered" -> S.string.act_lottery_entered
    "lottery_result" -> S.string.act_lottery_result
    "lottery_called" -> S.string.act_lottery_called
    "lottery_confirmed" -> S.string.act_lottery_confirmed
    "lottery_withdrawn" -> S.string.act_lottery_withdrawn
    "lottery_expired" -> S.string.act_lottery_expired
    "test_registered" -> S.string.act_test_registered
    "test_marks_changed" -> S.string.act_test_marks_changed
    "merit_result" -> S.string.act_merit_result
    "portal_applied" -> S.string.act_portal_applied
    "portal_result" -> S.string.act_portal_result
    "event_captured" -> S.string.act_event_captured
    "event_met_again" -> S.string.act_event_met_again
    "referral" -> S.string.act_referral
    "shares_set" -> S.string.act_shares_set
    "double_call" -> S.string.act_double_call
    "call_lock_override" -> S.string.act_call_lock_override
    "re_enquiry" -> S.string.act_re_enquiry
    "api" -> S.string.act_api
    else -> S.string.act_other
}
