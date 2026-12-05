-- Rollback of 20261205001900_supervisor_ai.sql: the AI parts of the supervisor go; supervisor_run,
-- supervisor_tick and ai_has_work go back to their 7-D / 7-C versions.
drop function if exists public.supervisor_reports_latest();
drop function if exists public.supervisor_tip();
drop function if exists public.supervisor_coach(uuid, boolean);
drop function if exists public.supervisor_ask(text);
drop function if exists public.supervisor_asks_list(integer);
drop function if exists public.supervisor_targets(date);
drop function if exists public.supervisor_targets_set(date, jsonb);
drop function if exists public.supervisor_forecast(date);
drop function if exists public.supervisor_objections(integer);
drop function if exists public.supervisor_impact();
drop function if exists public.sup_ai_claim(integer);
drop function if exists public.sup_ai_save(uuid, text, jsonb, text, jsonb);
drop function if exists public.sup_ai_fail(uuid, text, boolean);
drop function if exists public.sup_ai_release(uuid, text);
drop function if exists private.sup_period_numbers(uuid, uuid[], timestamptz, timestamptz);
drop function if exists private.sup_ai_tick(uuid, boolean, integer, jsonb);
drop function if exists private.sup_ai_candidates(uuid);
drop function if exists private.sup_notes_todo(uuid, uuid, integer);
drop function if exists private.sup_notes_left(uuid);
drop function if exists private.sup_notes_collect(uuid);
drop function if exists private.sup_report_input(uuid, uuid[], timestamptz, timestamptz);
drop function if exists private.sup_ai_enqueue(uuid, text, uuid, uuid, date, uuid, uuid);
drop function if exists private.sup_use(uuid, text, integer);
drop function if exists private.sup_first_name(uuid);
drop function if exists private.sup_people(uuid, uuid);

