-- D247: the rest of the security policy (§1.26): password rules checked on the server (length,
-- easy passwords, no reuse of the last N), password expiry, and two-step codes by email or SMS.
-- App lock lives on the phone and only reads the policy (nothing here).

-- ---------------------------------------------------------------------------
-- Password history and the date of the last change
-- ---------------------------------------------------------------------------

alter table public.profiles add column password_changed_at timestamptz;

update public.profiles p
set password_changed_at = coalesce(
    (select max(e.at) from public.user_events e where e.user_id = p.id and e.action = 'password_changed'),
    (select u.created_at from auth.users u where u.id = p.id),
    now());

alter table public.profiles alter column password_changed_at set default now();

-- Earlier password hashes (bcrypt, as Auth keeps them), at most 10 per person; never readable through the API.
-- lint: platform-table password_history
create table public.password_history (
    id bigint generated always as identity primary key,
    user_id uuid not null references auth.users (id) on delete cascade,
    hash text not null,
    replaced_at timestamptz not null default now()
);
create index password_history_user_idx on public.password_history (user_id, replaced_at desc);
alter table public.password_history enable row level security;
revoke all on public.password_history from public, anon, authenticated;

create or replace function private.on_auth_password_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if coalesce(old.encrypted_password, '') <> '' then
        insert into public.password_history (user_id, hash) values (old.id, old.encrypted_password);
        delete from public.password_history h
        where h.user_id = old.id
          and h.id not in (select x.id from public.password_history x where x.user_id = old.id order by x.replaced_at desc, x.id desc limit 10);
    end if;
    update public.profiles set password_changed_at = now() where id = new.id;
    return new;
end
$$;

create trigger on_auth_password_change
    after update of encrypted_password on auth.users
    for each row
    when (old.encrypted_password is distinct from new.encrypted_password)
    execute function private.on_auth_password_change();

