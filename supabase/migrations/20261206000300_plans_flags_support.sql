-- 8-C: plans and limits with usage meters, remote feature flags, and support mode with the institution's consent
-- (§8.2 items 4–6, §8.4.4, §8.4.6, §8.5.2). D212.

insert into public.notification_kinds (key, group_key, switchable, sort, title_en, title_bn) values
    ('plan_limit', 'system', false, 230, 'Plan limits', 'প্ল্যানের সীমা'),
    ('support_access', 'system', false, 240, 'Support access', 'সাপোর্ট অ্যাক্সেস')
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- Plans (§8.5.2). A plan version is never changed once an institution is on it (grandfathering): saving makes a
-- new version. limits: {meter: {max: int|null, mode: soft|hard}}; modules null = every module.
-- ---------------------------------------------------------------------------

-- lint: platform-table plans
create table public.plans (
    id uuid primary key default gen_random_uuid(),
    key text not null unique check (key ~ '^[a-z][a-z0-9_]{1,30}$'),
    name_en text not null check (length(btrim(name_en)) between 1 and 60),
    name_bn text not null check (length(btrim(name_bn)) between 1 and 60),
    public boolean not null default true,
    sort integer not null default 0
);

-- lint: platform-table plan_versions
create table public.plan_versions (
    id uuid primary key default gen_random_uuid(),
    plan_id uuid not null references public.plans (id) on delete cascade,
    version integer not null,
    price_monthly_bdt numeric(12, 2) check (price_monthly_bdt >= 0),
    price_yearly_bdt numeric(12, 2) check (price_yearly_bdt >= 0),
    limits jsonb not null default '{}',
    modules text[],
    valid_from timestamptz not null default now(),
    created_by uuid references auth.users (id) on delete set null,
    unique (plan_id, version)
);

-- The plan each institution is on. No row = no limits (institutions from before plans, and Enterprise by hand).
create table public.subscriptions (
    institution_id uuid primary key references public.institutions (id) on delete cascade,
    plan_version_id uuid not null references public.plan_versions (id),
    period text not null default 'monthly' check (period in ('monthly', 'yearly')),
    renews_at timestamptz,
    changed_by uuid references auth.users (id) on delete set null,
    changed_at timestamptz not null default now()
);

-- Which 80 % / 100 % notices went out this month (one per meter and level).
create table public.plan_limit_notices (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    meter text not null,
    level integer not null check (level in (80, 100)),
    month date not null,
    sent_at timestamptz not null default now(),
    primary key (institution_id, meter, level, month)
);

alter table public.plans enable row level security;
alter table public.plan_versions enable row level security;
alter table public.subscriptions enable row level security;
alter table public.plan_limit_notices enable row level security;
revoke all on public.plans, public.plan_versions, public.subscriptions, public.plan_limit_notices from anon, authenticated;
create policy subscriptions_select on public.subscriptions for select to authenticated
    using (institution_id = (select public.current_institution_id()));
create policy plan_limit_notices_select on public.plan_limit_notices for select to authenticated
    using (institution_id = (select public.current_institution_id()));
grant select on public.subscriptions, public.plan_limit_notices to authenticated;

-- Placeholder tiers (§8.5.2: names and numbers are set in the console).
with p as (
    insert into public.plans (key, name_en, name_bn, public, sort) values
        ('trial', 'Trial', 'ট্রায়াল', false, 0),
        ('starter', 'Starter', 'স্টার্টার', true, 10),
        ('growth', 'Growth', 'গ্রোথ', true, 20),
        ('pro', 'Pro', 'প্রো', true, 30),
        ('enterprise', 'Enterprise', 'এন্টারপ্রাইজ', false, 40)
    returning id, key)
