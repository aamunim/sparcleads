-- D330: a scheduled report's email can carry the report as an Excel and a PDF file (§4.7, the rest of D311). The database
-- puts the table into the email's attachments; the Edge Function email-worker makes the file from it. No bucket is used.

alter table public.report_schedules add column files text[] not null default '{}' check (files <@ array['xlsx', 'pdf']);

-- A column's heading: the measure or what the report is grouped by, in the words of the app.
create function private.report_word(p_institution_id uuid, p_source text, p_key text, p_bn boolean)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select case when p_key like 'field:%' then
            (select coalesce(case when p_bn then nullif(d.label_bn, '') end, d.label_en) from public.custom_field_defs d
             where d.institution_id = p_institution_id and d.entity = split_part(substr(p_key, 7), '.', 1)
               and d.key = split_part(substr(p_key, 7), '.', 2))
        else (select case when p_bn then w.bn else w.en end
              from (values
                ('src.leads', 'Leads', 'লিড'), ('src.admissions', 'Admissions', 'ভর্তি'), ('src.payments', 'Money at admission', 'ভর্তির সময়ের টাকা'),
                ('src.calls', 'Calls', 'কল'), ('src.followups', 'Follow-ups', 'ফলো-আপ'),
                ('stage', 'Stage', 'ধাপ'), ('course', 'Course', 'কোর্স'), ('source', 'Source', 'সোর্স'), ('campaign', 'Campaign', 'ক্যাম্পেইন'),
                ('branch', 'Branch', 'শাখা'), ('department', 'Department', 'বিভাগ'), ('person', 'Person', 'ব্যক্তি'),
                ('detail.calls', 'Call result', 'কলের ফল'), ('detail.payments', 'Payment method', 'পেমেন্টের মাধ্যম'), ('detail.followups', 'Status', 'অবস্থা'),
                ('day', 'Day', 'দিন'), ('week', 'Week', 'সপ্তাহ'), ('month', 'Month', 'মাস'), ('weekday', 'Day of week', 'সপ্তাহের দিন'), ('hour', 'Hour', 'ঘণ্টা'),
                ('count', 'Count', 'সংখ্যা'), ('median_days', 'Median days to admit', 'ভর্তি হতে মাঝামাঝি দিন'),
                ('avg_days', 'Average days to admit', 'ভর্তি হতে গড় দিন'), ('avg_days.followups', 'Average days late', 'গড়ে কত দিন দেরি'),
                ('rate.leads', 'Admitted %', 'ভর্তি %'), ('rate.calls', 'Connected %', 'কানেক্টেড %'), ('rate.followups', 'Done %', 'সম্পন্ন %'),
                ('sum.calls', 'Talk minutes', 'কথার মিনিট'), ('sum.payments', 'Total taka', 'মোট টাকা'),
                ('avg.calls', 'Average minutes', 'গড় মিনিট'), ('avg.payments', 'Average taka', 'গড় টাকা'),
                ('records', 'Records', 'রেকর্ড'), ('total', 'Total', 'মোট'), ('before', 'a year before', 'এক বছর আগে'),
                ('truncated', 'Showing the first 500 rows.', 'প্রথম 500টি সারি দেখানো হচ্ছে।')) w (key, en, bn)
              where w.key in (p_key || '.' || p_source, p_key)
              order by length(w.key) desc limit 1)
    end
$$;