-- A password belongs to the person, not to one institution: the strictest rule of the institutions
-- they are an active member of applies (longest length, any easy-password block, most reuse, shortest expiry).
create or replace function private.password_rules(p_user_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    with pol as (
        select coalesce(private.setting(m.institution_id, 'security_policy') -> 'passwords', '{}') as p
        from public.memberships m join public.institutions i on i.id = m.institution_id
        where m.user_id = p_user_id and m.status = 'active' and i.status <> 'deleted'
    )
    select jsonb_build_object(
        'min_length', greatest(8, coalesce(max(coalesce((p ->> 'min_length')::int, 8)), 8)),
        'block_common', coalesce(bool_or(coalesce((p ->> 'block_common')::boolean, true)), true),
        'no_reuse_last', coalesce(max(coalesce((p ->> 'no_reuse_last')::int, 0)), 0),
        'expiry_days', min(nullif(coalesce((p ->> 'expiry_days')::int, 0), 0)))
    from pol
$$;

-- Easy to guess: a short list of the most used passwords, one repeated letter, a run of digits or
-- letters, or the person's own email name or phone number.
create or replace function private.password_is_common(p_password text, p_user_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    low text := lower(coalesce(p_password, ''));
    mail_name text;
    v_phone text;
begin
    if low in ('password', 'password1', 'password123', 'passw0rd', 'p@ssw0rd', 'qwerty123', 'qwertyuiop', 'asdfghjkl',
               'iloveyou', 'admin123', 'admin@123', 'welcome1', 'welcome123', 'abc12345', 'abcd1234', 'abcdefgh',
               'bangladesh', 'bangladesh1', 'dhaka123', 'admission', 'admission1', 'student1', 'student123',
               'letmein1', 'football', 'sunshine', 'princess', '1q2w3e4r', '1qaz2wsx', 'zaq12wsx', 'aa123456',
               'pass1234', 'test1234', 'changeme', 'trustno1', 'superman', 'baseball', 'monkey123', 'dragon123') then
        return true;
    end if;
    if low ~ '^(.)\1+$' then
        return true;
    end if;
    if '01234567890123456789' like '%' || low || '%' or '98765432109876543210' like '%' || low || '%'
       or 'abcdefghijklmnopqrstuvwxyz' like '%' || low || '%' or 'qwertyuiopasdfghjklzxcvbnm' like '%' || low || '%' then
        return true;
    end if;
    select lower(split_part(u.email, '@', 1)), p.phone into mail_name, v_phone
    from auth.users u left join public.profiles p on p.id = u.id where u.id = p_user_id;
    if length(mail_name) >= 4 and position(mail_name in low) > 0 then
        return true;
    end if;
    if v_phone is not null and position(substr(v_phone, 4) in low) > 0 then
        return true;
    end if;
    return false;
end
$$;

-- Checked before the app sets a new password in Auth. Problems: short, common, reused.
-- At most 20 checks in 15 minutes (each reuse check runs bcrypt).
create or replace function public.password_check(p_password text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    uid uuid := auth.uid();
    rules jsonb;
    pw text := coalesce(p_password, '');
    reuse int;
    stored text;
begin
    if uid is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    if (select count(*) from public.user_events
        where user_id = uid and action = 'password_checked' and at > now() - interval '15 minutes') >= 20 then
        raise exception 'Too many tries. Wait 15 minutes and try again.' using errcode = '54000';
    end if;
    perform private.user_event(uid, 'password_checked');
    rules := private.password_rules(uid);
    reuse := (rules ->> 'no_reuse_last')::int;
    if length(pw) < (rules ->> 'min_length')::int then
        return rules || jsonb_build_object('ok', false, 'problem', 'short');
    end if;
    if (rules ->> 'block_common')::boolean and private.password_is_common(pw, uid) then
        return rules || jsonb_build_object('ok', false, 'problem', 'common');
    end if;
    if reuse > 0 then
        select u.encrypted_password into stored from auth.users u where u.id = uid;
        if (coalesce(stored, '') <> '' and extensions.crypt(pw, stored) = stored)
           or exists (select 1 from (select h.hash from public.password_history h where h.user_id = uid
                                     order by h.replaced_at desc, h.id desc limit greatest(reuse - 1, 0)) x
                      where extensions.crypt(pw, x.hash) = x.hash) then
            return rules || jsonb_build_object('ok', false, 'problem', 'reused');
        end if;
    end if;
    return rules || jsonb_build_object('ok', true);
end
$$;

-- When my password runs out, by the strictest institution; null when it never does or I have none.
create or replace function private.password_expires_at(p_user_id uuid)
returns timestamptz
language sql
stable
security definer
set search_path = ''
as $$
    select p.password_changed_at + make_interval(days => (private.password_rules(p_user_id) ->> 'expiry_days')::int)
    from public.profiles p join auth.users u on u.id = p.id
    where p.id = p_user_id and coalesce(u.encrypted_password, '') <> ''
      and (private.password_rules(p_user_id) ->> 'expiry_days') is not null
$$;

-- boot_info: an expired password sends the app to "Change password", with the reason.
create or replace function public.boot_info()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'profile', jsonb_build_object(
            'id', p.id, 'full_name', p.full_name, 'email', p.email, 'phone', p.phone,
            'must_change_password', p.must_change_password or coalesce(x.expires_at <= now(), false),
            'password_expired', coalesce(x.expires_at <= now(), false),
            'password_expires_at', x.expires_at,
            'last_institution_id', p.last_institution_id),
        'current_institution_id', public.current_institution_id(),
        'memberships', coalesce((
            select jsonb_agg(jsonb_build_object(
                'institution_id', i.id, 'slug', i.slug, 'name', i.name, 'name_bn', i.name_bn,
                'institution_status', i.status, 'is_account_owner', i.account_owner_id = p.id,
                'role_key', m.role_key, 'membership_status', m.status)
                order by i.name)
            from public.memberships m
            join public.institutions i on i.id = m.institution_id
            where m.user_id = p.id and m.status in ('active', 'pending') and i.status <> 'deleted'), '[]'::jsonb))
    from public.profiles p
    cross join lateral (select private.password_expires_at(p.id) as expires_at) x
    where p.id = auth.uid()
$$;

-- ---------------------------------------------------------------------------
-- Two-step codes by email or SMS (§1.26 §3): 6 digits, 10 minutes, for this session only
-- ---------------------------------------------------------------------------

-- lint: platform-table mfa_codes
create table public.mfa_codes (
    id bigint generated always as identity primary key,
    user_id uuid not null references auth.users (id) on delete cascade,
    session_id uuid not null,
    method text not null check (method in ('email', 'sms')),
    code_hash text not null,
    sent_to text not null check (length(sent_to) <= 200),
    sent_at timestamptz not null default now(),
    expires_at timestamptz not null,
    used_at timestamptz
);
create index mfa_codes_user_idx on public.mfa_codes (user_id, sent_at desc);
create index mfa_codes_session_idx on public.mfa_codes (session_id, sent_at desc);
alter table public.mfa_codes enable row level security;
revoke all on public.mfa_codes from public, anon, authenticated;

create or replace function private.mask_email(p_email text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case when p_email is null or position('@' in p_email) = 0 then null
                else left(split_part(p_email, '@', 1), 2) || '•••@' || split_part(p_email, '@', 2) end
$$;

-- Which ways this person can get a code here: on in the policy, the channel set up, and an address to send to.
create or replace function public.mfa_methods()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    uid uuid := auth.uid();
    inst uuid := public.current_institution_id();
    m jsonb;
    v_email text;
    v_phone text;
    sms_ok boolean;
begin
    if uid is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    m := coalesce(private.setting(inst, 'security_policy') #> '{two_step,methods}', '{}');
    select private.email_norm(u.email), p.phone into v_email, v_phone
    from auth.users u left join public.profiles p on p.id = u.id where u.id = uid;
    sms_ok := private.sms_ready(inst) is not null
        and exists (select 1 from public.sms_senders s where s.institution_id = inst and s.provider_id = private.sms_ready(inst) and s.is_active);
    return jsonb_build_object(
        'authenticator', coalesce((m ->> 'authenticator')::boolean, true),
        'email', jsonb_build_object('on', coalesce((m ->> 'email')::boolean, true),
            'ready', inst is not null and private.email_ready(inst) is not null and v_email is not null,
            'to', private.mask_email(v_email)),
        'sms', jsonb_build_object('on', coalesce((m ->> 'sms')::boolean, false),
            'ready', inst is not null and sms_ok and v_phone is not null,
            'to', private.mask_phone(v_phone)));
end
$$;

-- Sends a code. Errors: off, not_ready, too_many. At most 3 in 15 minutes and 10 a day.
create or replace function public.mfa_send_code(p_method text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    uid uuid := auth.uid();
    sid uuid := private.current_session_id();
    inst uuid := public.current_institution_id();
    ways jsonb;
    code text;
    v_to text;
    inst_name text;
    prov uuid;
    mid bigint;
begin
    if uid is null or sid is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    if p_method not in ('email', 'sms') then
        raise exception 'Choose email or SMS.' using errcode = '22023';
    end if;
    ways := public.mfa_methods() -> p_method;
    if not (ways ->> 'on')::boolean then
        return jsonb_build_object('ok', false, 'error', 'off');
    end if;
    if not (ways ->> 'ready')::boolean then
        return jsonb_build_object('ok', false, 'error', 'not_ready');
    end if;
    if (select count(*) from public.mfa_codes where user_id = uid and sent_at > now() - interval '15 minutes') >= 3
       or (select count(*) from public.mfa_codes where user_id = uid and sent_at > now() - interval '1 day') >= 10 then
        return jsonb_build_object('ok', false, 'error', 'too_many');
    end if;
    code := lpad(((('x' || encode(extensions.gen_random_bytes(4), 'hex'))::bit(32)::bigint) % 1000000)::text, 6, '0');
    select coalesce(nullif(private.setting(inst, 'branding') ->> 'short_name', ''), name) into inst_name
    from public.institutions where id = inst;
    -- an older code of this session stops working
    update public.mfa_codes set expires_at = least(expires_at, now()) where session_id = sid and used_at is null;
    if p_method = 'sms' then
        select p.phone into v_to from public.profiles p where p.id = uid;
        if not private.self_sms(inst, null, v_to,
                code || ' — ' || inst_name || ' সাইন-ইন কোড। ১০ মিনিট কাজ করবে। কাউকে দেবেন না।') then
            return jsonb_build_object('ok', false, 'error', 'not_ready');
        end if;
        v_to := private.mask_phone(v_to);
    else
        select private.email_norm(u.email) into v_to from auth.users u where u.id = uid;
        prov := private.email_ready(inst);
        insert into public.email_messages (institution_id, provider_id, category, to_email, subject, body, created_by)
        values (inst, prov, 'transactional', v_to, left('Sign-in code / সাইন-ইন কোড: ' || inst_name, 150),
            'Your sign-in code is ' || code || '. It works for 10 minutes. Never share it with anyone.' || E'\n\n'
            || 'আপনার সাইন-ইন কোড ' || code || '। ১০ মিনিট কাজ করবে। কাউকে দেবেন না।', uid)
        returning id into mid;
        perform private.email_dispatch(mid);
        v_to := private.mask_email(v_to);
    end if;
    insert into public.mfa_codes (user_id, session_id, method, code_hash, sent_to, expires_at)
    values (uid, sid, p_method, private.sha256_hex(sid::text || ':' || code), v_to, now() + interval '10 minutes');
    perform private.user_event(uid, 'mfa_code_sent', jsonb_build_object('method', p_method));
    return jsonb_build_object('ok', true, 'to', v_to);
end
$$;

-- Checks a code sent to this session. Errors: wrong, expired, locked (5 wrong codes of any kind in 15 minutes).
create or replace function public.mfa_verify_code(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    uid uuid := auth.uid();
    sid uuid := private.current_session_id();
    v_code text := btrim(translate(coalesce(p_code, ''), '০১২৩৪৫৬৭৮৯', '0123456789'));
    c public.mfa_codes;
begin
    if uid is null or sid is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    if (select count(*) from public.user_events
        where user_id = uid and action = 'mfa_code_wrong' and at > now() - interval '15 minutes') >= 5 then
        return jsonb_build_object('ok', false, 'error', 'locked');
    end if;
    select * into c from public.mfa_codes
    where session_id = sid and user_id = uid and used_at is null and expires_at > now()
    order by sent_at desc limit 1 for update;
    if c.id is null then
        return jsonb_build_object('ok', false, 'error', 'expired');
    end if;
    if c.code_hash <> private.sha256_hex(sid::text || ':' || v_code) then
        perform private.user_event(uid, 'mfa_code_wrong', jsonb_build_object('method', c.method));
        return jsonb_build_object('ok', false, 'error', 'wrong');
    end if;
    update public.mfa_codes set used_at = now() where id = c.id;
    insert into public.mfa_session_grants (session_id, user_id, method) values (sid, uid, c.method)
    on conflict (session_id, method) do update set verified_at = now();
    update public.user_sessions set mfa_at = now() where session_id = sid;
    perform private.user_event(uid, 'mfa_code_used', jsonb_build_object('method', c.method));
    return jsonb_build_object('ok', true);
end
$$;

-- Old codes go after a week.
create or replace function private.mfa_codes_cleanup()
returns void
language sql
security definer
set search_path = ''
as $$
    delete from public.mfa_codes where sent_at < now() - interval '7 days'
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('mfa-codes-cleanup', '17 3 * * *', 'select private.mfa_codes_cleanup()');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke all on function private.on_auth_password_change(), private.password_rules(uuid), private.password_is_common(text, uuid),
    private.password_expires_at(uuid), private.mask_email(text), private.mfa_codes_cleanup() from public, anon, authenticated;
revoke all on function public.password_check(text), public.mfa_methods(), public.mfa_send_code(text),
    public.mfa_verify_code(text) from public, anon;
grant execute on function public.password_check(text), public.mfa_methods(), public.mfa_send_code(text),
    public.mfa_verify_code(text) to authenticated;