insert into public.plan_versions (plan_id, version, price_monthly_bdt, price_yearly_bdt, limits, modules)
select p.id, 1, x.m, x.y, x.l::jsonb, null from p join (values
    ('trial', 0, 0, '{"members": {"max": 5, "mode": "hard"}, "open_leads": {"max": 500, "mode": "hard"}, "branches": {"max": 1, "mode": "hard"}, "levels": {"max": 2, "mode": "soft"}, "sms_month": {"max": 200, "mode": "soft"}}'),
    ('starter', 1500, 15000, '{"members": {"max": 5, "mode": "hard"}, "open_leads": {"max": 1000, "mode": "soft"}, "branches": {"max": 1, "mode": "hard"}, "levels": {"max": 2, "mode": "soft"}, "sms_month": {"max": 1000, "mode": "soft"}}'),
    ('growth', 3500, 35000, '{"members": {"max": 15, "mode": "hard"}, "open_leads": {"max": 5000, "mode": "soft"}, "branches": {"max": 3, "mode": "hard"}, "levels": {"max": 4, "mode": "soft"}, "sms_month": {"max": 5000, "mode": "soft"}}'),
    ('pro', 7500, 75000, '{"members": {"max": 50, "mode": "soft"}, "open_leads": {"max": 25000, "mode": "soft"}, "branches": {"max": 10, "mode": "soft"}, "levels": {"max": 8, "mode": "soft"}, "sms_month": {"max": 20000, "mode": "soft"}}'),
    ('enterprise', null, null, '{}')
) as x(k, m, y, l) on x.k = p.key;

create or replace function private.plan_meters()
returns text[]
language sql
immutable
set search_path = ''
as $$
    select array['members', 'open_leads', 'branches', 'levels', 'sms_month']
$$;

-- What an institution uses now, per meter.
create or replace function private.plan_usage(p_inst uuid, p_meter text)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select case p_meter
        when 'members' then (select count(*)::int from public.memberships where institution_id = p_inst and status = 'active')
        when 'open_leads' then (select count(*)::int from public.leads where institution_id = p_inst and deleted_at is null
                                and merged_into is null and closed_at is null and banked_at is null)
        when 'branches' then (select count(*)::int from public.branches where institution_id = p_inst and is_active)
        when 'levels' then (select count(*)::int from public.institution_levels where institution_id = p_inst)
        when 'sms_month' then (select coalesce(sum(parts), 0)::int from public.sms_messages where institution_id = p_inst
                               and status in ('sent', 'delivered')
                               and created_at >= date_trunc('month', now() at time zone 'Asia/Dhaka') at time zone 'Asia/Dhaka')
    end
$$;

