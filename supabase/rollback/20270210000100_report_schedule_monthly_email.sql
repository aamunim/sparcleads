-- Rollback of 20270210000100_report_schedule_monthly_email. Monthly schedules are deleted: the older app cannot show them.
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

drop function private.report_email(uuid, uuid, text, jsonb);
drop function private.report_email_body(text, jsonb, boolean);
drop function private.report_value(text, text);
drop function private.report_key(text, text, jsonb, boolean);
drop function private.report_email_ready(uuid);

delete from public.report_schedules where frequency = 'monthly';
alter table public.report_schedules drop constraint report_schedules_month_day_ok;
alter table public.report_schedules drop constraint report_schedules_frequency_check;
alter table public.report_schedules add constraint report_schedules_frequency_check check (frequency in ('daily', 'weekly'));
alter table public.report_schedules drop column by_email;
alter table public.report_schedules drop column month_day;