-- The report as a table, the same as the app's own export: groups, measure, records, the year before, and the total last.
create function private.report_table(p_institution_id uuid, p_report text, r jsonb, p_bn boolean)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    with w as (
        select r ->> 'source' as src, r ->> 'measure' as meas, r -> 'group_by' ->> 0 as d1, r -> 'group_by' ->> 1 as d2,
            coalesce((r ->> 'prev_year')::boolean, false) as prev
    )
    select jsonb_build_object(
        'title', p_report,
        'sub', private.report_word(p_institution_id, w.src, 'src.' || w.src, p_bn) || ' · ' || to_char((r ->> 'from')::date, 'DD/MM/YYYY')
            || ' – ' || to_char((r ->> 'to')::date, 'DD/MM/YYYY')
            || case when coalesce((r ->> 'truncated')::boolean, false) then ' · ' || private.report_word(p_institution_id, w.src, 'truncated', p_bn) else '' end,
        'head', case when w.d1 is null then '[]' else jsonb_build_array(private.report_word(p_institution_id, w.src, w.d1, p_bn)) end
            || case when w.d2 is null then '[]' else jsonb_build_array(private.report_word(p_institution_id, w.src, w.d2, p_bn)) end
            || jsonb_build_array(private.report_word(p_institution_id, w.src, w.meas, p_bn), private.report_word(p_institution_id, w.src, 'records', p_bn))
            || case when w.prev then jsonb_build_array(
                private.report_word(p_institution_id, w.src, w.meas, p_bn) || ' · ' || private.report_word(p_institution_id, w.src, 'before', p_bn),
                private.report_word(p_institution_id, w.src, 'records', p_bn) || ' · ' || private.report_word(p_institution_id, w.src, 'before', p_bn))
                else '[]' end,
        'rows', coalesce((select jsonb_agg(
                case when w.d1 is null then '[]' else jsonb_build_array(private.report_key(w.d1, x ->> 'k1', x -> 'l1', p_bn)) end
                || case when w.d2 is null then '[]' else jsonb_build_array(private.report_key(w.d2, x ->> 'k2', x -> 'l2', p_bn)) end
                || jsonb_build_array(x -> 'v', x -> 'n')
                || case when w.prev then jsonb_build_array(x -> 'pv', x -> 'pn') else '[]' end order by o)
            from jsonb_array_elements(r -> 'rows') with ordinality e (x, o)), '[]'),
        'total', case when w.d1 is null then '[]' else jsonb_build_array(private.report_word(p_institution_id, w.src, 'total', p_bn)) end
            || case when w.d2 is null then '[]' else jsonb_build_array('') end
            || jsonb_build_array(r -> 'total' -> 'v', r -> 'total' -> 'n')
            || case when w.prev then jsonb_build_array(r -> 'total' -> 'pv', r -> 'total' -> 'pn') else '[]' end)
    from w
$$;

create function private.report_files(p_institution_id uuid, p_report text, r jsonb, p_bn boolean, p_files text[])
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(jsonb_agg(jsonb_build_object('make', f,
        'name', coalesce(nullif(btrim(left(regexp_replace(p_report, '[[:cntrl:]/\\":*?<>|]+', ' ', 'g'), 80)), ''), 'report') || ' ' || (r ->> 'to') || '.' || f,
        'mime', case f when 'pdf' then 'application/pdf' else 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' end,
        'table', private.report_table(p_institution_id, p_report, r, p_bn)) order by f desc), '[]')
    from unnest(p_files) f
$$;

drop function private.report_email(uuid, uuid, text, jsonb);
create or replace function private.report_email(p_institution_id uuid, p_user_id uuid, p_report text, r jsonb, p_files text[] default '{}')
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
    insert into public.email_messages (institution_id, provider_id, category, to_email, subject, body, attachments, created_by)
    values (p_institution_id, private.email_ready(p_institution_id), 'transactional', v_to, left('📊 ' || p_report, 150),
        private.report_email_body(p_report, r, bn), private.report_files(p_institution_id, p_report, r, bn, p_files), p_user_id);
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
            'weekday', s.weekday, 'month_day', s.month_day, 'by_email', s.by_email, 'files', s.files, 'hour', s.hour, 'active', s.active, 'last_sent_at', s.last_sent_at,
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
    att text[];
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
    -- an app that does not know about files leaves them as they were
    if jsonb_typeof(p -> 'files') = 'array' then
        att := array(select distinct x from jsonb_array_elements_text(p -> 'files') x order by x desc);
        if not att <@ array['xlsx', 'pdf'] then
            raise exception 'A report goes as Excel or PDF.' using errcode = '22023';
        end if;
    end if;
    if not mail then
        att := '{}';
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
        insert into public.report_schedules (institution_id, owner_id, report_id, frequency, weekday, month_day, hour, recipients, by_email, files, active)
        values (inst, auth.uid(), rep, freq, wd, md, hr, who, mail, coalesce(att, '{}'), coalesce((p ->> 'active')::boolean, true))
        returning id into rid;
    else
        update public.report_schedules set report_id = rep, frequency = freq, weekday = wd, month_day = md, hour = hr,
            recipients = who, by_email = mail, files = coalesce(att, files),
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
                perform private.report_email(s.institution_id, who, s.report, res, s.files);
            end if;
        end loop;
    end loop;
end
$$;

create or replace function public.email_worker_done(p_id bigint, p_status integer, p_content text, p_error text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if exists (select 1 from public.email_messages where id = p_id and via_worker) then
        perform private.email_finish(p_id, p_status, p_content, left(p_error, 300), false);
        -- a made file's rows are not needed once the email is over; its name stays
        update public.email_messages set attachments = (select jsonb_agg(f - 'table') from jsonb_array_elements(attachments) f)
        where id = p_id and status not in ('queued', 'sending') and jsonb_path_exists(attachments, '$[*].table');
    end if;
end
$$;

revoke all on function private.report_word(uuid, text, text, boolean), private.report_table(uuid, text, jsonb, boolean),
    private.report_files(uuid, text, jsonb, boolean, text[]), private.report_email(uuid, uuid, text, jsonb, text[]) from public, anon, authenticated;
