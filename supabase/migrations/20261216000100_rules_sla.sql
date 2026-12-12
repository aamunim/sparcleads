-- Settings → Rules, first part (D231): the scoring screen (points, a preview of the bands before saving)
-- and Reminders & SLA (speed to lead counted in working hours if asked, days without contact per stage
-- with a morning notice to the owner). Quiet hours keep their setting (§1.15).

-- ---------------------------------------------------------------------------
-- Scoring (§2.34): the same points, worked out with any config for the preview
-- ---------------------------------------------------------------------------

-- {score, reasons: [{key, points}]} for a lead row and a lead_score config; null when the score is off.
create or replace function private.lead_score_calc(l public.leads, cfg jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    rules jsonb := coalesce(cfg -> 'rules', '{}');
    st public.pipeline_stages;
    score integer := coalesce((cfg ->> 'base')::integer, 30);
    reasons jsonb := '[]';
    last_out text[];
    last_call text;
    quiet_since timestamptz := coalesce(l.last_contacted_at, l.created_at);
    signs text[] := '{}';
    s text;
    pts integer;
begin
    if not coalesce((cfg ->> 'enabled')::boolean, true) then
        return null;
    end if;
    select * into st from public.pipeline_stages where id = l.stage_id;
    if st.kind = 'won' then
        return jsonb_build_object('score', 100, 'reasons', jsonb_build_array(jsonb_build_object('key', 'admitted', 'points', 0)));
    end if;
    if l.deleted_at is not null or st.kind in ('lost', 'cancelled') then
        return jsonb_build_object('score', 0, 'reasons', jsonb_build_array(jsonb_build_object('key', 'closed', 'points', 0)));
    end if;
    if l.id is not null then
        select array_agg(c.outcome order by c.called_at desc) into last_out
        from (select outcome, called_at from public.call_logs
              where lead_id = l.id and deleted_at is null and direction = 'outgoing' and channel = 'phone'
              order by called_at desc limit 3) c;
        select outcome into last_call from public.call_logs
        where lead_id = l.id and deleted_at is null and outcome <> 'message' order by called_at desc limit 1;
        if exists (select 1 from public.lead_visits where lead_id = l.id and status = 'visited') then
            signs := signs || 'visited'::text;
        end if;
    end if;
    if l.visit_status = 'planned' then signs := signs || 'visit_planned'::text; end if;
    if last_call = 'connected' then signs := signs || 'answered'::text; end if;
    if coalesce(st.counts_as_interested, false) then signs := signs || 'interested_stage'::text; end if;
    if coalesce(st.counts_as_ready, false) then signs := signs || 'ready_stage'::text; end if;
    if exists (select 1 from public.lead_sources where id = l.source_id and is_referral) then signs := signs || 'referral'::text; end if;
    if l.rating = 'hot' then signs := signs || 'hot'::text; end if;
    if l.rating = 'cold' then signs := signs || 'cold'::text; end if;
    if quiet_since < now() - interval '7 days' then signs := signs || 'silent_7'::text; end if;
    if quiet_since < now() - interval '30 days' then signs := signs || 'silent_30'::text; end if;
    if cardinality(coalesce(last_out, '{}')) = 3 and not 'connected' = any (last_out) then signs := signs || 'missed_3'::text; end if;
    if last_call = 'wrong_number' then signs := signs || 'wrong_number'::text; end if;
    foreach s in array signs loop
        pts := coalesce((rules ->> s)::integer, 0);
        continue when pts = 0;
        score := score + pts;
        reasons := reasons || jsonb_build_array(jsonb_build_object('key', s, 'points', pts));
    end loop;
    return jsonb_build_object('score', greatest(0, least(100, score)), 'reasons', reasons);
end
$$;

create or replace function private.lead_score_of(l public.leads)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select private.lead_score_calc(l, private.setting(l.institution_id, 'lead_score'))
$$;

-- Bands of the chance chip: likely 70+, maybe 40–69, unlikely below 40 (§2.17).
create or replace function private.score_bands(p_scores integer[])
returns jsonb
language sql
immutable
set search_path = ''
as $$
    select jsonb_build_object(
        'likely', count(*) filter (where s >= 70),
        'maybe', count(*) filter (where s >= 40 and s < 70),
        'unlikely', count(*) filter (where s < 40),
        'open', count(*))
    from unnest(p_scores) s
$$;

-- The open leads the bands count: not deleted, not merged, in an open stage (at most 20,000, newest first).
create or replace function private.score_open_leads(p_institution_id uuid)
returns setof public.leads
language sql
stable
security definer
set search_path = ''
as $$
    select l.* from public.leads l join public.pipeline_stages s on s.id = l.stage_id and s.kind = 'open'
    where l.institution_id = p_institution_id and l.deleted_at is null and l.merged_into is null
    order by l.created_at desc limit 20000
$$;

-- Settings → Scoring: the points (defaults filled in), the version and today's bands.
create or replace function public.score_settings()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() or not public.has_permission('settings.manage') then
        raise exception 'Only admins can do this.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'config', (select d.default_value || coalesce(s.value, '{}') from public.setting_definitions d
                   left join public.app_settings s on s.institution_id = inst and s.key = d.key where d.key = 'lead_score'),
        'defaults', (select default_value from public.setting_definitions where key = 'lead_score'),
        'version', coalesce((select version from public.app_settings where institution_id = inst and key = 'lead_score'), 0),
        'bands', (select private.score_bands(array_agg(l.score)) from private.score_open_leads(inst) l where l.score is not null));
