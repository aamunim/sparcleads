-- 4-G6: scheduled delivery of saved Report Builder reports (§4.7 "daily / weekly by push ... e.g. the owner's 9 pm
-- summary"). A schedule names a saved builder report, daily or one weekday, an hour in the institution's time, and
-- the people to get it. At that hour each person gets a notice (inbox + push) with the total and the top rows,
-- worked out **as that person** — so nobody sees leads or money they could not see in the app — and a tap opens the
-- report. Email and WhatsApp delivery to staff are not built yet. D197.

insert into public.notification_kinds (key, group_key, switchable, sort, title_en, title_bn) values
    ('report', 'system', true, 185, 'Scheduled reports', 'নির্ধারিত রিপোর্ট');

create table public.report_schedules (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    owner_id uuid not null references auth.users (id) on delete cascade,
    report_id uuid not null references public.saved_reports (id) on delete cascade,
    frequency text not null check (frequency in ('daily', 'weekly')),
    weekday smallint check (weekday between 0 and 6),
    hour smallint not null check (hour between 0 and 23),
    recipients uuid[] not null check (cardinality(recipients) between 1 and 50),
    active boolean not null default true,
    last_key text,
    last_sent_at timestamptz,
    created_at timestamptz not null default now(),
    constraint report_schedules_weekday_ok check ((frequency = 'weekly') = (weekday is not null))
);
create index report_schedules_idx on public.report_schedules (institution_id, owner_id);
create index report_schedules_report_idx on public.report_schedules (report_id);
alter table public.report_schedules enable row level security;
create policy report_schedules_select on public.report_schedules for select to authenticated
    using (institution_id = (select public.current_institution_id())
           and (owner_id = (select auth.uid()) or (select public.has_permission('settings.manage'))));
revoke all on public.report_schedules from anon, authenticated;
grant select on public.report_schedules to authenticated;

-- The schedules of one saved report (or all I can see), with names.
create or replace function public.report_schedules_list(p_report_id uuid default null)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
    select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'report_id', s.report_id, 'report', r.name, 'frequency', s.frequency,
            'weekday', s.weekday, 'hour', s.hour, 'active', s.active, 'last_sent_at', s.last_sent_at,
            'mine', s.owner_id = auth.uid(),
            'recipients', (select coalesce(jsonb_agg(jsonb_build_object('user_id', u, 'name', coalesce(p.full_name, '—')) order by p.full_name), '[]')
                from unnest(s.recipients) u left join public.profiles p on p.id = u))
        order by r.name, s.hour), '[]')
    from public.report_schedules s join public.saved_reports r on r.id = s.report_id
    where p_report_id is null or s.report_id = p_report_id
$$;

