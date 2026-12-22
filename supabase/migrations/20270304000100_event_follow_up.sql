-- D334: after the fair (§6.5.5): a thank-you SMS and the next call for every lead of the event; the staff's notice on the
-- morning of the event; the Home card. The automatic close now tells people about their share too.

alter table public.events
    add column follow_sms uuid references public.message_templates (id) on delete set null,
    add column follow_call_at time,
    add column follow_hot_today boolean not null default true;
comment on column public.events.follow_call_at is 'Clock time of the call on the next working day after the event; null = no call is set';
-- What became of each visitor: done, repeat (the same lead twice at one event) or why not.
alter table public.lead_events
    add column follow_call text check (length(follow_call) <= 40),
    add column follow_sms text check (length(follow_sms) <= 40);
alter table public.sms_batches add column event_id uuid references public.events (id) on delete set null;
create index sms_batches_event_idx on public.sms_batches (event_id, created_at desc) where event_id is not null;

insert into public.notification_kinds (key, group_key, switchable, sort, title_en, title_bn, module_key) values
    ('event', 'leads', true, 68, 'Events', 'ইভেন্ট', 'events');

create function private.event_share_tell(e public.events, p_plan jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    r record;
begin
    for r in select (x ->> 'user_id')::uuid as u, (x ->> 'leads')::int as n from jsonb_array_elements(p_plan) x loop
        perform private.notify_i18n(e.institution_id, r.u, 'auto_assigned', jsonb_build_object(
            'en', jsonb_build_object('title', '🎪 You got ' || r.n || ' leads from ' || e.name, 'body', ''),
            'bn', jsonb_build_object('title', '🎪 ' || e.name || ' থেকে আপনি ' || r.n || 'টি লিড পেয়েছেন', 'body', '')),
            jsonb_build_object('route', '/leads'), 'event_assign:' || e.id);
    end loop;
end
$$;

-- When the event was over: its own end, or earlier when somebody closed it.
create function private.event_over(e public.events)
returns timestamptz
language sql
immutable
set search_path = ''
as $$
    select least(e.end_at, coalesce(e.closed_at, e.end_at))
$$;

-- When a visitor is called: the first working day after the event at the chosen time; a hot one the same evening.
create function private.event_call_due(e public.events, p_hot boolean, p_now timestamptz)
returns timestamptz
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    tz text := private.inst_tz(e.institution_id);
    over_at timestamptz := private.event_over(e);
    d date := (over_at at time zone tz)::date;
    due timestamptz;
begin
    if p_hot and e.follow_hot_today then
        due := greatest(over_at + interval '1 hour', p_now + interval '15 minutes');
        if (due at time zone tz)::date = d and (due at time zone tz)::time <= '21:00' then
            return due;
        end if;
    end if;
    for i in 1..60 loop
        d := d + 1;
        due := (d + e.follow_call_at) at time zone tz;
        if due > p_now and private.is_working_day(e.institution_id, d) then
            return due;
        end if;
    end loop;
    return null;
end
$$;

-- The next call of one visitor. A lead that already has one keeps it.
create function private.event_follow_call(e public.events, p_lead uuid, p_hot boolean)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads;
    kind text;
    due timestamptz := private.event_call_due(e, p_hot, now());
begin
    select * into l from public.leads where id = p_lead for update;
    select s.kind into kind from public.pipeline_stages s where s.id = l.stage_id;
    if l.deleted_at is not null or l.merged_into is not null or l.banked_at is not null or kind in ('won', 'cancelled') then
        return 'closed';
    end if;
    if exists (select 1 from public.follow_ups f where f.lead_id = l.id and f.status = 'pending') then
        return 'has_call';
    end if;
    if due is null then
        return 'no_day';
    end if;
    perform private.schedule_follow_up(e.institution_id, l.id, due, '📞 ' || e.name, case when kind = 'lost' then 'revive' end, null);
    return 'done';
end
$$;

-- The thank-you SMS of one visitor, through the same gate as every automatic message (opt-out, quiet hours, limits).
create function private.event_follow_sms(e public.events, p_lead uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := e.institution_id;
    l public.leads;
    t public.message_templates;
    s public.sms_senders;
    prov uuid := private.sms_ready(e.institution_id);
    v_phone text;
    v_body text;
    gate jsonb;
    bid uuid;
begin
    select * into l from public.leads where id = p_lead;
    if l.deleted_at is not null or l.merged_into is not null or l.banked_at is not null or l.is_demo then
        return 'closed';
    end if;
    select * into t from public.message_templates m where m.id = e.follow_sms and m.is_active and 'sms' = any (m.channels);
    if t.id is null then
        return 'template_gone';
    end if;
    select * into s from public.sms_senders where institution_id = inst and provider_id = prov and is_active
    order by is_default desc, created_at limit 1;
    if s.id is null or not coalesce((private.sms_cfg(inst) ->> 'enabled')::boolean, false) or not private.module_enabled(inst, 'sms') then
        return 'sms_off';
    end if;
    v_phone := coalesce(public.bd_mobile(l.phone), public.bd_mobile(l.alt_phone));
    if v_phone is null then
        return 'no_number';
    end if;
    gate := private.message_reserve(inst, private.contact_point(inst, 'phone', v_phone, true), 'sms', private.email_class(t.category),
        'automation', e.id::text, 'event', now());
    if not coalesce((gate ->> 'allow')::boolean, false) then
        return left(coalesce(gate ->> 'reason', 'blocked'), 40);
    end if;
    v_body := left(private.sms_fill(t.body, l.name,
        (select c.name from public.courses c where c.id = coalesce(l.admitted_course_id, l.pipeline_course_id, l.course_ids[1])),
        (select p.name from public.pipeline_stages p where p.id = l.stage_id), l.student_ref,
        case when l.admitted_at is not null then l.fee_due end, private.person_name(l.assigned_to),
        (select coalesce(p.phone, p.whatsapp_number) from public.profiles p where p.id = l.assigned_to)), 1600);
    select b.id into bid from public.sms_batches b
    where b.event_id = e.id and b.status = 'sending' and b.provider_id = prov and b.sender_ref = s.id and b.created_at > now() - interval '1 day'
    order by b.created_at desc limit 1;
    if bid is null then
        insert into public.sms_batches (institution_id, audience, name, message, sender_ref, sender_text, sender_kind, provider_id, event_id)
        values (inst, 'rule', '🎪 ' || left(e.name, 78), left(t.body, 1000), s.id, s.sender_id, s.kind, prov, e.id)
        returning id into bid;
    end if;
    insert into public.sms_messages (institution_id, batch_id, lead_id, name, phone, body, parts, ledger_id, not_before)
    values (inst, bid, l.id, left(l.name, 120), v_phone, v_body, public.sms_parts(v_body), (gate ->> 'ledger_id')::bigint,
        nullif(gate ->> 'not_before', '')::timestamptz);
    update public.sms_batches set total = total + 1 where id = bid;
    update public.message_templates set use_count = use_count + 1, last_used_at = now() where id = t.id;
    return 'done';
end
$$;

-- Every 15 minutes. Leads that were written down without internet arrive late, so an event is looked at for three days.
-- The calls are set when the event is over, the SMS two hours later.
create function private.event_follow_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    e public.events;
    x record;
    out text;
    n integer := 0;
begin
    for e in select v.* from public.events v join public.institutions i on i.id = v.institution_id
             where (v.follow_call_at is not null or v.follow_sms is not null) and v.end_at > now() - interval '3 days'
               and private.event_over(v) between now() - interval '3 days' and now()
               and i.status not in ('suspended', 'deleted', 'pending_deletion') and private.module_enabled(v.institution_id, 'events') loop
        perform set_config('app.lead_system_write', 'on', true);
        if e.follow_call_at is not null then
            for x in select ev.id, ev.lead_id, (select bool_or(y.rating = 'hot') from public.lead_events y
                                                where y.event_id = e.id and y.lead_id = ev.lead_id) as hot,
                            row_number() over (partition by ev.lead_id order by ev.id) = 1 as first
                     from public.lead_events ev where ev.event_id = e.id and ev.follow_call is null order by ev.id limit 1000 loop
                begin
                    out := case when x.first then private.event_follow_call(e, x.lead_id, coalesce(x.hot, false)) else 'repeat' end;
                exception when others then
                    out := 'error';
                end;
                update public.lead_events set follow_call = out where id = x.id;
                n := n + 1;
            end loop;
        end if;
        if e.follow_sms is not null and private.event_over(e) + interval '2 hours' <= now() then
            for x in select ev.id, ev.lead_id, not exists (select 1 from public.lead_events y where y.event_id = e.id
                                                           and y.lead_id = ev.lead_id and y.id < ev.id) as first
                     from public.lead_events ev where ev.event_id = e.id and ev.follow_sms is null order by ev.id limit 1000 loop
                begin
                    out := case when x.first then private.event_follow_sms(e, x.lead_id) else 'repeat' end;
                exception when others then
                    out := 'error';
                end;
                update public.lead_events set follow_sms = out where id = x.id;
                n := n + 1;
            end loop;
        end if;
        perform set_config('app.lead_system_write', 'off', true);
    end loop;
    return n;
end
$$;

-- "Today: <event>": to the event's staff at 8 in the morning, or two hours before an early start, on each of its days.
create function private.event_morning()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    r record;
    n integer := 0;
begin
    for r in select e.institution_id, e.id, e.name, e.venue, s.user_id, t.today, to_char(e.start_at at time zone t.tz, 'HH24:MI') as starts
             from public.events e
             cross join lateral (select z as tz, (now() at time zone z)::date as today, now() at time zone z as clock
                                 from private.inst_tz(e.institution_id) z) t
             join public.event_staff s on s.event_id = e.id
             where e.status = 'open' and e.end_at > now() and e.start_at < now() + interval '1 day'
               and t.today between (e.start_at at time zone t.tz)::date and (e.end_at at time zone t.tz)::date
               and t.clock >= least(t.today + time '08:00', case when (e.start_at at time zone t.tz)::date = t.today
                                                                 then (e.start_at at time zone t.tz) - interval '2 hours' end) loop
        if private.notify_i18n(r.institution_id, r.user_id, 'event', jsonb_build_object(
                'en', jsonb_build_object('title', '🎪 Today: ' || r.name, 'body', concat_ws(' · ', r.starts, r.venue, 'Open the event once while you have internet.')),
                'bn', jsonb_build_object('title', '🎪 আজ: ' || r.name, 'body', concat_ws(' · ', r.starts, r.venue, 'ইন্টারনেট থাকতে ইভেন্টটি একবার খুলে রাখুন।'))),
                jsonb_build_object('route', '/event', 'event_id', r.id), 'event_day:' || r.id || ':' || r.today) is not null then
            n := n + 1;
        end if;
    end loop;
    return n;
end
$$;

-- The Home card: the events this person works at today.
create function public.events_today()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'name', e.name, 'start_at', e.start_at, 'end_at', e.end_at, 'venue', e.venue,
        'live', private.event_live(e), 'state', case when now() >= e.start_at then 'live' else 'planned' end, 'mine', true,
        'leads', (select count(*) from public.lead_events x where x.event_id = e.id)) order by e.start_at), '[]')
    from public.events e, private.inst_tz(e.institution_id) tz
    where e.institution_id = public.current_institution_id() and private.events_can('capture') and e.status = 'open' and e.end_at > now()
      and (now() at time zone tz)::date >= (e.start_at at time zone tz)::date
      and exists (select 1 from public.event_staff s where s.event_id = e.id and s.user_id = auth.uid())