create or replace function private.plan_limit(p_inst uuid, p_meter text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select v.limits -> p_meter from public.subscriptions s join public.plan_versions v on v.id = s.plan_version_id
    where s.institution_id = p_inst
$$;

-- Meters with usage, limit, percent and level (ok / warn at 80 % / full at 100 %).
create or replace function private.plan_meters_of(p_inst uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(jsonb_agg(jsonb_build_object('meter', m, 'used', u, 'max', mx, 'mode', coalesce(l ->> 'mode', 'soft'),
        'percent', case when mx > 0 then round(100.0 * u / mx) end,
        'level', case when mx is null then 'ok' when u >= mx then 'full' when u * 100 >= mx * 80 then 'warn' else 'ok' end)
        order by o), '[]')
    from unnest(private.plan_meters()) with ordinality as x(m, o)
    cross join lateral (select private.plan_limit(p_inst, m) as l) lim
    cross join lateral (select private.plan_usage(p_inst, m) as u, nullif(lim.l ->> 'max', '')::int as mx) uu
$$;

-- Hard limits stop the change that would go over; soft ones only warn. Practice spaces have no limits.
create or replace function private.plan_check(p_inst uuid, p_meter text, p_adding integer default 1)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    l jsonb := private.plan_limit(p_inst, p_meter);
    mx integer := nullif(l ->> 'max', '')::int;
begin
    if mx is null or coalesce(l ->> 'mode', 'soft') <> 'hard'
       or exists (select 1 from public.institutions where id = p_inst and is_practice) then
        return;
    end if;
    if private.plan_usage(p_inst, p_meter) + p_adding > mx then
        raise exception '%', case p_meter
            when 'members' then format('Your plan allows %s active members. Upgrade the plan or deactivate someone first.', mx)
            when 'open_leads' then format('Your plan allows %s open leads. Upgrade the plan or close old leads first.', mx)
            when 'branches' then format('Your plan allows %s branches. Upgrade the plan to add more.', mx)
            else format('Your plan''s limit (%s) is reached.', mx) end
            using errcode = 'P0001', hint = 'plan_limit:' || p_meter;
    end if;
end
$$;

create or replace function private.plan_guard_trigger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if tg_table_name = 'memberships' then
        if new.status = 'active' and (tg_op = 'INSERT' or old.status is distinct from 'active') then
            perform private.plan_check(new.institution_id, 'members');
        end if;
    elsif tg_table_name = 'leads' then
        if new.deleted_at is null and new.closed_at is null and new.merged_into is null and new.banked_at is null
           and not coalesce(new.is_demo, false) then
            perform private.plan_check(new.institution_id, 'open_leads');
        end if;
    elsif tg_table_name = 'branches' then
        if new.is_active and (tg_op = 'INSERT' or not old.is_active) then
            perform private.plan_check(new.institution_id, 'branches');
        end if;
    end if;
    return new;
end
$$;

create trigger memberships_plan_guard before insert or update of status on public.memberships
    for each row execute function private.plan_guard_trigger();
create trigger leads_plan_guard before insert on public.leads
    for each row execute function private.plan_guard_trigger();
create trigger branches_plan_guard before insert or update of is_active on public.branches
    for each row execute function private.plan_guard_trigger();

-- The app's Plan page (§8.5.2): plan, period, renewal and the meters.
create or replace function public.plan_status()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not (public.has_permission('billing.view') or public.has_permission('settings.manage')) then
        raise exception 'You can''t see the plan.' using errcode = '42501';
    end if;
    return (select jsonb_build_object(
        'plan', (select jsonb_build_object('key', p.key, 'name_en', p.name_en, 'name_bn', p.name_bn, 'version', v.version,
                     'price_monthly_bdt', v.price_monthly_bdt, 'price_yearly_bdt', v.price_yearly_bdt,
                     'period', s.period, 'renews_at', s.renews_at)
                 from public.subscriptions s join public.plan_versions v on v.id = s.plan_version_id join public.plans p on p.id = v.plan_id
                 where s.institution_id = inst),
        'status', i.status, 'trial_ends_at', i.trial_ends_at, 'paid_until', i.paid_until,
        'meters', private.plan_meters_of(inst))
        from public.institutions i where i.id = inst);
end
$$;

-- Daily: tell the owner and billing managers once a month when a meter passes 80 % and 100 %.
create or replace function private.plan_limits_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    r record;
    m jsonb;
    lvl integer;
    mon date := date_trunc('month', now() at time zone 'Asia/Dhaka')::date;
    n integer := 0;
    who uuid;
begin
    for r in select s.institution_id from public.subscriptions s join public.institutions i on i.id = s.institution_id
             where not i.is_practice and i.status not in ('deleted', 'deleting', 'suspended') loop
        for m in select * from jsonb_array_elements(private.plan_meters_of(r.institution_id)) loop
            lvl := case m ->> 'level' when 'full' then 100 when 'warn' then 80 end;
            continue when lvl is null;
            continue when exists (select 1 from public.plan_limit_notices where institution_id = r.institution_id
                                  and meter = m ->> 'meter' and level >= lvl and month = mon);
            insert into public.plan_limit_notices (institution_id, meter, level, month) values (r.institution_id, m ->> 'meter', lvl, mon);
            for who in select ms.user_id from public.memberships ms where ms.institution_id = r.institution_id and ms.status = 'active'
                         and ms.role_key = 'owner' loop
                perform private.notify_i18n(r.institution_id, who, 'plan_limit',
                    jsonb_build_object(
                        'en', jsonb_build_object('title', case lvl when 100 then '⛔ Plan limit reached' else '⚠️ Plan limit at 80 %' end,
                                                 'body', format('%s: %s of %s', m ->> 'meter', m ->> 'used', m ->> 'max')),
                        'bn', jsonb_build_object('title', case lvl when 100 then '⛔ প্ল্যানের সীমা শেষ' else '⚠️ প্ল্যানের সীমার ৮০%' end,
                                                 'body', format('%s: %s / %s', m ->> 'meter', m ->> 'used', m ->> 'max'))),
                    jsonb_build_object('route', '/plan'), 'plan_limit:' || (m ->> 'meter') || ':' || lvl || ':' || mon, lvl = 100);
                n := n + 1;
            end loop;
        end loop;
    end loop;
    return n;
end
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('plan-limits', '5 3 * * *', 'select private.plan_limits_tick()');
    end if;
end
$$;

-- Platform: plans and an institution's plan (§8.4.4 Billing, §8.2 item 4).
create or replace function public.platform_plans()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not (public.has_platform_permission('platform.plans') or public.has_platform_permission('platform.institutions.read')) then
        raise exception 'You don''t have permission to see plans.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'key', p.key, 'name_en', p.name_en, 'name_bn', p.name_bn,
                'public', p.public, 'version', v.version, 'version_id', v.id, 'price_monthly_bdt', v.price_monthly_bdt,
                'price_yearly_bdt', v.price_yearly_bdt, 'limits', v.limits, 'modules', v.modules,
                'subscribers', (select count(*) from public.subscriptions s join public.plan_versions pv on pv.id = s.plan_version_id
                                where pv.plan_id = p.id)) order by p.sort), '[]')
            from public.plans p
            cross join lateral (select * from public.plan_versions pv where pv.plan_id = p.id order by pv.version desc limit 1) v);
