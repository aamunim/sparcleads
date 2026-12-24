-- D380: (1) platform staff who answer support get an email about a new message in the support chat (§8.1);
-- (2) the domains of the email senders in use are looked at once a day, and admins hear when a record is gone (§5.6, D367).

-- ---------------------------------------------------------------------------
-- 1. Emails from the platform itself. Sent by the Edge Function email-worker with the PLATFORM_EMAIL_* keys.
-- ---------------------------------------------------------------------------

alter table public.platform_admins add column support_email boolean not null default true;

-- lint: platform-table platform_mail
create table private.platform_mail (
    id bigint generated always as identity primary key,
    user_id uuid not null references auth.users (id) on delete cascade,
    -- the person whose chat it is about
    chat_user uuid references auth.users (id) on delete cascade,
    subject text not null check (length(subject) between 1 and 200),
    body text not null check (length(body) <= 4000),
    status text not null default 'queued' check (status in ('queued', 'sending', 'sent', 'failed')),
    tries integer not null default 0,
    not_before timestamptz not null default now(),
    error text check (length(error) <= 300),
    created_at timestamptz not null default now(),
    taken_at timestamptz,
    done_at timestamptz
);
alter table private.platform_mail enable row level security;
create index platform_mail_open_idx on private.platform_mail (not_before) where status in ('queued', 'sending');
create index platform_mail_chat_idx on private.platform_mail (user_id, chat_user, created_at desc);
create index platform_mail_chat_user_idx on private.platform_mail (chat_user);

-- One email per chat until the reader has opened the chat, or six hours have passed.
create function private.support_mail_on_message()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    a record;
    host text := (select value from private.platform_config where key = 'web_host');
    who text := left(coalesce(private.person_name(new.chat_user), '?'), 80);
    place text := (select name from public.institutions where id = new.from_institution);
    kind text := (select f.kind from public.feedback f where f.id = new.topic_id);
    -- a phone number in the text stays in the console
    said text := left(regexp_replace(new.body, '(\+?88[- ]?)?01[0-9]([- ]?[0-9]){8}', '01•••••••••', 'g'), 600);
    n integer := 0;
begin
    for a in
        select p.user_id, private.person_language(null, p.user_id) as lang from public.platform_admins p
        where p.support_email and p.user_id <> new.chat_user
          and (p.role = 'owner' or private.platform_role_permissions(p.role) && array['platform.support', 'platform.inbox'])
          and not exists (select 1 from private.platform_mail m where m.user_id = p.user_id and m.chat_user = new.chat_user
                and m.created_at > now() - interval '6 hours'
                and m.created_at > coalesce((select r.read_up_to from public.feedback_reads r
                                             where r.reader = p.user_id and r.chat_user = new.chat_user), '-infinity'))
    loop
        insert into private.platform_mail (user_id, chat_user, subject, body, created_at)
        values (a.user_id, new.chat_user,
            case when a.lang = 'bn' then 'সাপোর্টে নতুন মেসেজ: ' else 'New support message: ' end || regexp_replace(who, '[\r\n]+', ' ', 'g'),
            concat_ws(E'\n\n',
                who || coalesce(' · ' || place, '') || case kind when 'bug' then ' · 🐞' when 'idea' then ' · 💡' when 'question' then ' · ❓' else '' end,
                case when said <> '' then said when a.lang = 'bn' then '(ছবি বা ভয়েস নোট)' else '(a picture or a voice note)' end,
                case when host is not null then 'https://' || host || '/console/support/' || new.chat_user end,
                case when a.lang = 'bn' then 'চ্যাটটি না খোলা পর্যন্ত এর নতুন মেসেজের জন্য আর ইমেইল যাবে না (সর্বোচ্চ ৬ ঘণ্টা)। কনসোলের সাপোর্ট পাতায় এই ইমেইল বন্ধ করা যায়।'
                     else 'No more emails about this chat until you open it, for up to 6 hours. You can turn these emails off on the console''s support page.' end),
            clock_timestamp());
        n := n + 1;
    end loop;
    if n > 0 then
        perform private.email_kick();
    end if;
    return null;
end
$$;
create trigger feedback_messages_mail after insert on public.feedback_messages
    for each row when (new.author = new.chat_user and new.kind in ('text', 'topic')) execute function private.support_mail_on_message();

create function public.platform_mail_claim(p_limit integer default 10)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    m record;
    out_ jsonb := '[]';
begin
    for m in select p.id, p.subject, p.body, u.email from private.platform_mail p join auth.users u on u.id = p.user_id
        where p.status = 'queued' and p.not_before <= now()
        order by p.id limit least(greatest(coalesce(p_limit, 10), 1), 20) for update of p skip locked
    loop
        update private.platform_mail set status = 'sending', taken_at = now(), tries = tries + 1 where id = m.id;
        out_ := out_ || jsonb_build_array(jsonb_build_object('id', m.id, 'to', m.email, 'subject', m.subject, 'text', m.body));
    end loop;
    return out_;
