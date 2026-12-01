-- 1-E1: notifications and push (spec §1.15 with its SaaS/FCM additions, §1.16, §1.18, §0.4 additions):
-- the kinds catalogue, notify() with quiet hours and dedupe, the inbox RPCs, devices and FCM tokens,
-- and the dispatch path: cron → Edge Function `push-send` → FCM HTTP v1.

-- ---------------------------------------------------------------------------
-- Kinds (§1.15 §3.3, §1.16, §1.18 and additions). Out of scope: payment (installments),
-- docready, website_youtube, admission_returned.
-- ---------------------------------------------------------------------------

-- lint: platform-table notification_kinds
create table public.notification_kinds (
    key text primary key check (key ~ '^[a-z][a-z0-9_]{1,39}$'),
    group_key text not null check (group_key in ('leads', 'handover', 'admission', 'system')),
    switchable boolean not null default true,
    sort integer not null,
    title_en text not null,
    title_bn text not null
);
alter table public.notification_kinds enable row level security;
-- lint: platform-policy notification_kinds_select
create policy notification_kinds_select on public.notification_kinds for select to authenticated using (true);

insert into public.notification_kinds (key, group_key, switchable, sort, title_en, title_bn) values
    ('assigned', 'leads', true, 10, 'Lead given to you', 'আপনাকে লিড দেওয়া হয়েছে'),
    ('handover', 'handover', true, 20, 'Hand over tasks', 'হ্যান্ড ওভারের কাজ'),
    ('follow_up', 'leads', true, 30, 'Next call', 'পরের কল'),
    ('visit', 'leads', true, 40, 'Campus visits', 'ক্যাম্পাস ভিজিট'),
    ('auto_assigned', 'leads', true, 50, 'New lead for you', 'আপনার জন্য নতুন লিড'),
    ('speed_to_lead', 'leads', true, 60, 'New lead not called', 'নতুন লিডে কল হয়নি'),
    ('outcome', 'leads', true, 70, 'Admitted / Not now', 'ভর্তি / এখন না'),
    ('lead_admitted', 'admission', true, 80, 'Lead admitted', 'লিড ভর্তি হয়েছে'),
    ('admission_steps', 'admission', true, 90, 'Admission steps', 'ভর্তির ধাপ'),
    ('admission_to_check', 'admission', true, 100, 'Admission to check', 'যাচাইয়ের জন্য ভর্তি'),
    ('lead_merged', 'leads', true, 110, 'Leads merged', 'লিড একত্র করা হয়েছে'),
    ('lead_deferred', 'leads', true, 120, 'Lead moved to next year', 'লিড পরের বছরে গেছে'),
    ('signup', 'system', true, 130, 'New join request', 'যোগ দেওয়ার নতুন অনুরোধ'),
    ('sync_nudge', 'leads', true, 140, 'Turn on call sync', 'কল সিঙ্ক চালু করুন'),
    ('missed_call', 'leads', true, 150, 'Missed call from a lead', 'লিডের মিসড কল'),
    ('discount', 'admission', true, 160, 'Discounts', 'ছাড়'),
    ('leaderboard', 'system', true, 170, 'Leaderboard', 'লিডারবোর্ড'),
    ('scorecard', 'system', true, 180, 'Weekly scorecard', 'সাপ্তাহিক স্কোরকার্ড'),
    ('referral', 'system', true, 190, 'Referrals', 'রেফারেল'),
    ('support_reply', 'system', true, 200, 'Support replies', 'সাপোর্টের উত্তর'),
    ('supervisor', 'system', true, 210, 'Supervisor', 'সুপারভাইজার'),
    ('opt_out', 'system', true, 220, 'Message opt-outs', 'মেসেজ বন্ধের অনুরোধ'),
    ('export', 'system', true, 230, 'Exports ready', 'এক্সপোর্ট তৈরি'),
    ('form_held', 'system', true, 240, 'Form entries held', 'আটকে থাকা ফর্ম এন্ট্রি'),
    ('training', 'system', true, 250, 'Training', 'প্রশিক্ষণ'),
    ('security', 'system', false, 900, 'Security alerts', 'নিরাপত্তা সতর্কতা'),
    ('billing', 'system', false, 910, 'Billing', 'বিল'),
    ('app_update', 'system', false, 920, 'App update', 'অ্যাপ আপডেট'),
    ('test', 'system', false, 930, 'Test notification', 'টেস্ট নোটিফিকেশন');