end
$$;

create or replace function public.platform_plan_save(p_key text, p_name_en text, p_name_bn text, p_public boolean,
    p_price_monthly numeric, p_price_yearly numeric, p_limits jsonb, p_modules text[])
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    pl public.plans;
    v integer;
    lim jsonb := '{}';
    k text;
begin
    if not public.has_platform_permission('platform.plans') then
        raise exception 'You don''t have permission to change plans.' using errcode = '42501';
    end if;
    -- keep known meters with a whole-number max (or none) and a mode
    foreach k in array private.plan_meters() loop
        continue when jsonb_typeof(p_limits -> k) is distinct from 'object';
        lim := lim || jsonb_build_object(k, jsonb_build_object(
            'max', case when (p_limits -> k ->> 'max') ~ '^\d{1,9}$' then (p_limits -> k ->> 'max')::int end,
            'mode', case when p_limits -> k ->> 'mode' = 'hard' then 'hard' else 'soft' end));
    end loop;
    insert into public.plans (key, name_en, name_bn, public) values (p_key, btrim(p_name_en), btrim(p_name_bn), coalesce(p_public, true))
    on conflict (key) do update set name_en = excluded.name_en, name_bn = excluded.name_bn, public = excluded.public
    returning * into pl;
    select coalesce(max(version), 0) + 1 into v from public.plan_versions where plan_id = pl.id;
    insert into public.plan_versions (plan_id, version, price_monthly_bdt, price_yearly_bdt, limits, modules, created_by)
    values (pl.id, v, p_price_monthly, p_price_yearly, lim,
            case when p_modules is null then null else array(select m from unnest(p_modules) m where exists (select 1 from public.modules x where x.key = m)) end,
            auth.uid());
    perform private.platform_audit_write('plan.save', null, null, null,
        jsonb_build_object('key', pl.key, 'version', v, 'limits', lim, 'monthly', p_price_monthly, 'yearly', p_price_yearly));
    return jsonb_build_object('key', pl.key, 'version', v);
end
$$;

-- Move an institution to the latest version of a plan; modules outside the plan become not allowed (§1.14).
create or replace function public.platform_set_plan(p_institution uuid, p_plan_key text, p_period text, p_reason text,
    p_renews_at timestamptz default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v public.plan_versions;
    before_ jsonb;
begin
    if not (public.has_platform_permission('platform.plans') or public.has_platform_permission('platform.billing')) then
        raise exception 'You don''t have permission to change an institution''s plan.' using errcode = '42501';
    end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then
        raise exception 'Write a reason.' using errcode = '22023';
    end if;
    select pv.* into v from public.plan_versions pv join public.plans p on p.id = pv.plan_id
    where p.key = p_plan_key order by pv.version desc limit 1;
    if v.id is null then
        raise exception 'Unknown plan.' using errcode = 'P0002';
    end if;
    select to_jsonb(s) into before_ from public.subscriptions s where s.institution_id = p_institution;
    insert into public.subscriptions (institution_id, plan_version_id, period, renews_at, changed_by)
    values (p_institution, v.id, case when p_period = 'yearly' then 'yearly' else 'monthly' end, p_renews_at, auth.uid())
    on conflict (institution_id) do update set plan_version_id = excluded.plan_version_id, period = excluded.period,
        renews_at = coalesce(excluded.renews_at, public.subscriptions.renews_at), changed_by = excluded.changed_by, changed_at = now();
    insert into public.institution_modules (institution_id, module_key, enabled, plan_allowed)
    select p_institution, m.key, m.default_on, v.modules is null or m.key = any (v.modules) or m.is_core
    from public.modules m
    on conflict (institution_id, module_key) do update set plan_allowed = excluded.plan_allowed;
    perform private.platform_audit_write('plan.set', p_institution, btrim(p_reason), before_,
        jsonb_build_object('plan', p_plan_key, 'version', v.version, 'period', p_period));
    perform private.config_version(p_institution, 'plan', 'plan', before_, jsonb_build_object('plan', p_plan_key, 'version', v.version));
    return jsonb_build_object('plan', p_plan_key, 'version', v.version, 'meters', private.plan_meters_of(p_institution));
end
$$;

create or replace function public.platform_institution_usage(p_institution uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.institutions.read') then
        raise exception 'You don''t have permission.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'plan', (select jsonb_build_object('key', p.key, 'name', p.name_en, 'version', v.version, 'period', s.period, 'renews_at', s.renews_at)
                 from public.subscriptions s join public.plan_versions v on v.id = s.plan_version_id join public.plans p on p.id = v.plan_id
                 where s.institution_id = p_institution),
        'meters', private.plan_meters_of(p_institution),
        'flags', private.flags_for(p_institution),
        'grants', (select coalesce(jsonb_agg(private.support_grant_json(g) order by g.requested_at desc), '[]')
                   from (select * from public.support_grants g where g.institution_id = p_institution order by requested_at desc limit 20) g));
