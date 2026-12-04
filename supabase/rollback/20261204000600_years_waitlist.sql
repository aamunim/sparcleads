-- Rollback for 20261204000600_years_waitlist.sql
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('waitlist') where exists (select 1 from cron.job where jobname = 'waitlist');
    end if;
end
$$;
drop function if exists public.year_close_undo(uuid), public.year_close(uuid, jsonb), public.year_close_preview(uuid),
    public.year_open(uuid, boolean), public.year_create_next(uuid, jsonb, boolean), public.waitlist_list(uuid, uuid),
    public.lead_waitlist(uuid), public.waitlist_close(uuid, text, text), public.waitlist_add(uuid, uuid, uuid, text),
    public.admission_batches(uuid, uuid);
drop trigger if exists batches_seats_changed on public.batches;
drop trigger if exists batches_default_year on public.batches;
drop trigger if exists leads_9_seat_freed on public.leads;
drop trigger if exists leads_2_seat_hold on public.leads;
drop function if exists private.year_batch_name(text, text, text), private.year_batches_to_copy(uuid, uuid),
    private.waitlist_tick(), private.waitlist_row(public.waitlist_entries), private.batches_seats_changed(),
    private.leads_seat_freed(), private.leads_seat_hold(), private.waitlist_offer_next(uuid),
    private.waitlist_tell(public.waitlist_entries, text, text, text), private.waitlist_position(public.waitlist_entries),
    private.waitlist_cfg(uuid), private.batch_held(uuid, uuid), private.batches_default_year();
drop table if exists public.year_closures, public.waitlist_entries;
drop index if exists public.batches_year_idx;
alter table public.batches drop column if exists academic_year_id;
delete from public.notification_kinds where key = 'waitlist';
delete from public.app_settings where key = 'waitlist';
delete from public.setting_definitions where key = 'waitlist';
-- set_lead_year and admission_batches(uuid) return to their 20261204000100_admission.sql versions:
-- re-run those two functions from that file after this rollback.
