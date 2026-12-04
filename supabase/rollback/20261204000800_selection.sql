-- Rollback for 20261204000800_selection.sql
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.unschedule('selection') where exists (select 1 from cron.job where jobname = 'selection');
    end if;
end
$$;
drop trigger if exists leads_9_lottery_confirm on public.leads;
drop function if exists public.public_results(text), public.lead_selection(uuid), public.external_apps_list(text, text),
    public.external_apps_import(text, jsonb, boolean), public.external_app_delete(uuid), public.external_app_save(uuid, uuid, jsonb),
    public.merit_unpublish(uuid, text), public.merit_publish(uuid, jsonb, text), public.merit_preview(uuid, numeric, integer, integer),
    public.test_marks_save(uuid, jsonb, text), public.test_candidate_remove(uuid, uuid), public.test_candidates_add(uuid, uuid[]),
    public.test_save(uuid, jsonb), public.test_get(uuid), public.tests_list(uuid),
    public.lottery_close(uuid), public.lottery_entry_set(uuid, text, text), public.lottery_publish(uuid),
    public.lottery_import(uuid, jsonb, boolean), public.lottery_verify(uuid), public.lottery_draw(uuid, text),
    public.lottery_entry_remove(uuid), public.lottery_entries_add(uuid, jsonb), public.lottery_save(uuid, jsonb),
    public.lottery_get(uuid), public.lotteries_list(uuid);
drop function if exists private.selection_tick(), private.external_app_row(public.external_applications),
    private.test_seat(uuid), private.test_row(public.admission_tests), private.merit_build(uuid, numeric, integer, integer),
    private.test_rank(uuid), private.try_numeric(text), private.try_date(text), private.test_manage(uuid, text),
    private.leads_lottery_confirm(), private.lottery_call_next(uuid, integer),
    private.lottery_entries_changed(public.lotteries), private.lottery_row(public.lotteries), private.lottery_manage(uuid),
    private.lottery_run(uuid, text), private.lottery_entries_hash(uuid), private.selection_reason(text),
    private.selection_tell(uuid, text, text, text);
drop table if exists public.external_applications, public.merit_lists, public.test_marks, public.admission_tests,
    public.lottery_draws, public.lottery_entries, public.lotteries;
delete from public.notification_kinds where key = 'selection';
update public.roles set permissions = array(select p from unnest(permissions) p
    where p not in ('lottery.manage', 'tests.manage', 'tests.marks_entry', 'portal.manage'));
delete from public.permissions where key in ('lottery.manage', 'tests.manage', 'tests.marks_entry', 'portal.manage');
-- private.roles_admission_default returns to its 20261204000100_admission.sql version:
-- re-run that function from that file after this rollback.
