-- 2-K: lead assignment extras (§2.15.3 and review additions): speed to lead (owner after 15 min,
-- Team Lead after 4 h, admins after 24 h; each step once per lead, never for a lead with a call),
-- and the daily notice when "Leads added by admins go to" names someone no longer active.
-- Decisions D116–D117.

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('speed_to_lead',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"},
        "minutes": {"type": "integer", "minimum": 5, "maximum": 240},
        "team_lead_hours": {"type": ["integer", "null"], "minimum": 1, "maximum": 72},
        "admin_hours": {"type": ["integer", "null"], "minimum": 1, "maximum": 168}}}',
     '{"enabled": true, "minutes": 15, "team_lead_hours": 4, "admin_hours": 24}',
     'Speed to lead: remind the owner, then the Team Lead, then admins about new leads with no call (§2.15.3).',
     'config.assignment');

-- Which step was sent for which lead (each once).
create table public.lead_speed_alerts (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    step text not null check (step in ('owner', 'team_lead', 'admin')),
    sent_at timestamptz not null default now(),
    primary key (institution_id, lead_id, step)
);
create index lead_speed_alerts_sent_idx on public.lead_speed_alerts (sent_at);
alter table public.lead_speed_alerts enable row level security;
create policy lead_speed_alerts_select on public.lead_speed_alerts for select to authenticated
    using (institution_id = (select public.current_institution_id())
           and exists (select 1 from public.leads l where l.id = lead_id));
revoke all on public.lead_speed_alerts from anon, authenticated;
grant select on public.lead_speed_alerts to authenticated;

-- Leads still waiting for a first call: new (< 3 days), open, assigned, not contacted, no call at all.
create or replace function private.speed_waiting(p_institution_id uuid, p_older_than interval, p_step text)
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
      and l.created_at > now() - interval '3 days' and l.created_at <= now() - p_older_than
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
begin
    for inst in select i.id from public.institutions i where i.status in ('active', 'trial', 'past_due', 'grace')
                and exists (select 1 from public.leads l where l.institution_id = i.id and l.created_at > now() - interval '3 days') loop
        cfg := private.setting(inst, 'speed_to_lead');
        if coalesce((cfg ->> 'enabled')::boolean, true) and coalesce((private.assignment_policy(inst) ->> 'enabled')::boolean, true) then
            -- 1. the owner
            for r in select w.owner, count(*)::int as n, min(w.name) as one_name, array_agg(w.lead_id) as ids
                     from private.speed_waiting(inst, make_interval(mins => coalesce((cfg ->> 'minutes')::int, 15)), 'owner') w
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
                for r in select m.team_lead_id as tl, count(*)::int as n, array_agg(w.lead_id) as ids
                         from private.speed_waiting(inst, make_interval(hours => coalesce((cfg ->> 'team_lead_hours')::int, 4)), 'team_lead') w
                         join public.memberships m on m.institution_id = inst and m.user_id = w.owner
                         where m.team_lead_id is not null and m.team_lead_id <> w.owner
                         group by m.team_lead_id loop
                    n := coalesce((cfg ->> 'team_lead_hours')::int, 4);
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
                from private.speed_waiting(inst, make_interval(hours => n), 'admin') w;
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
    delete from public.lead_speed_alerts where sent_at < now() - interval '7 days';
    return sent;
end
$$;

revoke execute on function private.speed_waiting(uuid, interval, text), private.speed_to_lead_tick() from public, anon, authenticated;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('speed-to-lead', '* * * * *', 'select private.speed_to_lead_tick()');
    end if;
end
$$;