end
$$;

-- ---------------------------------------------------------------------------
-- Feature flags (§8.2 item 5): off / some (a percent, stable per institution) / all, chosen institutions on or off,
-- and a kill switch that wins over everything.
-- ---------------------------------------------------------------------------

-- lint: platform-table feature_flags
create table public.feature_flags (
    key text primary key check (key ~ '^[a-z][a-z0-9_]{1,40}$'),
    description text not null default '' check (length(description) <= 300),
    state text not null default 'off' check (state in ('off', 'some', 'all')),
    percent integer not null default 0 check (percent between 0 and 100),
    killed boolean not null default false,
    updated_by uuid references auth.users (id) on delete set null,
    updated_at timestamptz not null default now()
);

-- lint: platform-table feature_flag_targets
create table public.feature_flag_targets (
    flag_key text not null references public.feature_flags (key) on delete cascade,
    target_institution uuid not null references public.institutions (id) on delete cascade,
    enabled boolean not null,
    primary key (flag_key, target_institution)
);
alter table public.feature_flags enable row level security;
alter table public.feature_flag_targets enable row level security;
revoke all on public.feature_flags, public.feature_flag_targets from anon, authenticated;

create or replace function private.flag_on(p_inst uuid, f public.feature_flags)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select not f.killed and coalesce(
        (select t.enabled from public.feature_flag_targets t where t.flag_key = f.key and t.target_institution = p_inst),
        case f.state when 'all' then true
                     when 'some' then p_inst is not null and ('x' || left(md5(f.key || ':' || p_inst::text), 8))::bit(32)::bigint % 100 < f.percent
                     else false end)
$$;

create or replace function private.flags_for(p_inst uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(jsonb_object_agg(f.key, private.flag_on(p_inst, f)), '{}') from public.feature_flags f
$$;

-- For the app at start: every flag and whether it is on here.
create or replace function public.my_feature_flags()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select private.flags_for(public.current_institution_id())
$$;

create or replace function public.platform_flags()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not (public.has_platform_permission('platform.flags') or public.has_platform_permission('platform.institutions.read')) then
        raise exception 'You don''t have permission to see flags.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(jsonb_build_object('key', f.key, 'description', f.description, 'state', f.state,
                'percent', f.percent, 'killed', f.killed, 'updated_at', f.updated_at,
                'targets', (select coalesce(jsonb_agg(jsonb_build_object('institution', t.target_institution, 'name', i.name,
                                'enabled', t.enabled) order by i.name), '[]')
                            from public.feature_flag_targets t join public.institutions i on i.id = t.target_institution
                            where t.flag_key = f.key)) order by f.key), '[]')
            from public.feature_flags f);
end
$$;

