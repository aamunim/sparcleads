-- 8-E: platform console screens: dashboard, announcements with targeting, the platform audit log and platform admins
-- (§8.4.2, §8.4.7, §8.4.9, §8.4.10). D214.

insert into public.notification_kinds (key, group_key, switchable, sort, title_en, title_bn) values
    ('announcement', 'system', false, 260, 'Announcements', 'ঘোষণা')
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- Dashboard (§8.4.2): live aggregates only, never applicants' details.
-- ---------------------------------------------------------------------------

create or replace function public.platform_dashboard(p_days integer default 30)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    since timestamptz := now() - make_interval(days => least(greatest(coalesce(p_days, 30), 1), 366));
    cron_failures jsonb := '[]';
begin
    if not public.has_platform_permission('platform.institutions.read') then
        raise exception 'You don''t have permission.' using errcode = '42501';
    end if;
    if to_regclass('cron.job_run_details') is not null then
        execute $q$select coalesce(jsonb_agg(jsonb_build_object('job', j.jobname, 'failures', x.n) order by x.n desc), '[]')
                  from (select jobid, count(*) as n from cron.job_run_details
                        where status = 'failed' and start_time > now() - interval '24 hours' group by jobid) x
                  join cron.job j on j.jobid = x.jobid$q$ into cron_failures;
    end if;
    return jsonb_build_object(
        'days', extract(day from now() - since)::int,
        'institutions', (select jsonb_build_object(
                'total', count(*) filter (where status <> 'deleted'),
                'by_status', coalesce(jsonb_object_agg(status, n) filter (where status is not null), '{}'),
                'new', sum(new_n),
                'trials_ending', sum(ending_n))
            from (select status, count(*) as n, count(*) filter (where created_at >= since) as new_n,
                         count(*) filter (where status = 'trial' and trial_ends_at between now() and now() + interval '7 days') as ending_n
                  from public.institutions where not is_practice group by status) s),
        'revenue', (select jsonb_build_object(
                'mrr', coalesce(round(sum(case when s.period = 'yearly' then coalesce(v.price_yearly_bdt, 0) / 12
                                               else coalesce(v.price_monthly_bdt, 0) end)), 0),
                'paying', count(*))
            from public.subscriptions s join public.plan_versions v on v.id = s.plan_version_id
            join public.institutions i on i.id = s.institution_id
            where i.status in ('active', 'past_due', 'grace') and not i.is_practice),
        'usage', jsonb_build_object(
            'dau', (select count(distinct user_id) from public.app_sessions where last_seen_at > now() - interval '1 day'),
            'wau', (select count(distinct user_id) from public.app_sessions where last_seen_at > now() - interval '7 days'),
            'mau', (select count(distinct user_id) from public.app_sessions where last_seen_at > now() - interval '30 days'),
            'leads', (select count(*) from public.leads l where l.created_at >= since and not l.is_demo),
            'admissions', (select count(*) from public.leads l where l.admitted_at >= since and not l.is_demo),
            'sms', (select count(*) from public.message_ledger m where m.channel = 'sms' and m.status = 'sent' and m.created_at >= since),
            'ai_runs', (select coalesce(sum(runs), 0) from public.ai_usage_daily where day >= since::date),
            'ai_cost_usd', (select coalesce(round(sum(cost_usd), 2), 0) from public.ai_usage_daily where day >= since::date)),
        'health', jsonb_build_object(
            'cron_failures', cron_failures,
            'open_crashes', (select count(*) from public.crash_reports where status = 'open'),
            'open_topics', (select count(*) from public.feedback where status in ('new', 'seen', 'working')),
            'dead_webhooks_24h', (select count(*) from public.webhook_deliveries where status = 'dead' and done_at > now() - interval '24 hours'),
            'sms_failed', (select count(*) from public.message_ledger m where m.channel = 'sms' and m.status = 'failed' and m.created_at >= since)),
        'daily', (select coalesce(jsonb_agg(jsonb_build_object('day', d::date, 'institutions',
                    (select count(*) from public.institutions i where not i.is_practice and i.created_at >= d and i.created_at < d + interval '1 day'),
                    'leads', (select count(*) from public.leads l where not l.is_demo and l.created_at >= d and l.created_at < d + interval '1 day'))
                  order by d), '[]')
            from generate_series(date_trunc('day', since at time zone 'Asia/Dhaka') at time zone 'Asia/Dhaka', now(), interval '1 day') d)
    );
