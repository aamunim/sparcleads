-- D332: "What should we SMS today?" (§5.2 8.6, plan mode). The server sorts the asker's own leads into groups; the AI gets
-- each group's name, size and top courses, never a person, a number or an id, and writes one SMS for up to six of them.

alter table public.sms_ai_jobs add column plan jsonb not null default '[]';

-- The groups, one row per lead and group. A lead may be in more than one.
create function private.sms_ai_group_rows(p_institution_id uuid, p_skip integer)
returns table (key text, lead_id uuid, skipped boolean, course_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
    with t as (select z as tz, (now() at time zone z)::date as today from private.inst_tz(p_institution_id) z),
    b as materialized (
        select l.id, l.admitted_at, l.cancelled_at, l.lost_at, l.created_at, l.last_contacted_at, l.rating,
            (l.next_follow_up_at at time zone t.tz)::date as next_day, t.today, t.tz,
            coalesce(l.admitted_course_id, l.pipeline_course_id, l.course_ids[1]) as course_id,
            coalesce(st.kind, 'open') as kind, coalesce(st.kind, 'open') = 'open' and l.closed_at is null as active,
            l.admitted_at is not null and l.cancelled_at is null as admitted,
            p_skip > 0 and exists (select 1 from public.sms_messages m where m.lead_id = l.id and m.status in ('queued', 'sending', 'sent')
                and m.created_at > now() - make_interval(days => p_skip)) as skipped
        from public.leads l cross join t
        left join public.pipeline_stages st on st.id = l.stage_id
        where l.institution_id = p_institution_id and l.deleted_at is null and l.merged_into is null
          and coalesce(public.bd_mobile(l.phone), public.bd_mobile(l.alt_phone)) is not null
          and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
    )
    select g.key, b.id, b.skipped, b.course_id
    from b cross join lateral (values
        ('call_today', b.active and b.next_day = b.today),
        ('call_late', b.active and b.next_day < b.today),
        ('new_not_called', b.active and b.created_at > now() - interval '3 days' and b.last_contacted_at is null),
        ('quiet_14', b.active and coalesce(b.last_contacted_at, b.created_at) < now() - interval '14 days'),
        ('visit_soon', b.active and exists (select 1 from public.lead_visits v where v.lead_id = b.id and v.status = 'planned'
            and v.planned_at > now() and (v.planned_at at time zone b.tz)::date <= b.today + 1)),
        ('hot', b.active and (b.rating = 'hot' or (public.ai_chance_can_view() and exists (select 1 from public.lead_chances c
            where c.lead_id = b.id and c.level = 'hot')))),
        ('papers_missing', b.admitted and private.papers_missing(b.id) > 0),
        ('new_students', b.admitted and b.admitted_at > now() - interval '7 days'),
        ('not_now_1_6m', b.kind = 'lost' and b.lost_at < now() - interval '1 month' and b.lost_at > now() - interval '6 months')
    ) as g(key, yes)
    where g.yes
$$;

-- p: question (any / more_admissions / admitted), language (bn / en), skip (true = leave out who got an SMS in 3 days).
create function public.sms_ai_plan_ask(p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    days integer := case when coalesce((p ->> 'skip')::boolean, true) then 3 else 0 end;
    question text := case when p ->> 'question' in ('more_admissions', 'admitted') then p ->> 'question' else 'any' end;
    found_groups jsonb;
    jid uuid;
begin
    if not public.sms_can_send() then
        raise exception 'SMS is off, or you are not allowed to send SMS.' using errcode = '42501';
    end if;
    if jsonb_array_length(private.sms_ai_providers(inst)) = 0 then
        raise exception 'No AI is on. An admin can switch one on in Settings → AI.' using errcode = '22023';
    end if;
    if (select count(*) from public.sms_ai_jobs where institution_id = inst and user_id = auth.uid()
        and created_at > now() - interval '1 day') >= 40 then
        raise exception 'That is all the AI drafts for today.' using errcode = '54000';
    end if;
    with r as materialized (select * from private.sms_ai_group_rows(inst, days)),
    d(key, grp, about, n) as (values
        ('visit_soon', 'active', 'a visit to the campus is planned today or tomorrow', 1),
        ('call_today', 'active', 'a counsellor plans to call them today', 2),
        ('hot', 'active', 'very likely to be admitted', 3),
        ('new_not_called', 'active', 'asked in the last 3 days, nobody has called yet', 4),
        ('call_late', 'active', 'the planned call to them is late', 5),
        ('quiet_14', 'active', 'no contact for 14 days or more', 6),
        ('new_students', 'admitted', 'admitted in the last 7 days', 7),
        ('papers_missing', 'admitted', 'admitted, some papers are still missing', 8),
        ('not_now_1_6m', 'not_now', 'said no 1 to 6 months ago', 9))
    select coalesce(jsonb_agg(jsonb_build_object('key', d.key, 'group', d.grp, 'about', d.about, 'count', c.n, 'skipped', c.skipped,
        'courses', c.courses) order by d.n), '[]') into found_groups
    from d cross join lateral (
        select count(*) filter (where not r.skipped) as n, count(*) filter (where r.skipped) as skipped,
            (select coalesce(jsonb_agg(x.name order by x.n desc), '[]') from (
                select co.name, count(*) as n from r r2 join public.courses co on co.id = r2.course_id
                where r2.key = d.key and not r2.skipped group by co.name order by 2 desc limit 3) x) as courses
        from r where r.key = d.key) c
    where c.n > 0 and case question when 'admitted' then d.grp = 'admitted' when 'more_admissions' then d.grp <> 'admitted' else true end;
    if jsonb_array_length(found_groups) = 0 then
        raise exception 'No group of leads needs an SMS today.' using errcode = '22023';
    end if;
    insert into public.sms_ai_jobs (institution_id, user_id, ask) values (inst, auth.uid(), jsonb_build_object('mode', 'plan',
        'question', question, 'language', case when p ->> 'language' = 'en' then 'en' else 'bn' end, 'groups', found_groups))
    returning id into jid;
    perform private.ai_kick(true);
    return jid;
end
$$;

-- "Use for N leads": who is in the group now.
create function public.sms_ai_group_ids(p_key text, p_skip boolean default true)
returns uuid[]
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    ids uuid[];
begin
    if not public.sms_can_send() then
        raise exception 'SMS is off, or you are not allowed to send SMS.' using errcode = '42501';
    end if;
    ids := array(select r.lead_id from private.sms_ai_group_rows(inst, case when coalesce(p_skip, true) then 3 else 0 end) r
        where r.key = p_key and not r.skipped limit coalesce((private.sms_cfg(inst) ->> 'max_per_send')::int, 5000));
    if cardinality(ids) = 0 then
        raise exception 'Nobody is left in this group now.' using errcode = 'P0002';
    end if;
    return ids;
end
$$;

-- The worker's answer: only groups that were asked about, each once, at most six.
create function public.sms_ai_plan_save(p_id uuid, p_plan jsonb, p_error text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    ok jsonb;
begin
    select coalesce(jsonb_agg(jsonb_build_object('key', key, 'why', why, 'message', message) order by n), '[]') into ok from (
        select * from (
            select distinct on (x ->> 'key') x ->> 'key' as key, left(btrim(coalesce(x ->> 'why', '')), 300) as why,
                left(btrim(x ->> 'message'), 1000) as message, n
            from jsonb_array_elements(case when jsonb_typeof(p_plan) = 'array' then p_plan else '[]' end) with ordinality t(x, n)
            join public.sms_ai_jobs j on j.id = p_id
            where btrim(coalesce(x ->> 'message', '')) <> ''
              and exists (select 1 from jsonb_array_elements(j.ask -> 'groups') g where g ->> 'key' = x ->> 'key')
            order by x ->> 'key', n) u
        order by n limit 6) v;
    update public.sms_ai_jobs set plan = ok, status = case when jsonb_array_length(ok) > 0 then 'done' else 'failed' end,
        error = left(p_error, 500), done_at = now()
    where id = p_id and status = 'working' and ask ->> 'mode' = 'plan';
end
$$;

create or replace function public.sms_ai_result(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    j public.sms_ai_jobs;
begin
    select * into j from public.sms_ai_jobs where id = p_id and user_id = auth.uid() and institution_id = public.current_institution_id();
    if j.id is null then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object('status', case when j.status in ('pending', 'working') and j.created_at < now() - interval '5 minutes'
        then 'failed' else j.status end, 'drafts', j.drafts,
        'suggestions', (select coalesce(jsonb_agg(s || jsonb_build_object('group', g -> 'group', 'count', g -> 'count') order by n), '[]')
            from jsonb_array_elements(j.plan) with ordinality t(s, n)
            join jsonb_array_elements(j.ask -> 'groups') g on g ->> 'key' = s ->> 'key'),
        'others', (select coalesce(jsonb_agg(g - 'about' - 'courses'), '[]') from jsonb_array_elements(j.ask -> 'groups') g
            where not exists (select 1 from jsonb_array_elements(j.plan) s where s ->> 'key' = g ->> 'key')));
end
$$;

revoke all on function private.sms_ai_group_rows(uuid, integer) from public, anon, authenticated;
revoke all on function public.sms_ai_plan_ask(jsonb), public.sms_ai_group_ids(text, boolean) from public, anon;
grant execute on function public.sms_ai_plan_ask(jsonb), public.sms_ai_group_ids(text, boolean) to authenticated;
revoke all on function public.sms_ai_plan_save(uuid, jsonb, text) from public, anon, authenticated;
grant execute on function public.sms_ai_plan_save(uuid, jsonb, text) to service_role;