create or replace function private.supervisor_run(p_institution_id uuid, p_heavy boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    defs jsonb := private.sup_rule_defs();
    cfg jsonb := private.supervisor_setting(p_institution_id);
    tz text := coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka');
    today date := (now() at time zone tz)::date;
    looked text[];
    n_new integer;
    n_fixed integer;
    cands jsonb;
begin
    select array_agg(k) into looked from jsonb_each(defs) d(k, v)
    where (p_heavy or not (v ->> 'heavy')::boolean) and not coalesce((v ->> 'ai')::boolean, false);

    -- the candidates as one value (no temp table, so the linter can follow it)
    select coalesce(jsonb_agg(to_jsonb(x)), '[]') into cands from private.sup_candidates(p_institution_id, p_heavy) x;

    -- snoozed whose time came → open
    update public.supervisor_findings set status = 'open', snooze_until = null, updated_at = now()
    where institution_id = p_institution_id and status = 'snoozed' and snooze_until <= now();

    -- refresh what is still there (a lead handed to someone else takes its finding along)
    update public.supervisor_findings f set user_id = c.user_id, lead_id = c.lead_id, lead_ids = coalesce(c.lead_ids, '{}'),
        info = c.info, updated_at = now()
    from jsonb_to_recordset(cands) as c(rule text, key text, user_id uuid, lead_id uuid, lead_ids uuid[], info jsonb, day date)
    where f.institution_id = p_institution_id and f.key = c.key and f.status in ('open', 'snoozed')
      and (f.user_id is distinct from c.user_id or f.info <> c.info or f.lead_ids <> coalesce(c.lead_ids, '{}'));

    -- gone by itself
    with gone as (
        update public.supervisor_findings f set status = 'fixed', closed_at = now(), updated_at = now()
        where f.institution_id = p_institution_id and f.status in ('open', 'snoozed') and f.rule = any (looked)
          and not exists (select 1 from jsonb_to_recordset(cands) as c(rule text, key text, user_id uuid, lead_id uuid, lead_ids uuid[], info jsonb, day date) where c.key = f.key)
        returning 1)
    select count(*) into n_fixed from gone;

    -- new ones (not marked done today, not marked wrong in the last 30 days)
    with ins as (
        insert into public.supervisor_findings (institution_id, rule, key, user_id, lead_id, lead_ids, severity, audience, info, day)
        select p_institution_id, c.rule, c.key, c.user_id, c.lead_id, coalesce(c.lead_ids, '{}'), defs #>> array[c.rule, 'sev'],
               defs #>> array[c.rule, 'aud'], c.info, c.day
        from jsonb_to_recordset(cands) as c(rule text, key text, user_id uuid, lead_id uuid, lead_ids uuid[], info jsonb, day date)
        where not exists (select 1 from public.supervisor_findings f where f.institution_id = p_institution_id and f.key = c.key
                          and (f.status in ('open', 'snoozed')
                               or (f.status = 'done' and (f.marked_at at time zone tz)::date = today)
                               or (f.status = 'wrong' and f.marked_at > now() - interval '30 days')))
        on conflict do nothing
        returning 1)
    select count(*) into n_new from ins;

    -- a day's finding ends with its day; anything open for over 30 days is too old
    update public.supervisor_findings set status = 'expired', closed_at = now(), updated_at = now()
    where institution_id = p_institution_id and status in ('open', 'snoozed')
      and ((day is not null and day < today) or created_at < now() - interval '30 days');
    -- findings of a rule switched off
    update public.supervisor_findings set status = 'expired', closed_at = now(), updated_at = now()
    where institution_id = p_institution_id and status in ('open', 'snoozed')
      and not coalesce((cfg #>> array['rules', rule, 'on'])::boolean, true);
    delete from public.supervisor_findings where institution_id = p_institution_id and closed_at < now() - interval '60 days';

    insert into public.supervisor_runs (institution_id, last_run, last_heavy, last_new, last_fixed)
    values (p_institution_id, now(), case when p_heavy then now() end, n_new, n_fixed)
    on conflict (institution_id) do update set last_run = now(),
        last_heavy = case when p_heavy then now() else public.supervisor_runs.last_heavy end,
        last_new = n_new, last_fixed = n_fixed;
    return jsonb_build_object('new', n_new, 'fixed', n_fixed,
        'open', (select count(*) from public.supervisor_findings where institution_id = p_institution_id and status = 'open'));
end
$$;

create or replace function private.supervisor_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid;
    cfg jsonb;
    run public.supervisor_runs;
    tz text;
    today date;
    hr integer;
    working boolean;
    n integer := 0;
begin
    if not pg_try_advisory_xact_lock(hashtext('supervisor-tick')) then
        return 0;
    end if;
    for inst in
        select i.id from public.institutions i
        where i.status in ('active', 'trial', 'past_due', 'grace') and private.sup_on(i.id)
    loop
        begin
            cfg := private.supervisor_setting(inst);
            select * into run from public.supervisor_runs where institution_id = inst;
            tz := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
            today := (now() at time zone tz)::date;
            hr := extract(hour from now() at time zone tz)::int;
            working := private.is_working_day(inst, today) and not ((cfg -> 'off_days') @> to_jsonb(extract(dow from today)::int));
            perform private.supervisor_run(inst, run.last_heavy is null or run.last_heavy < now() - interval '55 minutes');
            if working and (cfg ->> 'brief')::boolean and hr >= (cfg ->> 'start_hour')::int and hr < (cfg ->> 'end_hour')::int
               and run.brief_day is distinct from today then
                perform private.supervisor_send_briefs(inst);
                update public.supervisor_runs set brief_day = today where institution_id = inst;
            end if;
            if working and (cfg ->> 'day_end')::boolean and hr >= (cfg ->> 'end_hour')::int and run.day_end_day is distinct from today then
                perform private.supervisor_send_day_end(inst);
                update public.supervisor_runs set day_end_day = today where institution_id = inst;
            end if;
            n := n + 1;
        exception when others then
            raise warning 'supervisor_tick %: %', inst, sqlerrm;
        end;
    end loop;
    return n;
end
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
        or exists (select 1 from public.admission_credits c where c.status = 'pending' and c.due_at <= now()
                   and private.ai_credit_ready(c.institution_id)
                   and (c.queue_kind = 'redo' or (private.ai_credit_plan(c.institution_id) ->> 'budget_ok')::boolean
                        or (private.ai_credit_plan(c.institution_id) ->> 'free')::boolean))
$$;
revoke execute on function private.supervisor_run(uuid, boolean), private.supervisor_tick(), private.ai_has_work()
    from public, anon, authenticated;

drop function if exists private.sup_ai_ready(uuid, text);
drop function if exists private.sup_ai_plan(uuid);
drop function if exists private.sup_ai_cfg(uuid);

drop table if exists public.admission_targets;
drop table if exists public.supervisor_ai_uses;
drop table if exists public.supervisor_asks;
drop table if exists public.supervisor_reports;
drop table if exists public.supervisor_ai_jobs;
drop table if exists public.note_insights;

delete from public.app_settings where key = 'supervisor_playbook';
delete from public.setting_definitions where key = 'supervisor_playbook';