end
$$;

-- ---------------------------------------------------------------------------
-- Announcements (§8.4.7). audience: {plans: [key], statuses: [status], institutions: [id], roles: [role key],
-- below_version: "1.6.0"}; an empty list means everyone.
-- ---------------------------------------------------------------------------

-- lint: platform-table announcements
create table public.announcements (
    id uuid primary key default gen_random_uuid(),
    title_en text not null check (length(btrim(title_en)) between 1 and 80),
    title_bn text not null check (length(btrim(title_bn)) between 1 and 80),
    body_en text not null default '' check (length(body_en) <= 500),
    body_bn text not null default '' check (length(body_bn) <= 500),
    severity text not null default 'info' check (severity in ('info', 'warning', 'critical')),
    button_label text check (length(button_label) <= 20),
    button_url text check (length(button_url) <= 300),
    audience jsonb not null default '{}',
    push boolean not null default false,
    pushed_at timestamptz,
    starts_at timestamptz not null default now(),
    ends_at timestamptz,
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    check (ends_at is null or ends_at > starts_at)
);
create index announcements_live_idx on public.announcements (starts_at, ends_at);

-- lint: platform-table announcement_reads
create table public.announcement_reads (
    announcement_id uuid not null references public.announcements (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    seen_at timestamptz not null default now(),
    dismissed_at timestamptz,
    primary key (announcement_id, user_id)
);

alter table public.announcements enable row level security;
alter table public.announcement_reads enable row level security;
revoke all on public.announcements, public.announcement_reads from anon, authenticated;

-- "1.10.2" < "1.9" is false: compares number by number.
create or replace function private.version_below(p_version text, p_limit text)
returns boolean
language sql
immutable
set search_path = ''
as $$
    select case when nullif(p_limit, '') is null then true
                when p_version !~ '^\d+(\.\d+)*' then false
                else (select array_agg(x::int order by i) from unnest(string_to_array(substring(p_version from '^\d+(?:\.\d+)*'), '.'))
                         with ordinality as t(x, i))
                   < (select array_agg(x::int order by i) from unnest(string_to_array(substring(p_limit from '^\d+(?:\.\d+)*'), '.'))
                         with ordinality as t(x, i))
           end
$$;

-- Whether an announcement is for this institution (and role, when given).
create or replace function private.announcement_for(p_audience jsonb, p_institution uuid, p_role text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1 from public.institutions i
        left join public.subscriptions s on s.institution_id = i.id
        left join public.plan_versions v on v.id = s.plan_version_id
        left join public.plans p on p.id = v.plan_id
        where i.id = p_institution and not i.is_practice
          and (jsonb_array_length(coalesce(p_audience -> 'plans', '[]')) = 0 or p_audience -> 'plans' ? coalesce(p.key, 'none'))
          and (jsonb_array_length(coalesce(p_audience -> 'statuses', '[]')) = 0 or p_audience -> 'statuses' ? i.status)
          and (jsonb_array_length(coalesce(p_audience -> 'institutions', '[]')) = 0 or p_audience -> 'institutions' ? i.id::text)
          and (p_role is null or jsonb_array_length(coalesce(p_audience -> 'roles', '[]')) = 0 or p_audience -> 'roles' ? p_role))
$$;

create or replace function private.announcement_json(a public.announcements)
returns jsonb
language sql
stable
set search_path = ''
as $$
    select jsonb_build_object('id', a.id, 'title_en', a.title_en, 'title_bn', a.title_bn, 'body_en', a.body_en, 'body_bn', a.body_bn,
        'severity', a.severity, 'button_label', a.button_label, 'button_url', a.button_url, 'audience', a.audience, 'push', a.push,
        'starts_at', a.starts_at, 'ends_at', a.ends_at,
        'state', case when a.starts_at > now() then 'scheduled' when a.ends_at is not null and a.ends_at <= now() then 'ended' else 'live' end)
$$;

-- The app: live announcements for me here; marks them seen. Critical ones can't be dismissed.
create or replace function public.my_announcements(p_app_version text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    out jsonb;
begin
    if inst is null then
        return '[]';
    end if;
    select coalesce(jsonb_agg(private.announcement_json(a) order by
               case a.severity when 'critical' then 0 when 'warning' then 1 else 2 end, a.starts_at desc), '[]')
    into out
    from public.announcements a
    where a.starts_at <= now() and (a.ends_at is null or a.ends_at > now())
      and private.announcement_for(a.audience, inst, public.current_role_key())
      and (p_app_version is null or private.version_below(p_app_version, a.audience ->> 'below_version'))
      and (a.audience ->> 'below_version' is null or p_app_version is not null)
      and not exists (select 1 from public.announcement_reads r where r.announcement_id = a.id and r.user_id = auth.uid()
                      and r.dismissed_at is not null and a.severity <> 'critical');
    insert into public.announcement_reads (announcement_id, user_id)
    select (e ->> 'id')::uuid, auth.uid() from jsonb_array_elements(out) e
    on conflict do nothing;
    return out;
end
$$;

create or replace function public.announcement_dismiss(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if exists (select 1 from public.announcements where id = p_id and severity = 'critical') then
        raise exception 'This announcement can''t be dismissed.' using errcode = '22023';
    end if;
    insert into public.announcement_reads (announcement_id, user_id, dismissed_at)
    select id, auth.uid(), now() from public.announcements where id = p_id
    on conflict (announcement_id, user_id) do update set dismissed_at = now();
end
$$;

-- How many institutions and people an audience reaches.
create or replace function public.platform_announcement_audience(p_audience jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.announce') then
        raise exception 'You don''t have permission to send announcements.' using errcode = '42501';
    end if;
    return (select jsonb_build_object('institutions', count(distinct i.id), 'people', count(m.user_id))
            from public.institutions i
            left join public.memberships m on m.institution_id = i.id and m.status = 'active'
                and (jsonb_array_length(coalesce(p_audience -> 'roles', '[]')) = 0 or p_audience -> 'roles' ? m.role_key)
            where i.status not in ('deleted', 'pending_deletion') and private.announcement_for(coalesce(p_audience, '{}'), i.id, null));
end
$$;

create or replace function public.platform_announcements()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.announce') then
        raise exception 'You don''t have permission to send announcements.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(private.announcement_json(a) || jsonb_build_object(
                'seen', (select count(*) from public.announcement_reads r where r.announcement_id = a.id),
                'dismissed', (select count(*) from public.announcement_reads r where r.announcement_id = a.id and r.dismissed_at is not null),
                'by', private.person_name(a.created_by)) order by a.starts_at desc), '[]')
            from public.announcements a);
