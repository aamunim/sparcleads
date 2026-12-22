-- D313: AI writes SMS drafts for the SMS Center (§8.6), and sign-in by a code to the mobile (§1.4).

-- ---------------------------------------------------------------------------
-- AI drafts. The worker gets the goal and the group's size and description, never names or numbers.
-- ---------------------------------------------------------------------------

create table public.sms_ai_jobs (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    ask jsonb not null,
    status text not null default 'pending' check (status in ('pending', 'working', 'done', 'failed')),
    tries integer not null default 0,
    drafts jsonb not null default '[]',
    error text check (length(error) <= 500),
    created_at timestamptz not null default now(),
    started_at timestamptz,
    done_at timestamptz
);
create index sms_ai_jobs_queue_idx on public.sms_ai_jobs (created_at) where status in ('pending', 'working');
create index sms_ai_jobs_user_idx on public.sms_ai_jobs (institution_id, user_id, created_at desc);
alter table public.sms_ai_jobs enable row level security;
revoke all on public.sms_ai_jobs from public, anon, authenticated;

-- The institution's AIs for SMS drafts: the providers of "Chance of admission"; Claude only while there is budget.
create or replace function private.sms_ai_providers(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when private.module_enabled(p_institution_id, 'ai') then
        (select coalesce(jsonb_agg(x order by n), '[]') from jsonb_array_elements_text(p -> 'providers') with ordinality t(x, n)
         where x = 'gemini' or (p ->> 'budget_ok')::boolean) else '[]' end
    from (select private.ai_chance_plan(p_institution_id) as p) q
$$;

-- May I use it here? (The button shows only then.)
create or replace function public.sms_ai_can()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.sms_can_send() and jsonb_array_length(private.sms_ai_providers(public.current_institution_id())) > 0
$$;

-- p: goal, hint, tone (friendly / formal / urgent), language (bn / en), parts (1–3), draft, group, audience, filter_label.
create or replace function public.sms_ai_ask(p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    goal text := btrim(coalesce(p ->> 'goal', ''));
    jid uuid;
begin
    if not public.sms_can_send() then
        raise exception 'SMS is off, or you are not allowed to send SMS.' using errcode = '42501';
    end if;
    if jsonb_array_length(private.sms_ai_providers(inst)) = 0 then
        raise exception 'No AI is on. An admin can switch one on in Settings → AI.' using errcode = '22023';
    end if;
    if length(goal) < 2 then
        raise exception 'Write what the SMS is for.' using errcode = '22023';
    end if;
    if (select count(*) from public.sms_ai_jobs where institution_id = inst and user_id = auth.uid()
        and created_at > now() - interval '1 day') >= 40 then
        raise exception 'That is all the AI drafts for today.' using errcode = '54000';
    end if;
    insert into public.sms_ai_jobs (institution_id, user_id, ask) values (inst, auth.uid(), jsonb_build_object(
        'goal', left(public.ai_mask(goal), 300),
        'hint', left(public.ai_mask(btrim(coalesce(p ->> 'hint', ''))), 300),
        'tone', case when p ->> 'tone' in ('formal', 'urgent') then p ->> 'tone' else 'friendly' end,
        'language', case when p ->> 'language' = 'en' then 'en' else 'bn' end,
        'parts', case when p ->> 'parts' in ('2', '3') then (p ->> 'parts')::int else 1 end,
        'draft', left(public.ai_mask(coalesce(p ->> 'draft', '')), 1000),
        'group', case when p ->> 'group' in ('not_now', 'admitted') then p ->> 'group' else 'active' end,
        'audience', case when (p ->> 'audience') ~ '^[0-9]{1,6}$' then (p ->> 'audience')::int end,
        'filter_label', left(public.ai_mask(coalesce(p ->> 'filter_label', '')), 200)))
    returning id into jid;
    perform private.ai_kick(true);
    return jid;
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
        then 'failed' else j.status end, 'drafts', j.drafts);
end
$$;

-- For the worker only.
create or replace function public.sms_ai_claim(p_limit integer default 3)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    r public.sms_ai_jobs;
    cfg jsonb;
    provs jsonb;
    out_ jsonb := '[]';
begin
    update public.sms_ai_jobs set status = case when tries >= 2 then 'failed' else 'pending' end
    where status = 'working' and started_at < now() - interval '2 minutes';
    for r in select * from public.sms_ai_jobs where status = 'pending' order by created_at
        limit least(greatest(coalesce(p_limit, 3), 1), 5) for update skip locked
    loop
        provs := private.sms_ai_providers(r.institution_id);
        if jsonb_array_length(provs) = 0 or r.created_at < now() - interval '5 minutes' then
            update public.sms_ai_jobs set status = 'failed', error = 'No AI could answer.', done_at = now() where id = r.id;
            continue;
        end if;
        cfg := private.ai_chance_cfg(r.institution_id);
        update public.sms_ai_jobs set status = 'working', started_at = now(), tries = tries + 1 where id = r.id;
        out_ := out_ || jsonb_build_array(jsonb_build_object(
            'id', r.id, 'institution_id', r.institution_id, 'providers', provs,
            'keys', (select coalesce(jsonb_object_agg(s.provider, k.api_key), '{}')
                     from public.ai_provider_status s join private.ai_keys k on k.status_id = s.id
                     where s.institution_id = r.institution_id and provs ? s.provider),
            'model', coalesce(cfg ->> 'model', 'claude-sonnet-5-5'), 'gemini_model', private.ai_gemini_model(r.institution_id),
            'ask', r.ask || jsonb_build_object('institution', (select i.name from public.institutions i where i.id = r.institution_id),
                'courses', (select coalesce(jsonb_agg(c.name order by c.sort_order, c.name), '[]') from public.courses c
                            where c.institution_id = r.institution_id and coalesce(c.is_active, true)))));
    end loop;
    return out_;
end
$$;

create or replace function public.sms_ai_save(p_id uuid, p_drafts jsonb, p_error text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    ok jsonb := (select coalesce(jsonb_agg(left(btrim(x), 1000)), '[]')
                 from (select x from jsonb_array_elements_text(case when jsonb_typeof(p_drafts) = 'array' then p_drafts else '[]' end) x
                       where btrim(x) <> '' limit 3) d);
begin
    update public.sms_ai_jobs set drafts = ok, status = case when jsonb_array_length(ok) > 0 then 'done' else 'failed' end,
        error = left(p_error, 500), done_at = now()
    where id = p_id and status = 'working';
end
$$;

-- ---------------------------------------------------------------------------
-- Sign in with a code to the mobile. The Edge Function otp-login calls the last two; nobody else can.
-- ---------------------------------------------------------------------------

update public.setting_definitions set
    schema = jsonb_set(schema, '{properties,sms_sign_in}', '{"type": "boolean"}'),
    default_value = default_value || '{"sms_sign_in": false}'
where key = 'security_policy';

-- lint: platform-table login_otps
create table public.login_otps (
    id bigint generated always as identity primary key,
    phone text not null,
    -- null: a number that may not sign in this way; kept so the answer and the waiting time are the same
    user_id uuid references auth.users (id) on delete cascade,
    ip text not null default '' check (length(ip) <= 64),
    code_hash text,
    tries integer not null default 0,
    sent_at timestamptz not null default now(),
    expires_at timestamptz not null,
    used_at timestamptz
);
create index login_otps_phone_idx on public.login_otps (phone, sent_at desc);
create index login_otps_ip_idx on public.login_otps (ip, sent_at desc);
alter table public.login_otps enable row level security;
revoke all on public.login_otps from public, anon, authenticated;

create or replace function private.sms_sign_in_on(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((private.setting(p_institution_id, 'security_policy') ->> 'sms_sign_in')::boolean, false)
       and private.module_enabled(p_institution_id, 'sms')
       and exists (select 1 from public.sms_senders s where s.institution_id = p_institution_id
                   and s.provider_id = private.sms_ready(p_institution_id) and s.is_active)
$$;

-- Who a number may sign in as, and through which institution's SMS. Whoever runs an institution's SMS account could read
-- the code, so never a Super Admin, a platform admin, a person in more than one institution, or one with two-step sign-in.
create or replace function private.otp_login_person(p_phone text)
returns table (user_id uuid, institution_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
    select p.id, m.institution_id
    from public.profiles p
    join public.memberships m on m.user_id = p.id and m.status = 'active'
    join public.institutions i on i.id = m.institution_id and i.status in ('trial', 'active', 'past_due', 'grace')
    where p.phone = p_phone and p.deleted_at is null and m.role_key <> 'owner'
      and not exists (select 1 from public.memberships o where o.user_id = p.id and o.status = 'active' and o.id <> m.id)
      and not exists (select 1 from public.platform_admins a where a.user_id = p.id)
      and exists (select 1 from auth.users u where u.id = p.id and u.email_confirmed_at is not null)
      and not exists (select 1 from auth.mfa_factors f where f.user_id = p.id and f.status::text = 'verified')
      and private.mfa_required_since(m.institution_id, p.id) is null
      and private.sms_sign_in_on(m.institution_id)
$$;

-- Shows "Sign in with an SMS code" on the sign-in screen when any institution has it on.
create or replace function public.otp_login_ready()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from public.app_settings s where s.key = 'security_policy'
        and (s.value ->> 'sms_sign_in')::boolean and private.sms_sign_in_on(s.institution_id))
$$;

-- Sends a code. Always the same answer, whether or not the number may sign in: {ok, wait} or {ok: false, error, wait}.
create or replace function public.otp_login_start(p_phone text, p_ip text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    num text := public.bd_mobile(p_phone);
    addr text := left(coalesce(p_ip, ''), 64);
    who record;
    last_at timestamptz;
    code text;
    inst_name text;
    was_sent boolean := false;
begin
    if num is null then
        return jsonb_build_object('ok', false, 'error', 'bad_number');
    end if;
    -- one send at a time per number
    perform pg_advisory_xact_lock(hashtextextended('otp-login:' || num, 0));
    select max(o.sent_at) into last_at from public.login_otps o where o.phone = num;
    if last_at > now() - interval '30 seconds' then
        return jsonb_build_object('ok', false, 'error', 'wait', 'wait', ceil(extract(epoch from last_at + interval '30 seconds' - now()))::int);
    end if;
    if (select count(*) from public.login_otps o where o.phone = num and o.sent_at > now() - interval '10 minutes') >= 3
       or (select count(*) from public.login_otps o where o.phone = num and o.sent_at > now() - interval '1 day') >= 10
       or (select count(*) from public.login_otps o where o.ip = addr and o.sent_at > now() - interval '1 hour') >= 30 then
        return jsonb_build_object('ok', false, 'error', 'too_many');
    end if;
    update public.login_otps o set expires_at = now() where o.phone = num and o.used_at is null and o.expires_at > now();
    select * into who from private.otp_login_person(num);
    if who.user_id is not null
       and (select count(*) from public.login_otps o join public.memberships m on m.user_id = o.user_id and m.status = 'active'
            where m.institution_id = who.institution_id and o.sent_at > now() - interval '1 hour') < 300 then
        code := lpad(((('x' || encode(extensions.gen_random_bytes(4), 'hex'))::bit(32)::bigint) % 1000000)::text, 6, '0');
        select coalesce(nullif(private.setting(i.id, 'branding') ->> 'short_name', ''), i.name) into inst_name
        from public.institutions i where i.id = who.institution_id;
        was_sent := private.self_sms(who.institution_id, null, num,
            code || ' — ' || inst_name || ' সাইন-ইন কোড। ৫ মিনিট কাজ করবে। কাউকে দেবেন না।');
        if was_sent then
            -- the request to the company is already on its way; the history must not show the code to admins
            update public.sms_messages m set body = replace(m.body, code, '••••••')
            where m.institution_id = who.institution_id and m.phone = num and m.created_at >= now() and m.body like code || ' — %';
            update public.sms_batches b set message = replace(b.message, code, '••••••'), name = 'Sign-in code'
            where b.institution_id = who.institution_id and b.audience = 'otp' and b.created_at >= now() and b.message like code || ' — %';
            perform private.user_event(who.user_id, 'otp_login_sent', '{}');
        end if;
    end if;
    insert into public.login_otps (phone, user_id, ip, code_hash, expires_at)
    values (num, case when was_sent then who.user_id end, addr,
        case when was_sent then private.sha256_hex(num || ':' || code) end, now() + interval '5 minutes');
    return jsonb_build_object('ok', true, 'wait', 30);
end
$$;

-- Checks a code: works once, for 5 minutes, with 5 tries. {ok, user_id, email} for the Edge Function, else {ok: false}.
create or replace function public.otp_login_check(p_phone text, p_code text, p_ip text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    num text := public.bd_mobile(p_phone);
    given text := translate(btrim(coalesce(p_code, '')), '০১২৩৪৫৬৭৮৯', '0123456789');
    o public.login_otps;
    v_email text;
begin
    select * into o from public.login_otps x where x.phone = num and x.used_at is null and x.expires_at > now()
    order by x.sent_at desc, x.id desc limit 1 for update;
    if o.id is null then
        return jsonb_build_object('ok', false, 'error', 'expired');
    end if;
    if o.tries >= 5 then
        return jsonb_build_object('ok', false, 'error', 'too_many');
    end if;
    update public.login_otps set tries = tries + 1 where id = o.id;
    if o.code_hash is null or given !~ '^[0-9]{6}$' or o.code_hash <> private.sha256_hex(num || ':' || given) then
        return jsonb_build_object('ok', false, 'error', 'wrong');
    end if;
    update public.login_otps set used_at = now() where id = o.id;
    -- still the same person's number, and still allowed
    if not exists (select 1 from private.otp_login_person(num) w where w.user_id = o.user_id) then
        return jsonb_build_object('ok', false, 'error', 'expired');
    end if;
    select u.email into v_email from auth.users u where u.id = o.user_id;
    if v_email is null then
        return jsonb_build_object('ok', false, 'error', 'expired');
    end if;
    perform private.user_event(o.user_id, 'otp_login_used', jsonb_build_object('ip', left(coalesce(p_ip, ''), 64)));
    return jsonb_build_object('ok', true, 'user_id', o.user_id, 'email', v_email);
end
$$;

create or replace function private.ai_has_work()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from public.ai_provider_status where test_state = 'pending')
        or exists (select 1 from public.lead_chances c where c.status = 'pending' and c.due_at <= now()
                   and private.ai_chance_ready(c.institution_id)
                   and (c.queue_kind in ('check', 'group_now') or (private.ai_chance_plan(c.institution_id) ->> 'budget_ok')::boolean
                        or (private.ai_chance_plan(c.institution_id) ->> 'free')::boolean))
        or exists (select 1 from public.admission_credits c where c.status = 'pending' and c.due_at <= now()
                   and private.ai_credit_ready(c.institution_id)
                   and (c.queue_kind = 'redo' or (private.ai_credit_plan(c.institution_id) ->> 'budget_ok')::boolean
                        or (private.ai_credit_plan(c.institution_id) ->> 'free')::boolean))
        or exists (select 1 from public.supervisor_ai_jobs j where j.status = 'pending' and j.due_at <= now()
                   and private.sup_ai_ready(j.institution_id))
        or exists (select 1 from public.sms_ai_jobs j where j.status = 'pending')
        or exists (select 1 from public.supervisor_chat_messages m where m.status = 'pending' and private.sup_chat_ready(m.institution_id))
$$;

-- Old sign-in codes and drafts go with the old two-step codes.
create or replace function private.mfa_codes_cleanup()
returns void
language sql
security definer
set search_path = ''
as $$
    delete from public.login_otps where sent_at < now() - interval '7 days';
    delete from public.sms_ai_jobs where created_at < now() - interval '7 days';
    delete from public.mfa_codes where sent_at < now() - interval '7 days'
$$;

revoke all on function private.sms_ai_providers(uuid), private.sms_sign_in_on(uuid), private.otp_login_person(text)
    from public, anon, authenticated;
revoke all on function public.sms_ai_can(), public.sms_ai_ask(jsonb), public.sms_ai_result(uuid) from public, anon;
grant execute on function public.sms_ai_can(), public.sms_ai_ask(jsonb), public.sms_ai_result(uuid) to authenticated;
revoke all on function public.sms_ai_claim(integer), public.sms_ai_save(uuid, jsonb, text),
    public.otp_login_start(text, text), public.otp_login_check(text, text, text) from public, anon, authenticated;
grant execute on function public.sms_ai_claim(integer), public.sms_ai_save(uuid, jsonb, text),
    public.otp_login_start(text, text), public.otp_login_check(text, text, text) to service_role;
revoke all on function public.otp_login_ready() from public;
grant execute on function public.otp_login_ready() to anon, authenticated;