end
$$;

-- What the bands would be with these points (nothing is saved).
create or replace function public.score_preview(p_config jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    sch jsonb := (select schema from public.setting_definitions where key = 'lead_score');
begin
    if inst is null or not public.is_active_member() or not public.has_permission('settings.manage') then
        raise exception 'Only admins can do this.' using errcode = '42501';
    end if;
    if p_config is null or jsonb_typeof(p_config) <> 'object' or not extensions.jsonb_matches_schema(sch::json, p_config) then
        raise exception 'Check the points: each one is between -100 and 100.' using errcode = '22023';
    end if;
    if not coalesce((p_config ->> 'enabled')::boolean, true) then
        return jsonb_build_object('likely', 0, 'maybe', 0, 'unlikely', 0, 'open', 0, 'off', true);
    end if;
    return (select private.score_bands(array_agg((private.lead_score_calc(l, p_config) ->> 'score')::integer))
            from private.score_open_leads(inst) l) || jsonb_build_object('off', false);
end
$$;

-- ---------------------------------------------------------------------------
-- Speed to lead in working hours (§2.35)
-- ---------------------------------------------------------------------------

update public.setting_definitions
set schema = '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"},
        "minutes": {"type": "integer", "minimum": 5, "maximum": 240},
        "team_lead_hours": {"type": ["integer", "null"], "minimum": 1, "maximum": 72},
        "admin_hours": {"type": ["integer", "null"], "minimum": 1, "maximum": 168},
        "working_hours_only": {"type": "boolean"}}}',
    default_value = default_value || '{"working_hours_only": false}',
    description = 'Speed to lead: remind the owner, then the Team Lead, then admins about new leads with no call; '
        || 'optionally counting office hours only (§2.15.3, §2.35).'
where key = 'speed_to_lead';

-- Minutes of office time between two moments: working days only, inside the office hours (a half-day
-- holiday uses its own hours, a closed one none), in the institution's time zone. At most 31 days.
create or replace function private.working_minutes(p_institution_id uuid, p_from timestamptz, p_to timestamptz)
returns integer
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    tz text := coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka');
    cfg jsonb := private.setting(p_institution_id, 'office_calendar');
    days jsonb := coalesce(cfg -> 'working_days', '[1,2,3,4,6,7]');
    a timestamp := p_from at time zone tz;
    b timestamp := p_to at time zone tz;
    d date;
    o time;
    c time;
    h public.holidays;
    s timestamp;
    e timestamp;
    total numeric := 0;
begin
    if p_from is null or p_to is null or b <= a then
        return 0;
    end if;
    d := a::date;
    while d <= b::date and d <= a::date + 31 loop
        if days @> to_jsonb(extract(isodow from d)::int) then
            o := coalesce(cfg ->> 'opens', '09:00')::time;
            c := coalesce(cfg ->> 'closes', '18:00')::time;
            select * into h from public.holidays
            where institution_id = p_institution_id and is_active and d between start_date and end_date
            order by kind limit 1;
            if found and h.kind = 'closed' then
                o := null;
            elsif found then
                o := h.opens;
                c := h.closes;
            end if;
            if o is not null and c > o then
                s := greatest(a, d + o);
                e := least(b, d + c);
                if e > s then
                    total := total + extract(epoch from e - s) / 60;
                end if;
            end if;
        end if;
        d := d + 1;
    end loop;
    return floor(total)::integer;
end
$$;

drop function private.speed_waiting(uuid, interval, text);