end
$$;

create or replace function public.platform_announcement_save(p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    a public.announcements;
    aud jsonb;
    v_url text := nullif(btrim(coalesce(p ->> 'button_url', '')), '');
begin
    if not public.has_platform_permission('platform.announce') then
        raise exception 'You don''t have permission to send announcements.' using errcode = '42501';
    end if;
    if v_url is not null and v_url !~ '^(https://\S+|/[a-z0-9/_-]*)$' then
        raise exception 'The button goes to an https:// address or an app route like /plan.' using errcode = '22023';
    end if;
    aud := jsonb_strip_nulls(jsonb_build_object(
        'plans', case when jsonb_typeof(p #> '{audience,plans}') = 'array' then p #> '{audience,plans}' end,
        'statuses', case when jsonb_typeof(p #> '{audience,statuses}') = 'array' then p #> '{audience,statuses}' end,
        'institutions', case when jsonb_typeof(p #> '{audience,institutions}') = 'array' then p #> '{audience,institutions}' end,
        'roles', case when jsonb_typeof(p #> '{audience,roles}') = 'array' then p #> '{audience,roles}' end,
        'below_version', nullif(btrim(coalesce(p #>> '{audience,below_version}', '')), '')));
    if p_id is null then
        insert into public.announcements (title_en, title_bn, body_en, body_bn, severity, button_label, button_url, audience, push,
            starts_at, ends_at, created_by)
        values (btrim(p ->> 'title_en'), btrim(p ->> 'title_bn'), coalesce(p ->> 'body_en', ''), coalesce(p ->> 'body_bn', ''),
            coalesce(p ->> 'severity', 'info'), nullif(btrim(coalesce(p ->> 'button_label', '')), ''), v_url, aud,
            coalesce((p ->> 'push')::boolean, false), coalesce((p ->> 'starts_at')::timestamptz, now()), (p ->> 'ends_at')::timestamptz,
            auth.uid())
        returning * into a;
    else
        update public.announcements set title_en = btrim(p ->> 'title_en'), title_bn = btrim(p ->> 'title_bn'),
            body_en = coalesce(p ->> 'body_en', ''), body_bn = coalesce(p ->> 'body_bn', ''), severity = coalesce(p ->> 'severity', 'info'),
            button_label = nullif(btrim(coalesce(p ->> 'button_label', '')), ''), button_url = v_url, audience = aud,
            push = coalesce((p ->> 'push')::boolean, false), starts_at = coalesce((p ->> 'starts_at')::timestamptz, starts_at),
            ends_at = (p ->> 'ends_at')::timestamptz, updated_at = now()
        where id = p_id returning * into a;
        if a.id is null then
            raise exception 'Announcement not found.' using errcode = 'P0002';
        end if;
    end if;
    perform private.platform_audit_write('announcement.save', null, null, null, private.announcement_json(a));
    return a.id;
end
$$;

create or replace function public.platform_announcement_end(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.announce') then
        raise exception 'You don''t have permission to send announcements.' using errcode = '42501';
    end if;
    update public.announcements set starts_at = least(starts_at, now() - interval '1 second'), ends_at = now(), updated_at = now()
    where id = p_id;
    perform private.platform_audit_write('announcement.end', null, null, null, jsonb_build_object('id', p_id));
end
$$;

-- Push once at the start (kind announcement); quiet hours apply unless it is critical (notify_i18n's urgent flag).
create or replace function private.announcements_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    a public.announcements;
    m record;
    n integer := 0;
begin
    for a in select * from public.announcements where push and pushed_at is null and starts_at <= now()
             and (ends_at is null or ends_at > now()) loop
        update public.announcements set pushed_at = now() where id = a.id;
        for m in select ms.institution_id, ms.user_id from public.memberships ms
                 join public.institutions i on i.id = ms.institution_id
                 where ms.status = 'active' and i.status not in ('deleted', 'pending_deletion', 'suspended')
                   and private.announcement_for(a.audience, ms.institution_id, ms.role_key) loop
            perform private.notify_i18n(m.institution_id, m.user_id, 'announcement', jsonb_build_object(
                'en', jsonb_build_object('title', a.title_en, 'body', left(a.body_en, 200)),
                'bn', jsonb_build_object('title', a.title_bn, 'body', left(a.body_bn, 200))),
                jsonb_build_object('route', coalesce(case when a.button_url like '/%' then a.button_url end, '/')),
                'announcement:' || a.id, a.severity = 'critical');
            n := n + 1;
        end loop;
    end loop;
    return n;
end
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('announcements-push', '*/5 * * * *', 'select private.announcements_tick()');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Platform audit log (§8.4.9): filter by admin, action, institution and dates; newest first, 50 at a time.
-- ---------------------------------------------------------------------------

create or replace function public.platform_audit_list(
    p_actor uuid default null, p_action text default null, p_institution uuid default null,
    p_from date default null, p_to date default null, p_before bigint default null, p_limit integer default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.audit') then
        raise exception 'You don''t have permission to read the audit log.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(jsonb_build_object('id', x.id, 'at', x.at, 'action', x.action, 'actor_id', x.actor_id,
                'actor', coalesce(pa.full_name, private.person_name(x.actor_id)), 'institution_id', x.target_institution_id,
                'institution', i.name, 'reason', x.reason, 'before', x.before, 'after', x.after) order by x.id desc), '[]')
            from (select * from public.platform_audit a
                  where (p_actor is null or a.actor_id = p_actor)
                    and (nullif(p_action, '') is null or a.action like p_action || '%')
                    and (p_institution is null or a.target_institution_id = p_institution)
                    and (p_from is null or a.at >= (p_from::timestamp at time zone 'Asia/Dhaka'))
                    and (p_to is null or a.at < ((p_to + 1)::timestamp at time zone 'Asia/Dhaka'))
                    and (p_before is null or a.id < p_before)
                  order by a.id desc limit least(greatest(coalesce(p_limit, 50), 1), 1000)) x
            left join public.platform_admins pa on pa.user_id = x.actor_id
            left join public.institutions i on i.id = x.target_institution_id);
end
$$;

-- ---------------------------------------------------------------------------
-- Platform admins (§8.4.10): list, add by email (they must have signed up), change role, remove.
-- Not your own role; the last Platform owner stays.
-- ---------------------------------------------------------------------------

create or replace function public.platform_admins_list()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.admins') then
        raise exception 'You don''t have permission to manage platform admins.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(jsonb_build_object('user_id', a.user_id, 'email', u.email,
                'name', coalesce(a.full_name, private.person_name(a.user_id)), 'role', a.role, 'since', a.created_at,
                'last_sign_in_at', u.last_sign_in_at, 'me', a.user_id = auth.uid()) order by a.created_at), '[]')
            from public.platform_admins a join auth.users u on u.id = a.user_id);
end
$$;

create or replace function public.platform_admin_set(p_email text, p_role text, p_name text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    uid uuid;
    old_role text;
begin
    if not public.has_platform_permission('platform.admins') then
        raise exception 'You don''t have permission to manage platform admins.' using errcode = '42501';
    end if;
    if p_role not in ('owner', 'billing', 'support', 'engineer', 'read_only') then
        raise exception 'Unknown role.' using errcode = '22023';
    end if;
    select id into uid from auth.users where lower(email) = lower(btrim(p_email));
    if uid is null then
        raise exception 'No account with that email. They need to sign up first.' using errcode = 'P0002';
    end if;
    if uid = auth.uid() then
        raise exception 'You can''t change your own role.' using errcode = '22023';
    end if;
    select role into old_role from public.platform_admins where user_id = uid;
    if old_role = 'owner' and p_role <> 'owner'
       and (select count(*) from public.platform_admins where role = 'owner') <= 1 then
        raise exception 'Keep at least one Platform owner.' using errcode = '22023';
    end if;
    insert into public.platform_admins (user_id, role, full_name) values (uid, p_role, nullif(btrim(p_name), ''))
    on conflict (user_id) do update set role = excluded.role, full_name = coalesce(excluded.full_name, public.platform_admins.full_name);
    perform private.platform_audit_write('admin.set', null, null,
        case when old_role is not null then jsonb_build_object('role', old_role) end,
        jsonb_build_object('user_id', uid, 'email', lower(btrim(p_email)), 'role', p_role));
    return uid;
end
$$;

create or replace function public.platform_admin_remove(p_user uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    old_role text;
begin
    if not public.has_platform_permission('platform.admins') then
        raise exception 'You don''t have permission to manage platform admins.' using errcode = '42501';
    end if;
    if p_user = auth.uid() then
        raise exception 'You can''t remove yourself.' using errcode = '22023';
    end if;
    select role into old_role from public.platform_admins where user_id = p_user;
    if old_role = 'owner' and (select count(*) from public.platform_admins where role = 'owner') <= 1 then
        raise exception 'Keep at least one Platform owner.' using errcode = '22023';
    end if;
    delete from public.platform_admins where user_id = p_user;
    perform private.platform_audit_write('admin.remove', null, null, jsonb_build_object('user_id', p_user, 'role', old_role), null);
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke all on function private.version_below(text, text), private.announcement_for(jsonb, uuid, text),
    private.announcement_json(public.announcements), private.announcements_tick() from public, anon, authenticated;
revoke all on function public.platform_dashboard(integer), public.my_announcements(text), public.announcement_dismiss(uuid),
    public.platform_announcement_audience(jsonb), public.platform_announcements(), public.platform_announcement_save(uuid, jsonb),
    public.platform_announcement_end(uuid), public.platform_audit_list(uuid, text, uuid, date, date, bigint, integer),
    public.platform_admins_list(), public.platform_admin_set(text, text, text), public.platform_admin_remove(uuid)
    from public, anon;
grant execute on function public.platform_dashboard(integer), public.my_announcements(text), public.announcement_dismiss(uuid),
    public.platform_announcement_audience(jsonb), public.platform_announcements(), public.platform_announcement_save(uuid, jsonb),
    public.platform_announcement_end(uuid), public.platform_audit_list(uuid, text, uuid, date, date, bigint, integer),
    public.platform_admins_list(), public.platform_admin_set(text, text, text), public.platform_admin_remove(uuid)
    to authenticated;