-- ---------------------------------------------------------------------------
-- Settings: which kinds send, and quiet hours (one key, per institution, §1.15 additions)
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('notifications',
     '{"type": "object", "additionalProperties": false, "properties": {"kinds": {"type": "object", "additionalProperties": {"type": "boolean"}}, "assigned_in_quiet_hours": {"type": "boolean"}}}',
     '{"kinds": {}, "assigned_in_quiet_hours": false}',
     'Which kinds send a notification; "Lead given to you" also in quiet hours (§1.15 §3.5).', 'settings.manage'),
    ('quiet_hours',
     '{"type": "object", "required": ["start", "end"], "additionalProperties": false, "properties": {"start": {"type": "string", "pattern": "^([01][0-9]|2[0-3]):[0-5][0-9]$"}, "end": {"type": "string", "pattern": "^([01][0-9]|2[0-3]):[0-5][0-9]$"}}}',
     '{"start": "22:00", "end": "08:00"}',
     'Non-urgent notifications wait until the end of quiet hours (institution time zone). start = end: off.', 'settings.manage');

create or replace function private.setting(p_institution_id uuid, p_key text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(s.value, d.default_value)
    from public.setting_definitions d
    left join public.app_settings s on s.institution_id = p_institution_id and s.key = d.key
    where d.key = p_key
$$;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.notifications (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    kind text not null references public.notification_kinds (key),
    title text not null check (length(title) between 1 and 120),
    body text not null default '' check (length(body) <= 400),
    data jsonb not null default '{}' check (jsonb_typeof(data) = 'object'),
    dedupe text check (dedupe is null or length(dedupe) <= 200),
    urgent boolean not null default false,
    created_at timestamptz not null default now(),
    deliver_after timestamptz not null default now(),
    push_status text not null default 'pending' check (push_status in (
        'pending', 'sending', 'accepted', 'delivered', 'partly', 'failed', 'no_device', 'no_push_service')),
    push_attempts integer not null default 0,
    claimed_at timestamptz,
    sent_at timestamptz,
    fcm_message_id text,
    delivered_at timestamptz,
    read_at timestamptz
);
create unique index notifications_dedupe_key on public.notifications (institution_id, user_id, dedupe)
    where dedupe is not null;
create index notifications_inbox_idx on public.notifications (institution_id, user_id, created_at desc);
create index notifications_unread_idx on public.notifications (institution_id, user_id) where read_at is null;
create index notifications_due_idx on public.notifications (deliver_after) where push_status = 'pending';
alter table public.notifications enable row level security;

create policy notifications_select_own on public.notifications for select to authenticated
    using (institution_id = (select public.current_institution_id())
           and user_id = (select auth.uid()) and (select public.is_active_member()));

-- A member's own muted kinds (§1.15 §3.5 item 6).
create table public.notification_prefs (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    muted text[] not null default '{}',
    updated_at timestamptz not null default now(),
    primary key (institution_id, user_id)
);
alter table public.notification_prefs enable row level security;
create policy notification_prefs_select_own on public.notification_prefs for select to authenticated
    using (institution_id = (select public.current_institution_id()) and user_id = (select auth.uid()));

-- FCM registration tokens: one phone, one owner (§1.15 §3.6). Changed only through RPCs.
-- lint: platform-table push_tokens
create table public.push_tokens (
    token text primary key check (length(token) between 20 and 4096),
    user_id uuid not null references auth.users (id) on delete cascade,
    device_id text not null check (length(device_id) between 1 and 200),
    platform text not null default 'android' check (platform in ('android')),
    updated_at timestamptz not null default now(),
    last_ok_at timestamptz,
    last_error text,
    last_error_at timestamptz,
    errors integer not null default 0
);
create index push_tokens_user_idx on public.push_tokens (user_id);
create index push_tokens_device_idx on public.push_tokens (device_id);
alter table public.push_tokens enable row level security;

-- Each phone's last self-report (§1.15 §3.6, §3.9).
-- lint: platform-table push_devices
create table public.push_devices (
    user_id uuid not null references auth.users (id) on delete cascade,
    device_id text not null check (length(device_id) between 1 and 200),
    last_institution_id uuid references public.institutions (id) on delete set null,
    device_label text check (device_label is null or length(device_label) <= 120),
    platform text not null default 'android',
    app_version text check (app_version is null or length(app_version) <= 40),
    version_code integer,
    permission text not null default 'unknown' check (permission in ('granted', 'denied', 'unknown')),
    channel_on boolean not null default true,
    has_token boolean not null default false,
    token_error text check (token_error is null or length(token_error) <= 300),
    checked_at timestamptz not null default now(),
    primary key (user_id, device_id)
);
alter table public.push_devices enable row level security;
-- lint: platform-policy push_devices_select_own
create policy push_devices_select_own on public.push_devices for select to authenticated
    using (user_id = (select auth.uid()));

revoke all on public.notification_kinds, public.notifications, public.notification_prefs,
    public.push_tokens, public.push_devices from anon, authenticated;
grant select on public.notification_kinds, public.notifications, public.notification_prefs, public.push_devices
    to authenticated;

-- ---------------------------------------------------------------------------
-- Quiet hours (institution time zone; windows may cross midnight; start = end: off)
-- ---------------------------------------------------------------------------

create or replace function private.quiet_until(p_institution_id uuid, p_at timestamptz)
returns timestamptz
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    q jsonb := private.setting(p_institution_id, 'quiet_hours');
    tz text := coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka');
    s time := (q ->> 'start')::time;
    e time := (q ->> 'end')::time;
    local timestamp := p_at at time zone tz;
    t time := local::time;
    end_local timestamp;
begin
    if s is null or e is null or s = e then
        return p_at;
    end if;
    if not (case when s < e then t >= s and t < e else t >= s or t < e end) then
        return p_at;
    end if;
    end_local := date_trunc('day', local) + e;
    if end_local <= local then
        end_local := end_local + interval '1 day';
    end if;
    return end_local at time zone tz;
end
$$;

-- ---------------------------------------------------------------------------
-- notify(): the single entry point (§1.15 §3.2). Server code only.
-- ---------------------------------------------------------------------------

create or replace function private.notify(
    p_institution_id uuid,
    p_user_id uuid,
    p_kind text,
    p_title text,
    p_body text default '',
    p_data jsonb default '{}',
    p_dedupe text default null,
    p_urgent boolean default false)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    k public.notification_kinds;
    settings jsonb;
    inst_name text;
    title text := btrim(p_title);
    urgent boolean := p_urgent;
    new_id uuid;
begin
    if p_user_id is null or p_institution_id is null then
        return null;
    end if;
    select * into k from public.notification_kinds where key = p_kind;
    if k.key is null then
        raise exception 'Unknown notification kind: %', p_kind using errcode = '22023';
    end if;
    -- only active members of a working institution are told anything
    if not exists (
        select 1 from public.memberships m join public.institutions i on i.id = m.institution_id
        where m.institution_id = p_institution_id and m.user_id = p_user_id and m.status = 'active'
          and i.status not in ('suspended', 'deleted', 'pending_deletion')) then
        return null;
    end if;
    if k.switchable then
        settings := private.setting(p_institution_id, 'notifications');
        if (settings -> 'kinds' ->> p_kind) = 'false' then
            return null;
        end if;
        if exists (select 1 from public.notification_prefs
                   where institution_id = p_institution_id and user_id = p_user_id and p_kind = any (muted)) then
            return null;
        end if;
        if p_kind = 'assigned' and coalesce((settings ->> 'assigned_in_quiet_hours')::boolean, false) then
            urgent := true;
        end if;
    end if;
    -- people in several institutions see which one it is from (§1.29.5)
    if (select count(*) from public.memberships where user_id = p_user_id and status = 'active') > 1 then
        select name into inst_name from public.institutions where id = p_institution_id;
        title := left(inst_name || ': ' || title, 120);
    end if;

    insert into public.notifications (institution_id, user_id, kind, title, body, data, dedupe, urgent, deliver_after)
    values (p_institution_id, p_user_id, p_kind, left(title, 120), left(coalesce(p_body, ''), 400),
            coalesce(p_data, '{}'), p_dedupe, urgent,
            case when urgent then now() else private.quiet_until(p_institution_id, now()) end)
    on conflict (institution_id, user_id, dedupe) where dedupe is not null do nothing
    returning id into new_id;

    if new_id is not null and (select deliver_after <= now() from public.notifications where id = new_id) then
        perform private.push_dispatch();
    end if;
    return new_id;
end
$$;

-- ---------------------------------------------------------------------------
-- Dispatch: wake the Edge Function `push-send` when something is due. Idle: writes nothing.
-- Needs pg_net and two Vault secrets: `project_url` and `push_send_secret` (docs/secrets-register.md).
-- ---------------------------------------------------------------------------

create or replace function private.push_dispatch()
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    url text;
    secret text;
begin
    if not exists (select 1 from public.notifications where push_status = 'pending' and deliver_after <= now()) then
        return 'idle';
    end if;
    if to_regclass('vault.decrypted_secrets') is not null then
        execute 'select max(decrypted_secret) filter (where name = ''project_url''),
                        max(decrypted_secret) filter (where name = ''push_send_secret'')
                 from vault.decrypted_secrets where name in (''project_url'', ''push_send_secret'')'
            into url, secret;
    end if;
    if url is null or secret is null or to_regprocedure('net.http_post(text,jsonb,jsonb,jsonb,integer)') is null then
        -- no push service here (local development, or not set up yet): the inbox still works
        update public.notifications set push_status = 'no_push_service'
        where push_status = 'pending' and deliver_after <= now();
        return 'no_push_service';
    end if;
    execute 'select net.http_post(url := $1, body := ''{}''::jsonb,
                 headers := jsonb_build_object(''content-type'', ''application/json'', ''x-push-secret'', $2),
                 timeout_milliseconds := 30000)'
        using rtrim(url, '/') || '/functions/v1/push-send', secret;
    return 'dispatched';