$$;

-- What the editor offers for the SMS after the event.
create function public.event_follow_options()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not private.events_can('manage') then
        raise exception 'Only people who manage events can change them.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'sms', private.sms_ready(inst) is not null and coalesce((private.sms_cfg(inst) ->> 'enabled')::boolean, false)
            and private.module_enabled(inst, 'sms'),
        'templates', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'body', body) order by sort_order, name), '[]')
                      from public.message_templates where institution_id = inst and is_active and is_shared and 'sms' = any (channels)));
end
$$;

create or replace function private.event_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    e public.events;
    n integer := 0;
    plan jsonb;
begin
    for e in select * from public.events where status = 'open' and end_at + interval '2 hours' < now() loop
        if e.assign_mode = 'share' then
            perform set_config('app.lead_system_write', 'on', true);
            plan := private.event_share(e, true);
            perform set_config('app.lead_system_write', 'off', true);
            perform private.event_share_tell(e, plan);
        end if;
        update public.events set status = 'closed', closed_at = now(), updated_at = now() where id = e.id;
        n := n + 1;
    end loop;
    perform private.event_morning();
    return n + private.event_follow_tick();
end
$$;

create or replace function public.event_close(p_event uuid, p_preview boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    e public.events;
    plan jsonb := '[]';
begin
    select * into e from public.events where id = p_event and institution_id = public.current_institution_id();
    if e.id is null or not public.can_write() or not private.events_can('manage') then
        raise exception 'Only people who manage events can close them.' using errcode = '42501';
    end if;
    if e.assign_mode = 'share' then
        if not p_preview then
            perform set_config('app.lead_system_write', 'on', true);
        end if;
        plan := private.event_share(e, not p_preview);
        perform set_config('app.lead_system_write', 'off', true);
    end if;
    if p_preview then
        return jsonb_build_object('plan', plan);
    end if;
    update public.events set status = 'closed', closed_at = now(), updated_at = now() where id = e.id;
    perform private.event_share_tell(e, plan);
    return jsonb_build_object('plan', plan, 'closed', true);
end
$$;

create or replace function public.event_save(p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_id uuid := p_id;
    v_name text := btrim(coalesce(p ->> 'name', ''));
    v_start timestamptz := (p ->> 'start_at')::timestamptz;
    v_end timestamptz := (p ->> 'end_at')::timestamptz;
    v_staff uuid[] := array(select distinct x::uuid from jsonb_array_elements_text(coalesce(p -> 'staff', '[]')) x);
    v_courses uuid[] := array(select distinct x::uuid from jsonb_array_elements_text(coalesce(p -> 'course_ids', '[]')) x);
    -- the phone's older versions do not send it: then it stays as it is
    f jsonb := case when jsonb_typeof(p -> 'follow') = 'object' then p -> 'follow' end;
begin
    if not public.can_write() or not private.events_can('manage') then
        raise exception 'Only people who manage events can change them.' using errcode = '42501';
    end if;
    if length(v_name) not between 1 and 80 then
        raise exception 'Give the event a name (up to 80 letters).' using errcode = '22023';
    end if;
    if v_start is null or v_end is null or v_end < v_start then
        raise exception 'The end must be after the start.' using errcode = '22023';
    end if;
    if exists (select 1 from public.events where institution_id = inst and lower(name) = lower(v_name)
               and extract(year from start_at) = extract(year from v_start) and id is distinct from p_id) then
        raise exception 'There is already an event with this name this year.' using errcode = '23505';
    end if;
    if cardinality(v_staff) = 0 then
        v_staff := array[auth.uid()];
    end if;
    if exists (select 1 from unnest(v_staff) u where not exists (
            select 1 from public.memberships m where m.institution_id = inst and m.user_id = u and m.status = 'active')) then
        raise exception 'Choose staff from this institution.' using errcode = '22023';
    end if;
    if exists (select 1 from unnest(v_courses) c where not exists (select 1 from public.courses x where x.id = c and x.institution_id = inst)) then
        raise exception 'Unknown course.' using errcode = '22023';
    end if;
    if jsonb_typeof(coalesce(p -> 'cost_items', '[]')) <> 'array' or jsonb_array_length(coalesce(p -> 'cost_items', '[]')) > 20 then
        raise exception 'Up to 20 cost lines.' using errcode = '22023';
    end if;
    if f is not null then
        if f ->> 'sms' is not null and not exists (select 1 from public.message_templates m where m.institution_id = inst
                and m.id::text = f ->> 'sms' and m.is_active and m.is_shared and 'sms' = any (m.channels)) then
            raise exception 'Choose a shared SMS template.' using errcode = '22023';
        end if;
        if f ->> 'call_at' is not null and (f ->> 'call_at') !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then
            raise exception 'Choose the time of the call.' using errcode = '22023';
        end if;
    end if;
    if v_id is null then
        insert into public.events (institution_id, name, start_at, end_at, code)
        values (inst, v_name, v_start, v_end, private.event_code_new())
        returning id into v_id;
    elsif not exists (select 1 from public.events where id = v_id and institution_id = inst) then
        raise exception 'This event no longer exists.' using errcode = 'P0002';
    end if;
    update public.events set
        name = v_name, start_at = v_start, end_at = v_end,
        venue = nullif(btrim(coalesce(p ->> 'venue', '')), ''),
        map_link = nullif(btrim(coalesce(p ->> 'map_link', '')), ''),
        source_id = coalesce((select id from public.lead_sources where institution_id = inst and id::text = p ->> 'source_id'),
                             private.event_source(inst)),
        campaign_id = (select id from public.campaigns where institution_id = inst and id::text = p ->> 'campaign_id'),
        academic_year_id = (select id from public.academic_years where institution_id = inst and id::text = p ->> 'academic_year_id'),
        course_ids = v_courses,
        capture_fields = coalesce(array(select jsonb_array_elements_text(p -> 'capture_fields')), capture_fields),
        qr_enabled = coalesce((p ->> 'qr_enabled')::boolean, true),
        assign_mode = coalesce(p ->> 'assign_mode', 'capturer'),
        cost = coalesce((p ->> 'cost')::numeric, (select coalesce(sum((i ->> 'amount')::numeric), 0)
                                                  from jsonb_array_elements(coalesce(p -> 'cost_items', '[]')) i)),
        cost_items = coalesce(p -> 'cost_items', '[]'),
        notes = nullif(btrim(coalesce(p ->> 'notes', '')), ''),
        follow_sms = case when f is null then follow_sms else (f ->> 'sms')::uuid end,
        follow_call_at = case when f is null then follow_call_at else (f ->> 'call_at')::time end,
        follow_hot_today = case when f is null then follow_hot_today else coalesce((f ->> 'hot_today')::boolean, true) end,
        updated_at = now()
    where id = v_id;
    delete from public.event_staff where event_id = v_id and not (user_id = any (v_staff));
    insert into public.event_staff (institution_id, event_id, user_id)
    select inst, v_id, u from unnest(v_staff) u on conflict do nothing;
    return v_id;
end
$$;

create or replace function public.event_get(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    e public.events;
begin
    select * into e from public.events where id = p_id and institution_id = public.current_institution_id();
    if e.id is null or not private.event_visible(e.id) then
        raise exception 'This event is not available.' using errcode = 'P0002';
    end if;
    return to_jsonb(e) - 'institution_id' || jsonb_build_object(
        'institution', (select jsonb_strip_nulls(jsonb_build_object('id', i.id, 'name', i.name, 'name_bn', i.name_bn,
                'accent', b.v ->> 'accent_color', 'logo_path', b.v ->> 'logo_path'))
            from public.institutions i, (select coalesce(private.setting(e.institution_id, 'branding'), '{}') as v) b
            where i.id = e.institution_id),
        'live', private.event_live(e),
        'follow', jsonb_build_object('sms', e.follow_sms, 'call_at', to_char(e.follow_call_at, 'HH24:MI'), 'hot_today', e.follow_hot_today,
            'sms_name', (select m.name from public.message_templates m where m.id = e.follow_sms),
            'calls', (select count(*) from public.lead_events x where x.event_id = e.id and x.follow_call = 'done'),
            'sent', (select count(*) from public.lead_events x where x.event_id = e.id and x.follow_sms = 'done'),
            'not_sent', (select count(*) from public.lead_events x where x.event_id = e.id and x.follow_sms not in ('done', 'repeat'))),
        'staff', (select coalesce(jsonb_agg(jsonb_build_object('id', s.user_id, 'name', p.full_name) order by p.full_name), '[]')
                  from public.event_staff s left join public.profiles p on p.id = s.user_id where s.event_id = e.id),
        'captured', (select count(*) from public.lead_events x where x.event_id = e.id),
        'mine', (select count(*) from public.lead_events x where x.event_id = e.id and x.captured_by = auth.uid()),
        'pool', (select count(*) from public.leads l where l.event_id = e.id and l.assigned_to is null and l.deleted_at is null),
        'can_manage', public.can_write() and private.events_can('manage'),
        'can_capture', public.can_write() and private.event_live(e) and (private.events_can('manage') or (private.events_can('capture')
            and exists (select 1 from public.event_staff s where s.event_id = e.id and s.user_id = auth.uid()))));
end
$$;

revoke all on function private.event_share_tell(public.events, jsonb), private.event_over(public.events),
    private.event_call_due(public.events, boolean, timestamptz), private.event_follow_call(public.events, uuid, boolean),
    private.event_follow_sms(public.events, uuid), private.event_follow_tick(), private.event_morning() from public, anon, authenticated;
revoke all on function public.events_today(), public.event_follow_options() from public, anon;
grant execute on function public.events_today(), public.event_follow_options() to authenticated;