create or replace function public.platform_flag_save(p_key text, p_description text, p_state text, p_percent integer,
    p_killed boolean, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    before_ jsonb;
begin
    if not public.has_platform_permission('platform.flags') then
        raise exception 'You don''t have permission to change flags.' using errcode = '42501';
    end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then
        raise exception 'Write a reason.' using errcode = '22023';
    end if;
    select to_jsonb(f) into before_ from public.feature_flags f where key = p_key;
    insert into public.feature_flags (key, description, state, percent, killed, updated_by)
    values (p_key, coalesce(btrim(p_description), ''), coalesce(p_state, 'off'), coalesce(p_percent, 0), coalesce(p_killed, false), auth.uid())
    on conflict (key) do update set description = excluded.description, state = excluded.state, percent = excluded.percent,
        killed = excluded.killed, updated_by = excluded.updated_by, updated_at = now();
    perform private.platform_audit_write('flag.save', null, btrim(p_reason), before_,
        (select to_jsonb(f) from public.feature_flags f where key = p_key));
end
$$;

-- On or off for one institution; null removes the override.
create or replace function public.platform_flag_target(p_key text, p_institution uuid, p_enabled boolean, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.flags') then
        raise exception 'You don''t have permission to change flags.' using errcode = '42501';
    end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then
        raise exception 'Write a reason.' using errcode = '22023';
    end if;
    if p_enabled is null then
        delete from public.feature_flag_targets where flag_key = p_key and target_institution = p_institution;
    else
        insert into public.feature_flag_targets (flag_key, target_institution, enabled) values (p_key, p_institution, p_enabled)
        on conflict (flag_key, target_institution) do update set enabled = excluded.enabled;
    end if;
    perform private.platform_audit_write('flag.target', p_institution, btrim(p_reason), null,
        jsonb_build_object('flag', p_key, 'enabled', p_enabled));
end
$$;

-- ---------------------------------------------------------------------------
-- Support mode (§8.2 item 6, §8.4.6): platform support asks; the owner allows for a set time; while it lasts support
-- can read the setup and, with "fix", change it. Everything is in the platform audit and the institution's audit log.
-- ---------------------------------------------------------------------------

create table public.support_grants (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    requested_by uuid references auth.users (id) on delete set null,
    purpose text not null check (length(btrim(purpose)) between 3 and 300),
    access text not null default 'view' check (access in ('view', 'fix')),
    act_as_role text not null default 'admin',
    hours integer not null default 4 check (hours in (1, 4, 24)),
    topic_id uuid references public.feedback (id) on delete set null,
    status text not null default 'requested' check (status in ('requested', 'allowed', 'denied', 'ended')),
    requested_at timestamptz not null default now(),
    decided_by uuid references auth.users (id) on delete set null,
    decided_at timestamptz,
    ends_at timestamptz,
    ended_by uuid references auth.users (id) on delete set null
);
create index support_grants_inst_idx on public.support_grants (institution_id, requested_at desc);
alter table public.support_grants enable row level security;
revoke all on public.support_grants from anon, authenticated;
create policy support_grants_select on public.support_grants for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.current_role_key()) = 'owner');
grant select on public.support_grants to authenticated;

-- requested → expired after 24 h unanswered; allowed → expired at ends_at.
create or replace function private.support_grant_state(g public.support_grants)
returns text
language sql
stable
set search_path = ''
as $$
    select case
        when g.status = 'requested' and g.requested_at < now() - interval '24 hours' then 'expired'
        when g.status = 'allowed' and g.ends_at <= now() then 'expired'
        when g.status = 'allowed' then 'active'
        else g.status end
$$;

create or replace function private.support_grant_json(g public.support_grants)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', g.id, 'purpose', g.purpose, 'access', g.access, 'act_as_role', g.act_as_role, 'hours', g.hours,
        'state', private.support_grant_state(g), 'requested_by', private.person_name(g.requested_by), 'requested_at', g.requested_at,
        'decided_by', private.person_name(g.decided_by), 'decided_at', g.decided_at, 'ends_at', g.ends_at,
        'institution', (select i.name from public.institutions i where i.id = g.institution_id))
$$;