-- New leads still waiting for a first call after p_minutes (office minutes when p_working).
create function private.speed_waiting(p_institution_id uuid, p_minutes integer, p_step text, p_working boolean)
returns table (lead_id uuid, owner uuid, name text)
language sql
stable
security definer
set search_path = ''
as $$
    select l.id, l.assigned_to, l.name
    from public.leads l
    join public.pipeline_stages s on s.id = l.stage_id and s.kind = 'open'
    where l.institution_id = p_institution_id and l.assigned_to is not null
      and l.deleted_at is null and l.merged_into is null and l.banked_at is null
      and l.last_contacted_at is null
      and l.created_at > now() - case when p_working then interval '10 days' else interval '3 days' end
      and case when p_working then l.created_at <= now() - make_interval(mins => p_minutes)
                                   and private.working_minutes(p_institution_id, l.created_at, now()) >= p_minutes
               else l.created_at <= now() - make_interval(mins => p_minutes) end
      and not exists (select 1 from public.call_logs c where c.lead_id = l.id)
      and not exists (select 1 from public.lead_speed_alerts a where a.institution_id = p_institution_id
                      and a.lead_id = l.id and a.step = p_step)
      and exists (select 1 from public.memberships m where m.institution_id = p_institution_id
                  and m.user_id = l.assigned_to and m.status = 'active')
$$;

create or replace function private.speed_to_lead_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid;
    cfg jsonb;
    pol jsonb;
    r record;
    sent integer := 0;
    n integer;
    cnt integer;
    ids uuid[];
    who uuid;
    wk boolean;
