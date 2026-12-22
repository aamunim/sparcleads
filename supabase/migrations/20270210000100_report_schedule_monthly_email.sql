-- D311: scheduled reports, the rest (§4.7): once a month (a day the month does not have means its last day), and a
-- copy by email. The email holds the total and up to 50 rows as text, worked out as that person like the notice; it goes
-- only to the confirmed address of someone who also got the notice, so muting "Scheduled reports" stops both.

alter table public.report_schedules add column month_day smallint check (month_day between 1 and 31);
alter table public.report_schedules add column by_email boolean not null default false;
alter table public.report_schedules drop constraint report_schedules_frequency_check;
alter table public.report_schedules add constraint report_schedules_frequency_check
    check (frequency in ('daily', 'weekly', 'monthly'));
alter table public.report_schedules add constraint report_schedules_month_day_ok
    check ((frequency = 'monthly') = (month_day is not null));

-- Is email on, with an account in use?
create or replace function private.report_email_ready(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((private.email_cfg(p_institution_id) ->> 'enabled')::boolean, false)
        and private.email_ready(p_institution_id) is not null
$$;

-- How a group reads in a message: list names in the person's language, weekdays and hours in words.
create or replace function private.report_key(p_dim text, p_key text, p_label jsonb, p_bn boolean)
returns text
language sql
immutable
set search_path = ''
as $$
    select case
        when p_key is null then '—'
        when p_dim = 'weekday' then coalesce((case when p_bn
            then array['সোমবার', 'মঙ্গলবার', 'বুধবার', 'বৃহস্পতিবার', 'শুক্রবার', 'শনিবার', 'রবিবার']
            else array['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'] end)[p_key::int], p_key)
        when p_dim = 'hour' then p_key || ':00'
        else coalesce(case when p_bn then nullif(p_label ->> 'name_bn', '') end, p_label ->> 'name', p_key)
    end
$$;

create or replace function private.report_value(p_value text, p_measure text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case when p_value is null then '—' when p_measure = 'rate' then p_value || '%' else p_value end
$$;

create or replace function private.report_notice_body(r jsonb, p_bn boolean)
returns text
language sql
immutable
set search_path = ''
as $$
    select concat_ws(' · ',
        case when p_bn then 'মোট ' else 'Total ' end || private.report_value(coalesce(r -> 'total' ->> 'v', r -> 'total' ->> 'n', '0'), r ->> 'measure'),
        nullif((select string_agg(private.report_key(r -> 'group_by' ->> 0, x ->> 'k1', x -> 'l1', p_bn)
                || ' ' || private.report_value(x ->> 'v', r ->> 'measure'), ', ' order by o)
            from jsonb_array_elements(r -> 'rows') with ordinality e(x, o) where o <= 3), ''))
$$;

-- The email's text: what and when, the total, then up to 50 rows.
create or replace function private.report_email_body(p_report text, r jsonb, p_bn boolean)
returns text
language sql
immutable
set search_path = ''
as $$
    select left(concat_ws(E'\n',
        p_report,
        to_char((r ->> 'from')::date, 'DD/MM/YYYY') || case when r ->> 'from' <> r ->> 'to'
            then ' – ' || to_char((r ->> 'to')::date, 'DD/MM/YYYY') else '' end,
        '',
        case when p_bn then 'মোট: ' else 'Total: ' end
            || private.report_value(coalesce(r -> 'total' ->> 'v', r -> 'total' ->> 'n', '0'), r ->> 'measure'),
        '',
        (select string_agg(concat_ws(' · ', left(private.report_key(r -> 'group_by' ->> 0, x ->> 'k1', x -> 'l1', p_bn), 120),
                case when r -> 'group_by' ->> 1 is not null
                    then left(private.report_key(r -> 'group_by' ->> 1, x ->> 'k2', x -> 'l2', p_bn), 120) end)
                || ': ' || private.report_value(x ->> 'v', r ->> 'measure'), E'\n' order by o)
            from jsonb_array_elements(r -> 'rows') with ordinality e(x, o) where o <= 50),
        case when jsonb_array_length(r -> 'rows') > 50 then
            case when p_bn then 'বাকি সারিগুলো অ্যাপে আছে।' else 'The other rows are in the app.' end end,
        '',
        case when p_bn then 'অ্যাপের "নির্ধারিত রিপোর্ট" নোটিশ বন্ধ করলে এই ইমেইলও আর আসবে না।'
            else 'To stop these emails, turn off "Scheduled reports" notices in the app.' end), 20000)
$$;

create or replace function private.report_email(p_institution_id uuid, p_user_id uuid, p_report text, r jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    bn boolean := private.person_language(p_institution_id, p_user_id) = 'bn';
    v_to text;
begin
    select private.email_norm(u.email) into v_to from auth.users u where u.id = p_user_id and u.email_confirmed_at is not null;
    if v_to is null or exists (select 1 from public.email_suppressions x where x.institution_id = p_institution_id
                               and x.email = v_to and (x.until is null or x.until > now())) then
        return;
    end if;
    -- the cron email-tick sends it
    insert into public.email_messages (institution_id, provider_id, category, to_email, subject, body, created_by)
    values (p_institution_id, private.email_ready(p_institution_id), 'transactional', v_to, left('📊 ' || p_report, 150),
        private.report_email_body(p_report, r, bn), p_user_id);
end
$$;

create or replace function public.report_schedules_list(p_report_id uuid default null)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
    select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'report_id', s.report_id, 'report', r.name, 'frequency', s.frequency,
            'weekday', s.weekday, 'month_day', s.month_day, 'by_email', s.by_email, 'hour', s.hour, 'active', s.active, 'last_sent_at', s.last_sent_at,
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
    md smallint;
    mail boolean := coalesce((p ->> 'by_email')::boolean, false);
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
        md := (p ->> 'month_day')::smallint;
        hr := (p ->> 'hour')::smallint;
    exception when others then
        raise exception 'Choose a report, a day and an hour.' using errcode = '22023';
    end;
    if not exists (select 1 from public.saved_reports r where r.id = rep and r.institution_id = inst and r.kind = 'builder'
                   and (r.owner_id = auth.uid() or r.shared)) then
        raise exception 'Save the report first.' using errcode = '22023';
    end if;
    if freq is null or freq not in ('daily', 'weekly', 'monthly') or hr is null or hr not between 0 and 23
       or (freq = 'weekly' and (wd is null or wd not between 0 and 6))
       or (freq = 'monthly' and (md is null or md not between 1 and 31)) then
        raise exception 'Choose daily, a weekday or a day of the month, and an hour.' using errcode = '22023';
    end if;
    if freq <> 'weekly' then
        wd := null;
    end if;
    if freq <> 'monthly' then
        md := null;
    end if;
    if mail and not private.report_email_ready(inst) then
        raise exception 'Email is off for this institution. An admin sets it in Settings → Email.' using errcode = '22023';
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
        insert into public.report_schedules (institution_id, owner_id, report_id, frequency, weekday, month_day, hour, recipients, by_email, active)
        values (inst, auth.uid(), rep, freq, wd, md, hr, who, mail, coalesce((p ->> 'active')::boolean, true))
        returning id into rid;
    else
        update public.report_schedules set report_id = rep, frequency = freq, weekday = wd, month_day = md, hour = hr,
            recipients = who, by_email = mail,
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
    nid uuid;
    mail boolean;
begin
    for s in select x.*, r.name as report, r.config from public.report_schedules x join public.saved_reports r on r.id = x.report_id
             join public.institutions i on i.id = x.institution_id
             where x.active and i.status not in ('suspended', 'deleted', 'pending_deletion') loop
        tz := private.inst_tz(s.institution_id);
        d := (now() at time zone tz)::date;
        continue when extract(hour from now() at time zone tz)::int <> s.hour;
        continue when s.frequency = 'weekly' and extract(dow from d)::int <> s.weekday;
        -- a day the month does not have means its last day
        continue when s.frequency = 'monthly' and extract(day from d)::int
            <> least(s.month_day, extract(day from date_trunc('month', d) + interval '1 month' - interval '1 day')::int);
        continue when s.last_key is not distinct from d::text;
        update public.report_schedules set last_key = d::text, last_sent_at = now() where id = s.id;
        cfg := s.config;
        pr := private.report_period(cfg ->> 'period', d);
        req := jsonb_build_object('source', cfg -> 'source', 'measure', cfg -> 'measure', 'group_by', coalesce(cfg -> 'group_by', '[]'),
            'filters', coalesce(cfg -> 'filters', '{}'), 'prev_year', coalesce(cfg -> 'prev_year', 'false'),
            'from', lower(pr), 'to', upper(pr) - 1);
        mail := s.by_email and private.report_email_ready(s.institution_id);
        foreach who in array s.recipients loop
            res := private.report_run_as(s.institution_id, who, req);
            continue when res is null;
            nid := private.notify_i18n(s.institution_id, who, 'report',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '📊 ' || s.report, 'body', private.report_notice_body(res, false)),
                    'bn', jsonb_build_object('title', '📊 ' || s.report, 'body', private.report_notice_body(res, true))),
                jsonb_build_object('route', '/builder', 'report_id', s.report_id),
                'report:' || s.id || ':' || d);
            -- no notice (left the institution, or muted these) means no email either
            if mail and nid is not null then
                perform private.report_email(s.institution_id, who, s.report, res);
            end if;
        end loop;
    end loop;
end
$$;

revoke all on function private.report_email_ready(uuid), private.report_key(text, text, jsonb, boolean),
    private.report_value(text, text), private.report_email_body(text, jsonb, boolean),
    private.report_email(uuid, uuid, text, jsonb) from public, anon, authenticated;
