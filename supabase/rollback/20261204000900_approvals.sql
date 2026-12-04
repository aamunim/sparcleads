-- Rollback for 20261204000900_approvals.sql
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('approvals') where exists (select 1 from cron.job where jobname = 'approvals');
    end if;
end
$$;
drop function if exists public.approval_decide(uuid, boolean, text), public.approval_cancel(uuid),
    public.approvals_inbox(text), public.approvals_to_answer(), public.lead_approvals(uuid),
    public.approval_flows_list(), public.approval_flow_save(text, jsonb);
drop function if exists private.approvals_tick(), private.approval_row(public.approval_requests),
    private.approval_by_name(public.approval_requests), private.approval_apply(public.approval_requests),
    private.approval_drop(public.approval_requests, text, text),
    private.approval_open(public.approval_flows, text, uuid, uuid, jsonb, text, numeric, numeric),
    private.approval_tell_requester(public.approval_requests, text, text, text),
    private.approval_tell_step(public.approval_requests), private.approval_flow_for(uuid, text, numeric, numeric),
    private.approval_replaying(), private.approval_step_done(public.approval_requests),
    private.approval_eligible(public.approval_requests, uuid), private.approver_matches(public.approval_requests, jsonb, uuid),
    private.is_admin_member(uuid, uuid);
drop table if exists public.approval_decisions, public.approval_requests, public.approval_flows;
delete from public.notifications where kind in ('approval_requested', 'approval_decided');
delete from public.notification_kinds where key in ('approval_requested', 'approval_decided');
-- request_discount, decide_discount, cancel_discount, discount_queue, discounts_to_answer, record_refund and
-- set_final_fee return to their 20261204000300_fees.sql versions, and academic_year_save to its
-- 20261204000100_admission.sql version: re-run those functions from those files after this rollback.