begin
    for inst in select i.id from public.institutions i where i.status in ('active', 'trial', 'past_due', 'grace')
                and exists (select 1 from public.leads l where l.institution_id = i.id and l.created_at > now() - interval '10 days') loop
        cfg := private.setting(inst, 'speed_to_lead');
        wk := coalesce((cfg ->> 'working_hours_only')::boolean, false);
        if coalesce((cfg ->> 'enabled')::boolean, true) and coalesce((private.assignment_policy(inst) ->> 'enabled')::boolean, true) then
            -- 1. the owner
            for r in select w.owner, count(*)::int as n, min(w.name) as one_name, array_agg(w.lead_id) as ids
                     from private.speed_waiting(inst, coalesce((cfg ->> 'minutes')::int, 15), 'owner', wk) w
                     group by w.owner loop
                perform private.notify_i18n(inst, r.owner, 'speed_to_lead',
                    case when r.n = 1 then
                        jsonb_build_object('en', jsonb_build_object('title', '⚡ ' || r.one_name || ' is waiting for a call', 'body', 'Call now while they are keen.'),
                                           'bn', jsonb_build_object('title', '⚡ ' || r.one_name || ' কলের অপেক্ষায়', 'body', 'আগ্রহ থাকতেই এখন কল করুন।'))
                    else
                        jsonb_build_object('en', jsonb_build_object('title', '⚡ ' || r.n || ' new leads are waiting for a call', 'body', 'Tap to see them.'),
                                           'bn', jsonb_build_object('title', '⚡ ' || r.n || 'টি নতুন লিড কলের অপেক্ষায়', 'body', 'দেখতে চাপুন।'))
                    end,
                    case when r.n = 1 then jsonb_build_object('lead_id', r.ids[1]) else jsonb_build_object('lead_ids', to_jsonb(r.ids)) end,
                    'speed:owner:' || r.ids[1], false);
                insert into public.lead_speed_alerts (institution_id, lead_id, step)
                select inst, x, 'owner' from unnest(r.ids) x on conflict do nothing;
                sent := sent + r.n;
            end loop;
            -- 2. the owner's Team Lead
            if (cfg ->> 'team_lead_hours') is not null or not cfg ? 'team_lead_hours' then
                n := coalesce((cfg ->> 'team_lead_hours')::int, 4);
                for r in select m.team_lead_id as tl, count(*)::int as n, array_agg(w.lead_id) as ids
                         from private.speed_waiting(inst, n * 60, 'team_lead', wk) w
                         join public.memberships m on m.institution_id = inst and m.user_id = w.owner
                         where m.team_lead_id is not null and m.team_lead_id <> w.owner
                         group by m.team_lead_id loop
                    perform private.notify_i18n(inst, r.tl, 'speed_to_lead',
                        jsonb_build_object('en', jsonb_build_object('title', '⚡ Team: ' || r.n || ' new leads not called for ' || n || ' h', 'body', 'Tap to see them.'),
                                           'bn', jsonb_build_object('title', '⚡ টিম: ' || r.n || 'টি নতুন লিডে ' || n || ' ঘণ্টা কল হয়নি', 'body', 'দেখতে চাপুন।')),
                        jsonb_build_object('lead_ids', to_jsonb(r.ids)), 'speed:tl:' || r.ids[1], false);
                    insert into public.lead_speed_alerts (institution_id, lead_id, step)
                    select inst, x, 'team_lead' from unnest(r.ids) x on conflict do nothing;
                end loop;
            end if;
            -- 3. admins
            if (cfg ->> 'admin_hours') is not null or not cfg ? 'admin_hours' then
                n := coalesce((cfg ->> 'admin_hours')::int, 24);
                select count(*)::int, array_agg(w.lead_id) into cnt, ids
                from private.speed_waiting(inst, n * 60, 'admin', wk) w;
                if cnt > 0 then
                    for who in select m.user_id from public.memberships m where m.institution_id = inst and m.status = 'active'
                               and private.user_has_permission(inst, m.user_id, 'settings.manage') loop
                        perform private.notify_i18n(inst, who, 'speed_to_lead',
                            jsonb_build_object('en', jsonb_build_object('title', '⚡ ' || cnt || ' new leads not called for ' || n || ' h', 'body', 'Tap to see them.'),
                                               'bn', jsonb_build_object('title', '⚡ ' || cnt || 'টি নতুন লিডে ' || n || ' ঘণ্টা কল হয়নি', 'body', 'দেখতে চাপুন।')),
                            jsonb_build_object('lead_ids', to_jsonb(ids)), 'speed:admin:' || ids[1], false);
                    end loop;
                    insert into public.lead_speed_alerts (institution_id, lead_id, step)
                    select inst, x, 'admin' from unnest(ids) x on conflict do nothing;
                end if;
            end if;
        end if;

        -- "Leads added by admins go to" someone no longer active: admins hear once a day
        pol := private.assignment_policy(inst);
        if coalesce((pol ->> 'admin_auto')::boolean, false) and (pol ->> 'admin_auto_user_id') is not null
           and not exists (select 1 from public.memberships m where m.institution_id = inst
                           and m.user_id = (pol ->> 'admin_auto_user_id')::uuid and m.status = 'active') then
            for who in select m.user_id from public.memberships m where m.institution_id = inst and m.status = 'active'
                       and private.user_has_permission(inst, m.user_id, 'config.assignment') loop
                perform private.notify_i18n(inst, who, 'speed_to_lead',
                    jsonb_build_object(
                        'en', jsonb_build_object('title', 'Leads added by admins go to ' || coalesce(private.person_name((pol ->> 'admin_auto_user_id')::uuid), 'someone')
                            || ', who is no longer active.', 'body', 'Choose someone else in Settings → Lead assignment.'),
                        'bn', jsonb_build_object('title', 'অ্যাডমিনদের যোগ করা লিড যায় ' || coalesce(private.person_name((pol ->> 'admin_auto_user_id')::uuid), 'একজনের')
                            || ' কাছে, যিনি আর সক্রিয় নন।', 'body', 'সেটিংস → লিড বণ্টনে অন্য কাউকে বাছুন।')),
                    jsonb_build_object('open', 'assignment'), 'admin_auto_gone:' || (now() at time zone 'Asia/Dhaka')::date, false);
            end loop;
        end if;
    end loop;
    delete from public.lead_speed_alerts where sent_at < now() - interval '14 days';
    return sent;
end
$$;

-- ---------------------------------------------------------------------------
-- Days without contact per stage (§2.35)
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('no_contact',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"},
        "stages": {"type": "object", "maxProperties": 100, "additionalProperties": {"type": "integer", "minimum": 0, "maximum": 365}}}}',
     '{"enabled": true, "stages": {}}',
     'Days without contact per open stage (stage key → days, 0 = off); the owner hears each working morning (§2.35).',
     'config.assignment');

insert into public.notification_kinds (key, group_key, switchable, sort, title_en, title_bn) values
    ('no_contact', 'leads', true, 65, 'Leads not contacted for too long', 'অনেকদিন কথা হয়নি এমন লিড');