create or replace function public.platform_support_request(p_institution uuid, p_purpose text, p_access text default 'view',
    p_role text default 'admin', p_hours integer default 4, p_topic uuid default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    g public.support_grants;
    who uuid;
begin
    if not public.has_platform_permission('platform.support') then
        raise exception 'You don''t have permission to ask for support access.' using errcode = '42501';
    end if;
    if p_role = 'owner' or not exists (select 1 from public.roles where institution_id = p_institution and key = p_role) then
        raise exception 'Choose a role other than Super Admin.' using errcode = '22023';
    end if;
    insert into public.support_grants (institution_id, requested_by, purpose, access, act_as_role, hours, topic_id)
    values (p_institution, auth.uid(), btrim(coalesce(p_purpose, '')), coalesce(p_access, 'view'), p_role, coalesce(p_hours, 4), p_topic)
    returning * into g;
    for who in select ms.user_id from public.memberships ms where ms.institution_id = p_institution and ms.status = 'active' and ms.role_key = 'owner' loop
        perform private.notify_i18n(p_institution, who, 'support_access',
            jsonb_build_object(
                'en', jsonb_build_object('title', '🛟 Platform support asks for access', 'body',
                    format('%s · %s for %s h: %s', case g.access when 'fix' then 'View and fix settings' else 'View only' end, g.act_as_role, g.hours, g.purpose)),
                'bn', jsonb_build_object('title', '🛟 প্ল্যাটফর্ম সাপোর্ট অ্যাক্সেস চাইছে', 'body',
                    format('%s · %s, %s ঘণ্টা: %s', case g.access when 'fix' then 'দেখা ও সেটিং ঠিক করা' else 'শুধু দেখা' end, g.act_as_role, g.hours, g.purpose))),
            jsonb_build_object('route', '/support-access'), 'support_access:' || g.id, true);
    end loop;
    perform private.platform_audit_write('support.request', p_institution, g.purpose, null, private.support_grant_json(g));
    return g.id;
end
$$;

-- The owner's list (More → Support access).
create or replace function public.support_grants_list()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or public.current_role_key() is distinct from 'owner' then
        raise exception 'Only the Super Admin can answer support access requests.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(private.support_grant_json(g) order by g.requested_at desc), '[]')
            from (select * from public.support_grants where institution_id = inst order by requested_at desc limit 30) g);
end
$$;