-- p: {report_id, frequency, weekday, hour, recipients: [user ids], active}
create or replace function public.report_schedule_save(p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    rep uuid;
    freq text := p ->> 'frequency';
    wd smallint;
    hr smallint;
    who uuid[];
    rid uuid;
begin
    if inst is null or not public.is_active_member() or not public.can_see_reports() then
        raise exception 'Reports are not open to you. Ask an admin (Settings → Reports).' using errcode = '42501';
    end if;
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    begin
        rep := (p ->> 'report_id')::uuid;
        wd := (p ->> 'weekday')::smallint;
        hr := (p ->> 'hour')::smallint;
    exception when others then
        raise exception 'Choose a report, a day and an hour.' using errcode = '22023';
    end;
    if not exists (select 1 from public.saved_reports r where r.id = rep and r.institution_id = inst and r.kind = 'builder'
                   and (r.owner_id = auth.uid() or r.shared)) then
        raise exception 'Save the report first.' using errcode = '22023';
    end if;
    if freq not in ('daily', 'weekly') or hr is null or hr not between 0 and 23
       or (freq = 'weekly' and (wd is null or wd not between 0 and 6)) then
        raise exception 'Choose daily or a weekday, and an hour.' using errcode = '22023';
    end if;
    if freq = 'daily' then
        wd := null;
    end if;
    -- only active members of this institution; nobody else's name is kept
    select array_agg(distinct m.user_id) into who from public.memberships m
    where m.institution_id = inst and m.status = 'active'
      and m.user_id::text in (select jsonb_array_elements_text(case when jsonb_typeof(p -> 'recipients') = 'array'
          then p -> 'recipients' else '[]' end));
    if who is null then
        raise exception 'Choose who gets it.' using errcode = '22023';
    end if;
    if cardinality(who) > 50 then
        raise exception 'Up to 50 people.' using errcode = '22023';
    end if;
    if who <> array[auth.uid()] and not (public.has_permission('settings.manage') or public.has_permission('reports.share')) then
        raise exception 'You may send reports only to yourself.' using errcode = '42501';
    end if;
    if p_id is null then
        if (select count(*) from public.report_schedules where institution_id = inst and owner_id = auth.uid()) >= 20 then
            raise exception 'Up to 20 schedules each.' using errcode = '22023';
        end if;
        insert into public.report_schedules (institution_id, owner_id, report_id, frequency, weekday, hour, recipients, active)
        values (inst, auth.uid(), rep, freq, wd, hr, who, coalesce((p ->> 'active')::boolean, true))
        returning id into rid;
    else
        update public.report_schedules set report_id = rep, frequency = freq, weekday = wd, hour = hr, recipients = who,
            active = coalesce((p ->> 'active')::boolean, true)
        where id = p_id and institution_id = inst and owner_id = auth.uid()
        returning id into rid;
        if rid is null then
            raise exception 'Only the person who made a schedule can change it.' using errcode = '42501';
        end if;
    end if;
    return rid;
end
$$;

create or replace function public.report_schedule_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    delete from public.report_schedules
    where id = p_id and institution_id = public.current_institution_id()
      and (owner_id = auth.uid() or public.has_permission('settings.manage'));
    if not found then
        raise exception 'Only the person who made a schedule can delete it.' using errcode = '42501';
    end if;
end
$$;

-- The dates of a period key as the app has them (weeks start on Saturday), for the day [d].
create or replace function private.report_period(p_key text, d date)
returns daterange
language sql
immutable
set search_path = ''
as $$
    select case p_key
        when 'today' then daterange(d, d, '[]')
        when 'yesterday' then daterange(d - 1, d - 1, '[]')
        when 'week' then daterange(d - ((extract(dow from d)::int + 1) % 7), d, '[]')
        when 'lastmonth' then daterange(date_trunc('month', d - interval '1 month')::date, date_trunc('month', d)::date - 1, '[]')
        when '30' then daterange(d - 29, d, '[]')
        when 'year' then daterange(date_trunc('year', d)::date, d, '[]')
        else daterange(date_trunc('month', d)::date, d, '[]')
    end
$$;

-- Runs the builder as [p_user] in [p_inst] (their own rights and visibility), or null when they may not.
create or replace function private.report_run_as(p_inst uuid, p_user uuid, p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    sid uuid := gen_random_uuid();
    old text := current_setting('request.jwt.claims', true);
    res jsonb;
begin
    insert into public.session_context (session_id, user_id, institution_id) values (sid, p_user, p_inst);
    perform set_config('request.jwt.claims',
        jsonb_build_object('sub', p_user, 'session_id', sid, 'role', 'authenticated')::text, true);
    begin
        res := public.builder_report(p);
    exception when others then
        res := null;
    end;
    perform set_config('request.jwt.claims', coalesce(old, ''), true);
    delete from public.session_context where session_id = sid;
    return res;
end
$$;

-- The notice text: the total and the top three rows.
create or replace function private.report_notice_body(r jsonb, p_bn boolean)
returns text
language sql
immutable
set search_path = ''
as $$
    select concat_ws(' · ',
        case when p_bn then 'মোট ' else 'Total ' end || coalesce(r -> 'total' ->> 'v', r -> 'total' ->> 'n', '0'),
        nullif((select string_agg(coalesce(case when p_bn then nullif(x -> 'l1' ->> 'name_bn', '') end, x -> 'l1' ->> 'name', x ->> 'k1', '—')
                || ' ' || coalesce(x ->> 'v', '—'), ', ' order by o)
            from jsonb_array_elements(r -> 'rows') with ordinality e(x, o) where o <= 3), ''))
$$;

-- Hourly: sends each schedule that is due now (its hour, and its weekday when weekly), once per local day.
create or replace function private.report_schedule_tick()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    s record;
    tz text;
    d date;
    cfg jsonb;
    pr daterange;
    req jsonb;
    who uuid;
    res jsonb;
begin
    for s in select x.*, r.name as report, r.config from public.report_schedules x join public.saved_reports r on r.id = x.report_id
             join public.institutions i on i.id = x.institution_id
             where x.active and i.status not in ('suspended', 'deleted', 'pending_deletion') loop
        tz := private.inst_tz(s.institution_id);
        d := (now() at time zone tz)::date;
        continue when extract(hour from now() at time zone tz)::int <> s.hour;
        continue when s.frequency = 'weekly' and extract(dow from d)::int <> s.weekday;
        continue when s.last_key is not distinct from d::text;
        update public.report_schedules set last_key = d::text, last_sent_at = now() where id = s.id;
        cfg := s.config;
        pr := private.report_period(cfg ->> 'period', d);
        req := jsonb_build_object('source', cfg -> 'source', 'measure', cfg -> 'measure', 'group_by', coalesce(cfg -> 'group_by', '[]'),
            'filters', coalesce(cfg -> 'filters', '{}'), 'prev_year', coalesce(cfg -> 'prev_year', 'false'),
            'from', lower(pr), 'to', upper(pr) - 1);
        foreach who in array s.recipients loop
            res := private.report_run_as(s.institution_id, who, req);
            continue when res is null;
            perform private.notify_i18n(s.institution_id, who, 'report',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '📊 ' || s.report, 'body', private.report_notice_body(res, false)),
                    'bn', jsonb_build_object('title', '📊 ' || s.report, 'body', private.report_notice_body(res, true))),
                jsonb_build_object('route', '/builder', 'report_id', s.report_id),
                'report:' || s.id || ':' || d);
        end loop;
    end loop;
end
$$;

do $$
begin
    if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
        create extension if not exists pg_cron;
        perform cron.schedule('report-schedules', '7 * * * *', 'select private.report_schedule_tick()');
    end if;
end
$$;

revoke all on function private.report_period(text, date), private.report_run_as(uuid, uuid, jsonb),
    private.report_notice_body(jsonb, boolean), private.report_schedule_tick() from public, anon, authenticated;
revoke all on function public.report_schedules_list(uuid), public.report_schedule_save(uuid, jsonb),
    public.report_schedule_delete(uuid) from public, anon;
grant execute on function public.report_schedules_list(uuid), public.report_schedule_save(uuid, jsonb),
    public.report_schedule_delete(uuid) to authenticated;