end
$$;

-- Called by push-send (service role): claim due notices with their tokens and unread counts.
create or replace function public.push_claim_batch(p_limit integer default 200)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    result jsonb;
begin
    with due as (
        select n.id from public.notifications n
        where n.push_status = 'pending' and n.deliver_after <= now()
        order by n.deliver_after
        limit least(greatest(p_limit, 1), 500)
        for update skip locked
    ), claimed as (
        update public.notifications n set push_status = 'sending', push_attempts = push_attempts + 1, claimed_at = now()
        from due where n.id = due.id
        returning n.*
    )
    select coalesce(jsonb_agg(jsonb_build_object(
        'id', c.id, 'institution_id', c.institution_id, 'user_id', c.user_id, 'kind', c.kind,
        'title', c.title, 'body', c.body, 'data', c.data, 'urgent', c.urgent,
        'tokens', coalesce((select jsonb_agg(t.token) from public.push_tokens t where t.user_id = c.user_id), '[]'::jsonb),
        'badge', (select count(*) from public.notifications u
                  where u.user_id = c.user_id and u.institution_id = c.institution_id and u.read_at is null)
    )), '[]'::jsonb) into result
    from claimed c;
    return result;
end
$$;

-- Called by push-send (service role) with one entry per notice:
-- {id, accepted, failed, message_id, retry, no_service, ok_tokens: [..], bad_tokens: [..], token_errors: {token: error}}
create or replace function public.push_report(p_results jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    r jsonb;
    n integer := 0;
    accepted integer;
    failed integer;
    tokens_total integer;
begin
    for r in select * from jsonb_array_elements(coalesce(p_results, '[]'::jsonb)) loop
        accepted := coalesce((r ->> 'accepted')::int, 0);
        failed := coalesce((r ->> 'failed')::int, 0);
        tokens_total := accepted + failed;
        -- UNREGISTERED / INVALID_ARGUMENT: the token is gone (§0.4 additions)
        delete from public.push_tokens where token in (select jsonb_array_elements_text(coalesce(r -> 'bad_tokens', '[]')));
        update public.push_tokens t set errors = errors + 1, last_error = e.value, last_error_at = now()
        from jsonb_each_text(coalesce(r -> 'token_errors', '{}')) e where t.token = e.key;
        update public.push_tokens set last_ok_at = now(), errors = 0
        where token in (select jsonb_array_elements_text(coalesce(r -> 'ok_tokens', '[]')));

        update public.notifications set
            push_status = case
                when coalesce((r ->> 'no_service')::boolean, false) then 'no_push_service'
                when coalesce((r ->> 'retry')::boolean, false) and push_attempts < 3 then 'pending'
                when tokens_total = 0 then 'no_device'
                when failed = 0 then 'accepted'
                when accepted = 0 then 'failed'
                else 'partly' end,
            deliver_after = case when coalesce((r ->> 'retry')::boolean, false) and push_attempts < 3
                                 then now() + make_interval(mins => push_attempts * 2) else deliver_after end,
            sent_at = case when accepted > 0 then now() else sent_at end,
            fcm_message_id = coalesce(r ->> 'message_id', fcm_message_id)
        where id = (r ->> 'id')::uuid and push_status = 'sending';
        n := n + 1;
    end loop;
    return n;
end
$$;

-- A notice stuck in `sending` (the function died) goes back to the queue after 10 minutes.
create or replace function private.push_requeue_stuck()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    n integer;
begin
    update public.notifications set push_status = 'pending'
    where push_status = 'sending' and claimed_at < now() - interval '10 minutes'
      and push_attempts < 3;
    get diagnostics n = row_count;
    return n;
end
$$;

-- ---------------------------------------------------------------------------
-- App RPCs: inbox, read state, devices, test push
-- ---------------------------------------------------------------------------

create or replace function public.my_notifications(p_before timestamptz default null, p_limit integer default 50)
returns setof public.notifications
language sql
stable
security definer
set search_path = ''
as $$
    select n.* from public.notifications n
    where public.is_active_member()
      and n.institution_id = public.current_institution_id()
      and n.user_id = auth.uid()
      and (p_before is null or n.created_at < p_before)
    order by n.created_at desc
    limit least(greatest(coalesce(p_limit, 50), 1), 100)
$$;

-- Unread here, and in my other institutions (the "3 new in [Institution B]" strip, §1.29.5).
create or replace function public.my_unread_counts()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'current', (select count(*) from public.notifications
                    where user_id = auth.uid() and institution_id = public.current_institution_id() and read_at is null),
        'elsewhere', coalesce((select jsonb_agg(jsonb_build_object('institution_id', x.institution_id, 'name', i.name, 'unread', x.n))
            from (select institution_id, count(*) as n from public.notifications
                  where user_id = auth.uid() and read_at is null
                    and institution_id is distinct from public.current_institution_id()
                  group by institution_id) x
            join public.institutions i on i.id = x.institution_id
            join public.memberships m on m.institution_id = x.institution_id and m.user_id = auth.uid() and m.status = 'active'),
            '[]'::jsonb))
