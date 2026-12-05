-- Rollback of 20261205001700_ai_credit.sql: the credit tables, functions, trigger and setting go;
-- can_see_contribution and ai_has_work go back to their earlier versions. Shares the AI already wrote
-- (admission_shares method 'ai') stay, as D167 allows that method.
drop trigger if exists leads_ai_credit on public.leads;

drop function if exists public.ai_credit_get(uuid);
drop function if exists public.ai_credit_redo(uuid);
drop function if exists public.ai_credit_queue_all();
drop function if exists public.ai_credit_overview();
drop function if exists public.ai_credit_claim(integer);
drop function if exists public.ai_credit_save(uuid, text, jsonb, text, text, text, boolean, text);
drop function if exists public.ai_credit_fail(uuid, text, boolean);
drop function if exists public.ai_credit_release(uuid, text);
drop function if exists private.ai_credit_admin();
drop function if exists private.ai_credit_input(uuid);
drop function if exists private.ai_credit_on_admit();
drop function if exists private.ai_credit_enqueue(uuid, uuid, text, timestamptz, uuid);

create or replace function public.can_see_contribution()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(public.is_active_member() and (public.has_permission('settings.manage')
        or public.has_permission('leads.view_all') or public.has_permission('reports.view_all')), false)
$$;

create or replace function private.ai_has_work()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from public.ai_provider_status where test_state = 'pending')
        or exists (select 1 from public.lead_chances c where c.status = 'pending' and c.due_at <= now()
                   and private.ai_chance_ready(c.institution_id)
                   and (c.queue_kind in ('check', 'group_now') or (private.ai_chance_plan(c.institution_id) ->> 'budget_ok')::boolean
                        or (private.ai_chance_plan(c.institution_id) ->> 'free')::boolean))
$$;
revoke execute on function private.ai_has_work() from public, anon, authenticated;

drop function if exists private.ai_credit_ready(uuid);
drop function if exists private.ai_credit_plan(uuid);
drop function if exists private.ai_credit_cfg(uuid);

drop table if exists public.admission_credit_answers;
drop table if exists public.admission_credits;

delete from public.app_settings where key = 'ai_credit';
delete from public.setting_definitions where key = 'ai_credit';