-- The open leads of an institution past their stage's limit, by owner. A lead with a next call still
-- ahead is not counted.
create or replace function private.no_contact_waiting(p_institution_id uuid)
returns table (owner uuid, n integer, one_name text, ids uuid[])
language sql
stable
security definer
set search_path = ''
as $$
    with cfg as (select coalesce(private.setting(p_institution_id, 'no_contact') -> 'stages', '{}') as stages)
    select l.assigned_to, count(*)::int, min(l.name),
           (array_agg(l.id order by coalesce(l.last_contacted_at, l.created_at)))[1:50]
    from public.leads l
    join public.pipeline_stages s on s.id = l.stage_id and s.kind = 'open'
    cross join cfg
    where l.institution_id = p_institution_id and l.assigned_to is not null
      and l.deleted_at is null and l.merged_into is null and l.banked_at is null
      and coalesce((cfg.stages ->> s.key)::int, 0) > 0
      and coalesce(l.last_contacted_at, l.created_at) < now() - make_interval(days => (cfg.stages ->> s.key)::int)
      and (l.next_follow_up_at is null or l.next_follow_up_at <= now())
      and exists (select 1 from public.memberships m where m.institution_id = p_institution_id
                  and m.user_id = l.assigned_to and m.status = 'active')
    group by l.assigned_to
$$;

-- Hourly at :20: where the office opens this hour on a working day, each owner hears once.
create or replace function private.no_contact_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    i record;
    r record;
    cfg jsonb;
    local timestamp;
    sent integer := 0;
begin
    for i in select id, coalesce(time_zone, 'Asia/Dhaka') as tz from public.institutions
             where status in ('active', 'trial', 'past_due', 'grace') loop
        cfg := private.setting(i.id, 'no_contact');
        continue when not coalesce((cfg ->> 'enabled')::boolean, true)
            or not exists (select 1 from jsonb_each_text(coalesce(cfg -> 'stages', '{}')) e where e.value::int > 0);
        local := now() at time zone i.tz;
        continue when extract(hour from local)
            <> extract(hour from coalesce(private.setting(i.id, 'office_calendar') ->> 'opens', '09:00')::time);
        continue when not private.is_working_day(i.id, local::date);
        for r in select * from private.no_contact_waiting(i.id) loop
            perform private.notify_i18n(i.id, r.owner, 'no_contact',
                case when r.n = 1 then
                    jsonb_build_object('en', jsonb_build_object('title', '⏳ No contact with ' || r.one_name || ' for too long', 'body', 'Call or set the next call.'),
                                       'bn', jsonb_build_object('title', '⏳ ' || r.one_name || '-এর সঙ্গে অনেকদিন কথা হয়নি', 'body', 'কল করুন বা পরের কল ঠিক করুন।'))
                else
                    jsonb_build_object('en', jsonb_build_object('title', '⏳ ' || r.n || ' leads not contacted for too long', 'body', 'Tap to see them.'),
                                       'bn', jsonb_build_object('title', '⏳ ' || r.n || 'টি লিডের সঙ্গে অনেকদিন কথা হয়নি', 'body', 'দেখতে চাপুন।'))
                end,
                case when r.n = 1 then jsonb_build_object('lead_id', r.ids[1]) else jsonb_build_object('lead_ids', to_jsonb(r.ids)) end,
                'no_contact:' || local::date, false);
            sent := sent + 1;
        end loop;
    end loop;
    return sent;
end
$$;

-- Settings → Reminders & SLA: how many leads are past each stage's limit today (for the screen).
create or replace function public.no_contact_counts()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    cfg jsonb;
begin
    if inst is null or not public.is_active_member() or not public.has_permission('config.assignment') then
        raise exception 'You don''t have permission to change this setting.' using errcode = '42501';
    end if;
    cfg := coalesce(private.setting(inst, 'no_contact') -> 'stages', '{}');
    return coalesce((select jsonb_object_agg(s.key, x.n) from public.pipeline_stages s
        cross join lateral (select count(*)::int as n from public.leads l
            where l.institution_id = inst and l.stage_id = s.id and l.deleted_at is null and l.merged_into is null
              and l.banked_at is null and coalesce((cfg ->> s.key)::int, 0) > 0
              and coalesce(l.last_contacted_at, l.created_at) < now() - make_interval(days => (cfg ->> s.key)::int)
              and (l.next_follow_up_at is null or l.next_follow_up_at <= now())) x
        where s.institution_id = inst and s.kind = 'open' and x.n > 0), '{}');
end
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('no-contact', '20 * * * *', 'select private.no_contact_tick()');
    end if;
end
$$;

revoke execute on function private.lead_score_calc(public.leads, jsonb), private.score_bands(integer[]),
    private.score_open_leads(uuid), private.working_minutes(uuid, timestamptz, timestamptz),
    private.speed_waiting(uuid, integer, text, boolean), private.no_contact_waiting(uuid), private.no_contact_tick()
    from public, anon, authenticated;
revoke execute on function public.score_settings(), public.score_preview(jsonb), public.no_contact_counts() from public, anon;
grant execute on function public.score_settings(), public.score_preview(jsonb), public.no_contact_counts() to authenticated;