$$;

-- Mark some notices read, or all of them (p_ids null) in the current institution.
create or replace function public.mark_notifications_read(p_ids uuid[] default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    n integer;
begin
    update public.notifications set read_at = now()
    where user_id = auth.uid() and institution_id = public.current_institution_id() and read_at is null
      and (p_ids is null or id = any (p_ids));
    get diagnostics n = row_count;
    return n;
end
$$;

-- The app received the push (FirebaseMessagingService.onMessageReceived) (§0.4 additions).
create or replace function public.push_ack(p_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
    update public.notifications
    set delivered_at = coalesce(delivered_at, now()), push_status = 'delivered'
    where id = p_id and user_id = auth.uid()
$$;

-- The phone reports itself: permission, channel, token (§1.15 §3.6). One phone, one owner.
create or replace function public.push_check_in(
    p_device_id text,
    p_permission text,
    p_channel_on boolean,
    p_token text default null,
    p_app_version text default null,
    p_version_code integer default null,
    p_device_label text default null,
    p_token_error text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    uid uuid := auth.uid();
begin
    if uid is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    -- another person's rows for this phone go away
    delete from public.push_devices where device_id = p_device_id and user_id <> uid;
    delete from public.push_tokens where device_id = p_device_id and (user_id <> uid or token <> coalesce(p_token, ''));

    insert into public.push_devices (user_id, device_id, last_institution_id, device_label, platform, app_version,
        version_code, permission, channel_on, has_token, token_error, checked_at)
    values (uid, p_device_id, public.current_institution_id(), left(p_device_label, 120), 'android', left(p_app_version, 40),
        p_version_code, coalesce(p_permission, 'unknown'), coalesce(p_channel_on, true), p_token is not null,
        left(p_token_error, 300), now())
    on conflict (user_id, device_id) do update set
        last_institution_id = coalesce(excluded.last_institution_id, push_devices.last_institution_id),
        device_label = excluded.device_label, app_version = excluded.app_version,
        version_code = excluded.version_code, permission = excluded.permission,
        channel_on = excluded.channel_on, has_token = excluded.has_token,
        token_error = excluded.token_error, checked_at = now();

    if p_token is not null then
        insert into public.push_tokens (token, user_id, device_id, updated_at)
        values (p_token, uid, p_device_id, now())
        on conflict (token) do update set user_id = uid, device_id = p_device_id, updated_at = now();
    end if;
end
$$;

-- Before sign-out (§1.15 §3.9).
create or replace function public.forget_my_device(p_device_id text)
returns void
language sql
security definer
set search_path = ''
as $$
    delete from public.push_tokens where user_id = auth.uid() and device_id = p_device_id;
    delete from public.push_devices where user_id = auth.uid() and device_id = p_device_id;
$$;

create or replace function public.send_test_push()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    id uuid;
begin
    if not public.is_active_member() then
        raise exception 'Open an institution first.' using errcode = '42501';
    end if;
    id := private.notify(public.current_institution_id(), auth.uid(), 'test', 'Test notification',
        'If you see this on your phone, notifications work.', '{}', null, true);
    return jsonb_build_object('notification_id', id,
        'phones', (select count(*) from public.push_tokens where user_id = auth.uid()));
end
$$;

-- An Owner's own muted kinds (§1.15 §3.5 item 6).
create or replace function public.set_my_muted_notifications(p_kinds text[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if public.current_role_key() is distinct from 'owner' then
        raise exception 'Only an Owner can mute kinds for themselves.' using errcode = '42501';
    end if;
    if exists (select 1 from unnest(p_kinds) k
               where not exists (select 1 from public.notification_kinds n where n.key = k and n.switchable)) then
        raise exception 'This kind cannot be muted.' using errcode = '22023';
    end if;
    insert into public.notification_prefs (institution_id, user_id, muted, updated_at)
    values (public.current_institution_id(), auth.uid(), coalesce(p_kinds, '{}'), now())
    on conflict (institution_id, user_id) do update set muted = excluded.muted, updated_at = now();
end
$$;

-- ---------------------------------------------------------------------------
-- Cron: dispatch every minute, requeue stuck sends every 10 minutes (§1.15 §3.6 additions)
-- ---------------------------------------------------------------------------

do $$
begin
    if exists (select 1 from pg_available_extensions where name = 'pg_net') then
        create extension if not exists pg_net;
    end if;
    if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
        create extension if not exists pg_cron;
        perform cron.schedule('push-dispatch', '* * * * *', 'select private.push_dispatch()');
        perform cron.schedule('push-requeue', '*/10 * * * *', 'select private.push_requeue_stuck()');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.push_claim_batch(integer), public.push_report(jsonb),
    public.my_notifications(timestamptz, integer), public.my_unread_counts(), public.mark_notifications_read(uuid[]),
    public.push_ack(uuid), public.push_check_in(text, text, boolean, text, text, integer, text, text),
    public.forget_my_device(text), public.send_test_push(), public.set_my_muted_notifications(text[])
    from public, anon, authenticated;
grant execute on function public.my_notifications(timestamptz, integer), public.my_unread_counts(),
    public.mark_notifications_read(uuid[]), public.push_ack(uuid),
    public.push_check_in(text, text, boolean, text, text, integer, text, text),
    public.forget_my_device(text), public.send_test_push(), public.set_my_muted_notifications(text[])
    to authenticated;
-- Only the push-send Edge Function (service role) claims and reports.
grant execute on function public.push_claim_batch(integer), public.push_report(jsonb) to service_role;
revoke execute on all functions in schema private from public, anon, authenticated;