create or replace function public.support_grant_answer(p_id uuid, p_allow boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    g public.support_grants;
begin
    if inst is null or public.current_role_key() is distinct from 'owner' then
        raise exception 'Only the Super Admin can answer support access requests.' using errcode = '42501';
    end if;
    select * into g from public.support_grants where id = p_id and institution_id = inst for update;
    if not found or private.support_grant_state(g) <> 'requested' then
        raise exception 'This request is no longer waiting.' using errcode = '55000';
    end if;
    update public.support_grants set status = case when p_allow then 'allowed' else 'denied' end, decided_by = auth.uid(),
        decided_at = now(), ends_at = case when p_allow then now() + make_interval(hours => g.hours) end
    where id = g.id returning * into g;
    perform private.audit(inst, case when p_allow then 'support.allowed' else 'support.denied' end, 'support_grant', g.id::text,
        null, private.support_grant_json(g));
    perform private.platform_audit_write(case when p_allow then 'support.allowed' else 'support.denied' end, inst, null, null,
        private.support_grant_json(g));
    return private.support_grant_json(g);
end
$$;

-- The owner ends it early, or support says it is done.
create or replace function public.support_grant_end(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    g public.support_grants;
begin
    select * into g from public.support_grants where id = p_id for update;
    if not found or not ((g.institution_id = public.current_institution_id() and public.current_role_key() = 'owner')
                         or (public.has_platform_permission('platform.support') and g.requested_by = auth.uid())) then
        raise exception 'That access is not yours to end.' using errcode = '42501';
    end if;
    if private.support_grant_state(g) not in ('active', 'requested') then
        return;
    end if;
    update public.support_grants set status = 'ended', ended_by = auth.uid(), ends_at = least(coalesce(ends_at, now()), now())
    where id = g.id returning * into g;
    perform private.audit(g.institution_id, 'support.ended', 'support_grant', g.id::text, null, private.support_grant_json(g));
    perform private.platform_audit_write('support.ended', g.institution_id, null, null, private.support_grant_json(g));
end
$$;

-- For every member: "Platform support is viewing your institution until 15:30." (null when nobody is).
create or replace function public.support_banner()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', g.id, 'ends_at', g.ends_at, 'access', g.access, 'by', private.person_name(g.requested_by),
        'can_end', public.current_role_key() = 'owner')
    from public.support_grants g
    where g.institution_id = public.current_institution_id() and g.status = 'allowed' and g.ends_at > now()
    order by g.ends_at desc limit 1
$$;

-- The active grant this platform admin holds on the institution, with at least [p_access].
create or replace function private.support_grant_require(p_inst uuid, p_access text)
returns public.support_grants
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    g public.support_grants;
begin
    if not public.has_platform_permission('platform.support') then
        raise exception 'You don''t have permission.' using errcode = '42501';
    end if;
    select * into g from public.support_grants
    where institution_id = p_inst and status = 'allowed' and ends_at > now() and (p_access = 'view' or access = 'fix')
    order by ends_at desc limit 1;
    if not found then
        raise exception 'There is no active support access for this institution.' using errcode = '42501';
    end if;
    return g;
end
$$;

-- Support view: the institution's setup as its parts (no leads, people or secrets). Every read is logged.
create or replace function public.platform_support_config(p_institution uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    g public.support_grants := private.support_grant_require(p_institution, 'view');
begin
    perform private.audit(p_institution, 'support.viewed', 'support_grant', g.id::text, null,
        jsonb_build_object('by', private.person_name(auth.uid()), 'what', 'setup'));
    perform private.platform_audit_write('support.view', p_institution, null, null, jsonb_build_object('grant', g.id, 'what', 'setup'));
    return jsonb_build_object('grant', private.support_grant_json(g), 'config', private.pack_export(p_institution),
        'meters', private.plan_meters_of(p_institution));
end
$$;

-- Support fix: change rows of one part (overwrite; nothing is deleted), as one config version by the platform.
create or replace function public.platform_support_fix(p_institution uuid, p_part text, p_rows jsonb, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    g public.support_grants := private.support_grant_require(p_institution, 'fix');
    res jsonb;
begin
    if length(btrim(coalesce(p_reason, ''))) < 3 then
        raise exception 'Write a reason.' using errcode = '22023';
    end if;
    if not exists (select 1 from private.pack_parts() x where x.part = p_part) or jsonb_typeof(p_rows) <> 'array' then
        raise exception 'Unknown part.' using errcode = '22023';
    end if;
    res := private.pack_apply_versioned(p_institution, jsonb_build_object('format', 1, 'parts', jsonb_build_object(p_part, p_rows)),
        true, array[p_part], left('Support: ' || btrim(p_reason), 120), true);
    perform private.audit(p_institution, 'support.changed', 'support_grant', g.id::text, null,
        jsonb_build_object('by', private.person_name(auth.uid()), 'part', p_part, 'reason', btrim(p_reason)) || res);
    perform private.platform_audit_write('support.fix', p_institution, btrim(p_reason), null,
        jsonb_build_object('grant', g.id, 'part', p_part) || res);
    return res;
end
$$;

revoke execute on function public.plan_status(), public.platform_plans(),
    public.platform_plan_save(text, text, text, boolean, numeric, numeric, jsonb, text[]),
    public.platform_set_plan(uuid, text, text, text, timestamptz), public.platform_institution_usage(uuid),
    public.my_feature_flags(), public.platform_flags(), public.platform_flag_save(text, text, text, integer, boolean, text),
    public.platform_flag_target(text, uuid, boolean, text),
    public.platform_support_request(uuid, text, text, text, integer, uuid), public.support_grants_list(),
    public.support_grant_answer(uuid, boolean), public.support_grant_end(uuid), public.support_banner(),
    public.platform_support_config(uuid), public.platform_support_fix(uuid, text, jsonb, text)
    from public, anon;
grant execute on function public.plan_status(), public.platform_plans(),
    public.platform_plan_save(text, text, text, boolean, numeric, numeric, jsonb, text[]),
    public.platform_set_plan(uuid, text, text, text, timestamptz), public.platform_institution_usage(uuid),
    public.my_feature_flags(), public.platform_flags(), public.platform_flag_save(text, text, text, integer, boolean, text),
    public.platform_flag_target(text, uuid, boolean, text),
    public.platform_support_request(uuid, text, text, text, integer, uuid), public.support_grants_list(),
    public.support_grant_answer(uuid, boolean), public.support_grant_end(uuid), public.support_banner(),
    public.platform_support_config(uuid), public.platform_support_fix(uuid, text, jsonb, text)
    to authenticated;