end
$$;

-- p_retry: the service was busy, so it is worth another try.
create function public.platform_mail_done(p_id bigint, p_error text default null, p_retry boolean default false)
returns void
language sql
security definer
set search_path = ''
as $$
    update private.platform_mail set error = left(p_error, 300),
        status = case when p_error is null then 'sent' when p_retry and tries < 4 then 'queued' else 'failed' end,
        not_before = now() + interval '5 minutes' * tries,
        done_at = now()
    where id = p_id and status = 'sending'
$$;
revoke all on function public.platform_mail_claim(integer), public.platform_mail_done(bigint, text, boolean) from public, anon, authenticated;
grant execute on function public.platform_mail_claim(integer), public.platform_mail_done(bigint, text, boolean) to service_role;

create function private.platform_mail_tick()
returns text
language plpgsql
security definer
set search_path = ''
as $$
begin
    delete from private.platform_mail where created_at < now() - interval '30 days';
    -- the worker took it but never said what came of it
    update private.platform_mail set status = case when tries < 4 then 'queued' else 'failed' end, error = 'No answer from the worker.'
    where status = 'sending' and taken_at < now() - interval '15 minutes';
    if exists (select 1 from private.platform_mail where status = 'queued' and not_before <= now()) then
        return private.email_kick();
    end if;
    return 'idle';
end
$$;

-- My switch on the console's support page, and what came of the last email.
create function public.support_mail_get()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not private.is_support() then
        raise exception 'Support only.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'on', (select support_email from public.platform_admins where user_id = auth.uid()),
        'email', (select email from auth.users where id = auth.uid()),
        'last', (select jsonb_build_object('status', m.status, 'error', m.error, 'at', coalesce(m.done_at, m.created_at))
                 from private.platform_mail m where m.user_id = auth.uid() order by m.id desc limit 1));
end
$$;

