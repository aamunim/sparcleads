-- Rollback for 20261204000300_fees.sql
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('fee-discounts') where exists (select 1 from cron.job where jobname = 'fee-discounts');
    end if;
end
$$;
drop function if exists public.payment_receipt(uuid), public.record_refund(uuid, jsonb), public.set_college_receipt(uuid, text),
    public.void_payment(uuid, text), public.record_payment(uuid, jsonb), public.fee_apply_course_list(uuid, text),
    public.set_final_fee(uuid, numeric, text), public.discounts_to_answer(), public.discount_queue(),
    public.cancel_discount(uuid), public.decide_discount(uuid, boolean, text), public.request_discount(uuid, jsonb),
    public.add_negotiation_event(uuid, text, numeric, text), public.start_negotiation(uuid, uuid), public.lead_fee(uuid),
    public.can_void_payment(), public.can_take_payment(), public.can_use_fees(), public.fees_on();
drop trigger if exists course_fees_refresh on public.course_fees;
drop trigger if exists leads_9_fee_on_admission on public.leads;
drop trigger if exists leads_3_fee_min_to_admit on public.leads;
drop function if exists private.fee_discounts_tick(), private.method_needs_txn(uuid, text), private.next_receipt(uuid, text, timestamptz),
    private.course_fees_refresh(), private.leads_fee_on_admission(), private.leads_fee_min_to_admit(), private.open_neg(uuid),
    private.stage_kind(uuid), private.fee_lead(uuid), private.refresh_lead_fee(uuid), private.lead_main_neg(uuid),
    private.lead_paid(uuid, uuid), private.neg_numbers(uuid), private.discount_active(public.fee_discounts),
    private.course_fee_list(uuid), private.can_change_final(uuid), private.discount_limit(uuid, uuid),
    private.fee_admin(uuid, uuid), private.member_role(uuid, uuid), private.fee_cfg(uuid);
alter table public.leads drop column if exists fee_status, drop column if exists fee_full, drop column if exists fee_discount,
    drop column if exists fee_final, drop column if exists fee_paid, drop column if exists fee_due,
    drop column if exists fee_last_paid_at, drop column if exists fee_updated_at;
drop table if exists public.receipt_counters, public.fee_payments, public.fee_discounts, public.negotiation_events,
    public.lead_negotiations;
delete from public.app_settings where key = 'fees';
delete from public.setting_definitions where key = 'fees';