create function public.support_mail_set(p_on boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not private.is_support() then
        raise exception 'Support only.' using errcode = '42501';
    end if;
    update public.platform_admins set support_email = coalesce(p_on, true) where user_id = auth.uid();
end
$$;
revoke all on function public.support_mail_get(), public.support_mail_set(boolean) from public, anon;
grant execute on function public.support_mail_get(), public.support_mail_set(boolean) to authenticated;

-- ---------------------------------------------------------------------------
-- 2. The senders' domains, once a day. Read by the Edge Function email-domain.
-- ---------------------------------------------------------------------------

-- [{key, state, host}] of the last look
alter table public.email_providers add column domain_checks jsonb check (jsonb_typeof(domain_checks) = 'array');
alter table public.email_providers add column domain_checked_at timestamptz;

create function private.email_domain_reset()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    new.domain_checks := null;
    new.domain_checked_at := null;
    return new;
end
$$;
create trigger email_providers_domain_reset before update of kind, from_address on public.email_providers
    for each row when (old.kind is distinct from new.kind or old.from_address is distinct from new.from_address)
    execute function private.email_domain_reset();

-- Accounts in use whose domain was not read for 20 hours.
create function private.email_domain_waiting()
returns setof public.email_providers
language sql
stable
security definer
set search_path = ''
as $$
    select p.* from public.email_providers p join public.institutions i on i.id = p.institution_id
    where p.is_active and i.status in ('trial', 'active', 'past_due', 'grace')
      and exists (select 1 from private.email_provider_keys k where k.provider_id = p.id)
      and coalesce(p.domain_checked_at, '-infinity') < now() - interval '20 hours'
$$;

create function public.email_domain_due(p_limit integer default 50)
returns jsonb
language sql
security definer
set search_path = ''
as $$
    select coalesce(jsonb_agg(jsonb_build_object('id', w.id, 'kind', w.kind, 'from_address', w.from_address)), '[]')
    from (select * from private.email_domain_waiting() order by domain_checked_at nulls first, id
          limit least(greatest(coalesce(p_limit, 50), 1), 200)) w
$$;

-- What was found. Admins hear only when SPF or DKIM was there at the last look and now is not.
create function public.email_domain_result(p_id uuid, p_from_address text, p_checks jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    p public.email_providers;
    clean jsonb;
    lost text;
    domain text;
    who uuid;
    n integer := 0;
begin
    -- the account may have changed while the records were read
    select * into p from public.email_providers where id = p_id and from_address = p_from_address for update;
    if p.id is null then
        return 0;
    end if;
    select coalesce(jsonb_agg(jsonb_build_object('key', c ->> 'key', 'state', c ->> 'state', 'host', left(coalesce(c ->> 'host', ''), 255))), '[]')
        into clean
    from jsonb_array_elements(case when jsonb_typeof(p_checks) = 'array' then p_checks else '[]' end) c
    where c ->> 'key' in ('spf', 'dkim', 'dmarc') and c ->> 'state' in ('ok', 'missing', 'unknown', 'double');
    select string_agg(upper(c ->> 'key'), ', ' order by c ->> 'key') into lost
    from jsonb_array_elements(clean) c
    where c ->> 'key' in ('spf', 'dkim') and c ->> 'state' <> 'ok'
      and exists (select 1 from jsonb_array_elements(coalesce(p.domain_checks, '[]')) o where o ->> 'key' = c ->> 'key' and o ->> 'state' = 'ok');
    update public.email_providers set domain_checks = clean, domain_checked_at = now() where id = p.id;
    if lost is null then
        return 0;
    end if;
    domain := split_part(p.from_address, '@', 2);
    for who in
        select m.user_id from public.memberships m join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
        where m.institution_id = p.institution_id and m.status = 'active' and r.acts_as = 'admin'
    loop
        perform private.notify_i18n(p.institution_id, who, 'webhook_failing',
            jsonb_build_object(
                'en', jsonb_build_object('title', '⚠ Emails may go to spam: ' || domain,
                    'body', lost || ' was there before and is not found now. See Settings → Email.'),
                'bn', jsonb_build_object('title', '⚠ ইমেইল স্প্যামে যেতে পারে: ' || domain,
                    'body', lost || ' আগে ছিল, এখন পাওয়া যাচ্ছে না। সেটিংস → ইমেইল দেখুন।')),
            jsonb_build_object('route', '/email'), 'email-domain:' || p.id || ':' || current_date, true);
        n := n + 1;
    end loop;
    return n;
end
$$;
revoke all on function public.email_domain_due(integer), public.email_domain_result(uuid, text, jsonb) from public, anon, authenticated;
grant execute on function public.email_domain_due(integer), public.email_domain_result(uuid, text, jsonb) to service_role;

create function private.email_domain_kick()
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    url text;
    secret text;
begin
    if not exists (select 1 from private.email_domain_waiting()) then
        return 'idle';
    end if;
    if to_regclass('vault.decrypted_secrets') is not null then
        execute 'select max(decrypted_secret) filter (where name = ''project_url''),
                        max(decrypted_secret) filter (where name = ''push_send_secret'')
                 from vault.decrypted_secrets where name in (''project_url'', ''push_send_secret'')'
            into url, secret;
    end if;
    if url is null or secret is null or to_regprocedure('net.http_post(text,jsonb,jsonb,jsonb,integer)') is null then
        return 'no_worker';
    end if;
    execute 'select net.http_post(url := $1, body := ''{}''::jsonb,
                 headers := jsonb_build_object(''content-type'', ''application/json'', ''x-email-secret'', $2),
                 timeout_milliseconds := 5000)'
        using rtrim(url, '/') || '/functions/v1/email-domain', secret;
    return 'kicked';
end
$$;

do $$
begin
    if to_regnamespace('cron') is not null then
        perform cron.schedule('platform-mail', '*/5 * * * *', 'select private.platform_mail_tick()');
        -- 09:20 in Dhaka, and again an hour later for a domain that could not be read
        perform cron.schedule('email-domain', '20 3,4 * * *', 'select private.email_domain_kick()');
    end if;
end
$$;

-- Settings → Email also shows the last look.
create or replace function public.email_admin_get()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.email_admin();
begin
    return jsonb_build_object(
        'settings', private.email_cfg(inst),
        'module_on', private.module_enabled(inst, 'email'),
        'pg_net', private.web_ready(),
        'unsubscribe_link', exists (select 1 from private.platform_config where key = 'web_host'),
        'providers', coalesce((
            select jsonb_agg(jsonb_build_object('id', p.id, 'kind', p.kind, 'from_name', p.from_name, 'from_address', p.from_address,
                    'reply_to', p.reply_to, 'is_active', p.is_active,
                    'domain_checks', p.domain_checks, 'domain_checked_at', p.domain_checked_at,
                    'smtp_host', p.smtp_host, 'smtp_port', p.smtp_port, 'smtp_user', p.smtp_user,
                    'key_set', exists (select 1 from private.email_provider_keys k where k.provider_id = p.id), 'key_hint', p.key_hint,
                    'hook_token', h.token, 'hook_signed', h.signing_key is not null, 'last_event_at', h.last_event_at)
                order by p.created_at)
            from public.email_providers p left join private.email_hooks h on h.provider_id = p.id where p.institution_id = inst), '[]'),
        'suppressed', coalesce((
            select jsonb_agg(jsonb_build_object('email', s.email, 'reason', s.reason, 'until', s.until, 'at', s.created_at)
                order by s.created_at desc)
            from (select * from public.email_suppressions s where s.institution_id = inst order by s.created_at desc limit 200) s), '[]'),
        'sent_today', (select count(*) from public.email_messages m where m.institution_id = inst and m.status in ('sent', 'sending', 'queued')
            and m.created_at >= (date_trunc('day', now() at time zone private.inst_tz(inst)) at time zone private.inst_tz(inst))));
end
$$;
