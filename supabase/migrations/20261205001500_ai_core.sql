-- 7-A: the AI foundation (§7.1 6.1–6.2, §7.2): each institution brings its own Claude and / or Gemini key
-- (kept on the server only), switches each provider on or off, sets a monthly budget, and sees the hint,
-- the test result and what was spent. The work itself runs in the Edge Function `ai-worker`, woken by
-- pg_net (cron `ai-tick` and right after an action). D204.

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('ai',
     '{"type": "object", "additionalProperties": false, "properties": {
        "providers": {"type": "object", "additionalProperties": false, "properties": {
            "claude": {"type": "object", "additionalProperties": false, "properties": {"on": {"type": "boolean"}}},
            "gemini": {"type": "object", "additionalProperties": false, "properties": {
                "on": {"type": "boolean"},
                "model": {"type": "string", "maxLength": 80}}}}},
        "monthly_budget": {"type": "number", "minimum": 0, "maximum": 100000}}}',
     '{"providers": {"claude": {"on": true}, "gemini": {"on": false, "model": ""}}, "monthly_budget": 80}',
     'AI (§7.1 6.1): which AI companies are used, the Gemini model and the Claude budget per month in US dollars (0 = no limit).',
     'settings.manage');

-- ---------------------------------------------------------------------------
-- Tables (server only; the app reads them through RPCs)
-- ---------------------------------------------------------------------------

create table public.ai_provider_status (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    provider text not null check (provider in ('claude', 'gemini')),
    key_hint text check (length(key_hint) <= 20),
    key_set_at timestamptz,
    key_set_by uuid references auth.users (id) on delete set null,
    last_ok_at timestamptz,
    -- key_refused | no_credit | busy | quota | error
    last_problem text check (last_problem in ('key_refused', 'no_credit', 'busy', 'quota', 'error')),
    last_problem_at timestamptz,
    last_error text check (length(last_error) <= 500),
    paused_until timestamptz,
    test_state text not null default 'none' check (test_state in ('none', 'pending', 'working', 'ok', 'failed')),
    test_requested_at timestamptz,
    test_started_at timestamptz,
    test_at timestamptz,
    -- Gemini: the Flash models the key may use, best first; model_auto is used when the chosen one is gone
    models jsonb not null default '[]',
    model_auto text check (length(model_auto) <= 80),
    unique (institution_id, provider)
);
alter table public.ai_provider_status enable row level security;
revoke all on public.ai_provider_status from anon, authenticated;

-- The key never leaves the server: a private table, no API access at all (the status row carries the institution).
-- lint: platform-table ai_keys
create table private.ai_keys (
    status_id uuid primary key references public.ai_provider_status (id) on delete cascade,
    api_key text not null check (length(api_key) between 10 and 300)
);
alter table private.ai_keys enable row level security;
revoke all on private.ai_keys from public, anon, authenticated;

-- The ledger: one row per day, feature, provider and model.
create table public.ai_usage_daily (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    day date not null,
    feature text not null check (feature ~ '^[a-z_]{1,30}$'),
    provider text not null check (provider in ('claude', 'gemini')),
    model text not null check (length(model) between 1 and 80),
    runs integer not null default 0,
    tokens_in bigint not null default 0,
    tokens_out bigint not null default 0,
    cache_read bigint not null default 0,
    cache_write bigint not null default 0,
    cost_usd numeric(14, 6) not null default 0,
    primary key (institution_id, day, feature, provider, model)
);
alter table public.ai_usage_daily enable row level security;
revoke all on public.ai_usage_daily from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

create or replace function private.ai_cfg(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(private.setting(p_institution_id, 'ai'), '{}')
$$;

create or replace function private.ai_admin()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() or not public.has_permission('settings.manage') then
        raise exception 'Only admins can change the AI settings.' using errcode = '42501';
    end if;
    return inst;
end
$$;

-- Price per 1M tokens: Haiku 5.5 $0.10 / $0.50, Sonnet 5.5 $2 / $10; cache reads 0.1×, cache writes 1.25× input.
-- Gemini (free tier) costs nothing.
create or replace function private.ai_model_cost(p_provider text, p_model text, p_in bigint, p_out bigint,
    p_cache_read bigint default 0, p_cache_write bigint default 0)
returns numeric
language sql
immutable
set search_path = ''
as $$
    select case
        when p_provider <> 'claude' then 0::numeric
        else (coalesce(p_in, 0) * pin + coalesce(p_cache_read, 0) * pin * 0.1 + coalesce(p_cache_write, 0) * pin * 1.25
              + coalesce(p_out, 0) * pout) / 1000000.0
    end
    from (select case when p_model like 'claude-haiku%' then 0.10 else 2.0 end as pin,
                 case when p_model like 'claude-haiku%' then 0.50 else 10.0 end as pout) x
$$;

-- Claude money spent this calendar month in the institution's time zone.
create or replace function private.ai_month_spent(p_institution_id uuid)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(sum(u.cost_usd), 0)
    from public.ai_usage_daily u, public.institutions i
    where i.id = p_institution_id and u.institution_id = i.id and u.provider = 'claude'
      and u.day >= date_trunc('month', (now() at time zone i.time_zone))::date
$$;

create or replace function private.ai_budget_ok(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((private.ai_cfg(p_institution_id) ->> 'monthly_budget')::numeric, 80) = 0
        or private.ai_month_spent(p_institution_id) < coalesce((private.ai_cfg(p_institution_id) ->> 'monthly_budget')::numeric, 80)
$$;

-- The Gemini model in use: the chosen one while the key may use it, else the best one the test found.
create or replace function private.ai_gemini_model(p_institution_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select case
        when chosen <> '' and (jsonb_array_length(s.models) = 0 or s.models ? chosen) then chosen
        else coalesce(s.model_auto, nullif(chosen, ''))
    end
    from (select coalesce(private.ai_cfg(p_institution_id) #>> '{providers,gemini,model}', '') as chosen) c
    left join public.ai_provider_status s on s.institution_id = p_institution_id and s.provider = 'gemini'
$$;

-- Ready: the AI module is on, the provider is switched on, a key is stored, it was not refused or out of
-- credit, it is not resting, and Gemini has a model.
create or replace function private.ai_provider_ready(p_institution_id uuid, p_provider text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select private.module_enabled(p_institution_id, 'ai')
       and coalesce((private.ai_cfg(p_institution_id) #>> array['providers', p_provider, 'on'])::boolean, p_provider = 'claude')
       and exists (select 1 from private.ai_keys k join public.ai_provider_status s2 on s2.id = k.status_id where s2.institution_id = p_institution_id and s2.provider = p_provider)
       and not exists (select 1 from public.ai_provider_status s
                       where s.institution_id = p_institution_id and s.provider = p_provider
                         and (s.last_problem in ('key_refused', 'no_credit') or s.paused_until > now()))
       and (p_provider <> 'gemini' or private.ai_gemini_model(p_institution_id) is not null)
$$;

-- Why a provider is not ready, for the screens: ready | module_off | off | no_key | refused | no_credit | resting | no_model.
create or replace function private.ai_provider_state(p_institution_id uuid, p_provider text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select case
        when not private.module_enabled(p_institution_id, 'ai') then 'module_off'
        when not coalesce((private.ai_cfg(p_institution_id) #>> array['providers', p_provider, 'on'])::boolean, p_provider = 'claude') then 'off'
        when not exists (select 1 from private.ai_keys k join public.ai_provider_status s2 on s2.id = k.status_id where s2.institution_id = p_institution_id and s2.provider = p_provider) then 'no_key'
        when s.last_problem = 'key_refused' then 'refused'
        when s.last_problem = 'no_credit' then 'no_credit'
        when s.paused_until > now() then 'resting'
        when p_provider = 'gemini' and private.ai_gemini_model(p_institution_id) is null then 'no_model'
        else 'ready'
    end
    from (select 1) one
    left join public.ai_provider_status s on s.institution_id = p_institution_id and s.provider = p_provider
$$;

-- The plan for one feature mode (§7.1 6.1): which providers to try, in order, and whether the budget allows
-- Claude. Modes: claude | gemini | gemini_then_claude | compare.
create or replace function private.ai_feature_plan(p_institution_id uuid, p_mode text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    c boolean := private.ai_provider_ready(p_institution_id, 'claude');
    g boolean := private.ai_provider_ready(p_institution_id, 'gemini');
    budget boolean := private.ai_budget_ok(p_institution_id);
    order_ text[];
    usable text[];
begin
    order_ := case coalesce(p_mode, 'claude')
        when 'gemini' then array['gemini']
        when 'gemini_then_claude' then array['gemini', 'claude']
        when 'compare' then array['claude', 'gemini']
        else array['claude']
    end;
    usable := array(select p from unnest(order_) p where (p = 'claude' and c) or (p = 'gemini' and g));
    return jsonb_build_object(
        'mode', coalesce(p_mode, 'claude'),
        'providers', to_jsonb(usable),
        'budget_ok', budget,
        -- free when the first provider tried is Gemini, or Claude is not in the plan at all
        'free', coalesce(usable[1] = 'gemini' and p_mode <> 'compare', true));
end
$$;

-- Privacy rule for every AI call (§7.1 6.1): phone numbers (Bangladeshi mobiles in any notation, also in
-- Bangla digits, landlines, foreign numbers, any run of 10+ digits) and e-mail addresses are masked.
create or replace function public.ai_mask(p_text text)
returns text
language sql
immutable
set search_path = ''
as $$
    select regexp_replace(regexp_replace(regexp_replace(regexp_replace(
        translate(coalesce(p_text, ''), '০১২৩৪৫৬৭৮৯', '0123456789'),
        '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}', '[email]', 'g'),
        '(\+|\m)(00)?(\d[\s.()-]{0,2}){9,}\d', '[phone]', 'g'),
        '(\+|\m)(\+?88)?01[3-9]\d{2}[\s-]?\d{3}[\s-]?\d{3}\M', '[phone]', 'g'),
        '\m0\d{1,4}[\s-]\d{5,8}\M', '[phone]', 'g')
$$;

-- ---------------------------------------------------------------------------
-- Waking the worker
-- ---------------------------------------------------------------------------

-- Anything for the worker? Later parts (chance, credit, supervisor) extend this.
create or replace function private.ai_has_work()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from public.ai_provider_status where test_state = 'pending')
$$;

-- POSTs to the Edge Function `ai-worker` with the internal function secret (the same one push-send uses).
-- Returns 'kicked', 'idle' or why it could not.
create or replace function private.ai_kick(p_force boolean default false)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    url text;
    secret text;
begin
    if not p_force and not private.ai_has_work() then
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
                 headers := jsonb_build_object(''content-type'', ''application/json'', ''x-ai-secret'', $2),
                 timeout_milliseconds := 5000)'
        using rtrim(url, '/') || '/functions/v1/ai-worker', secret;
    return 'kicked';
end
$$;

-- Cron `ai-tick` (every minute): give back stuck work, then wake the worker when something can run.
create or replace function private.ai_tick()
returns text
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.ai_provider_status set test_state = 'failed', test_at = now(), last_error = 'The test did not finish.'
    where test_state = 'working' and test_started_at < now() - interval '5 minutes';
    update public.ai_provider_status set test_state = 'failed', test_at = now(), last_error = 'The AI worker is not set up on the server.'
    where test_state = 'pending' and test_requested_at < now() - interval '10 minutes';
    return private.ai_kick(false);
end
$$;

do $$
begin
    if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
        create extension if not exists pg_cron;
        perform cron.schedule('ai-tick', '* * * * *', 'select private.ai_tick()');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Admin (Settings → AI)
-- ---------------------------------------------------------------------------

create or replace function private.ai_provider_json(p_institution_id uuid, p_provider text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'state', private.ai_provider_state(p_institution_id, p_provider),
        'key_set', exists (select 1 from private.ai_keys k join public.ai_provider_status s2 on s2.id = k.status_id where s2.institution_id = p_institution_id and s2.provider = p_provider),
        'key_hint', s.key_hint,
        'key_set_at', s.key_set_at,
        'last_ok_at', s.last_ok_at,
        'last_problem', s.last_problem,
        'last_problem_at', s.last_problem_at,
        'last_error', s.last_error,
        'paused_until', s.paused_until,
        'test_state', coalesce(s.test_state, 'none'),
        'test_at', s.test_at,
        'models', coalesce(s.models, '[]'),
        'model', case when p_provider = 'gemini' then private.ai_gemini_model(p_institution_id) end,
        'month', (select jsonb_build_object('runs', coalesce(sum(u.runs), 0), 'tokens_in', coalesce(sum(u.tokens_in + u.cache_read + u.cache_write), 0),
                         'tokens_out', coalesce(sum(u.tokens_out), 0), 'cost', round(coalesce(sum(u.cost_usd), 0), 4))
                  from public.ai_usage_daily u, public.institutions i
                  where i.id = p_institution_id and u.institution_id = i.id and u.provider = p_provider
                    and u.day >= date_trunc('month', (now() at time zone i.time_zone))::date),
        'today', (select coalesce(sum(u.runs), 0)
                  from public.ai_usage_daily u, public.institutions i
                  where i.id = p_institution_id and u.institution_id = i.id and u.provider = p_provider
                    and u.day = (now() at time zone i.time_zone)::date))
    from (select 1) one
    left join public.ai_provider_status s on s.institution_id = p_institution_id and s.provider = p_provider
$$;

create or replace function public.ai_get()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.ai_admin();
    cfg jsonb := private.ai_cfg(inst);
begin
    return jsonb_build_object(
        'module_on', private.module_enabled(inst, 'ai'),
        'worker', to_regprocedure('net.http_post(text,jsonb,jsonb,jsonb,integer)') is not null,
        'settings', cfg,
        'claude', private.ai_provider_json(inst, 'claude'),
        'gemini', private.ai_provider_json(inst, 'gemini'),
        'month_spent', round(private.ai_month_spent(inst), 4),
        'budget', coalesce((cfg ->> 'monthly_budget')::numeric, 80),
        'budget_ok', private.ai_budget_ok(inst));
end
$$;

-- Saves a key (it is checked right away) — Claude keys start with sk-ant-, Gemini keys with AIza.
create or replace function public.ai_key_set(p_provider text, p_key text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.ai_admin();
    v text := btrim(coalesce(p_key, ''));
    sid uuid;
begin
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    if p_provider = 'claude' then
        if v !~ '^sk-ant-[A-Za-z0-9_-]{20,250}$' then
            raise exception 'This does not look like a Claude key. It starts with sk-ant-.' using errcode = '22023';
        end if;
    elsif p_provider = 'gemini' then
        if v !~ '^AIza[A-Za-z0-9_-]{20,100}$' then
            raise exception 'This does not look like a Gemini key. It starts with AIza.' using errcode = '22023';
        end if;
    else
        raise exception 'Unknown AI company.' using errcode = '22023';
    end if;
    insert into public.ai_provider_status (institution_id, provider, key_hint, key_set_at, key_set_by, test_state, test_requested_at)
    values (inst, p_provider, case when p_provider = 'claude' then 'sk-ant-…' else 'AIza…' end || right(v, 4), now(), auth.uid(),
            'pending', now())
    on conflict (institution_id, provider) do update set key_hint = excluded.key_hint, key_set_at = now(), key_set_by = auth.uid(),
        last_problem = null, last_problem_at = null, last_error = null, paused_until = null, last_ok_at = null,
        test_state = 'pending', test_requested_at = now(), test_started_at = null
    returning id into sid;
    insert into private.ai_keys (status_id, api_key) values (sid, v)
    on conflict (status_id) do update set api_key = excluded.api_key;
    perform private.audit(inst, 'ai.key_set', 'ai_keys', p_provider, null, jsonb_build_object('provider', p_provider));
    perform private.ai_kick(true);
    return private.ai_provider_json(inst, p_provider);
end
$$;

create or replace function public.ai_key_remove(p_provider text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.ai_admin();
begin
    delete from private.ai_keys k using public.ai_provider_status s where k.status_id = s.id and s.institution_id = inst and s.provider = p_provider;
    update public.ai_provider_status set key_hint = null, key_set_at = null, last_ok_at = null, last_problem = null,
        last_problem_at = null, last_error = null, paused_until = null, test_state = 'none', models = '[]', model_auto = null
    where institution_id = inst and provider = p_provider;
    perform private.audit(inst, 'ai.key_removed', 'ai_keys', p_provider, null, jsonb_build_object('provider', p_provider));
end
$$;

create or replace function public.ai_key_test(p_provider text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.ai_admin();
begin
    if not exists (select 1 from private.ai_keys k join public.ai_provider_status s on s.id = k.status_id
                   where s.institution_id = inst and s.provider = p_provider) then
        raise exception 'Save a key first.' using errcode = '22023';
    end if;
    update public.ai_provider_status set test_state = 'pending', test_requested_at = now(), test_started_at = null
    where institution_id = inst and provider = p_provider;
    perform private.ai_kick(true);
    return private.ai_provider_json(inst, p_provider);
end
$$;

-- ---------------------------------------------------------------------------
-- Worker (service role)
-- ---------------------------------------------------------------------------

-- Key tests waiting, with the key (the worker never stores it).
create or replace function public.ai_worker_tests_claim(p_limit integer default 10)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    result jsonb;
begin
    with due as (
        select s.institution_id, s.provider from public.ai_provider_status s
        where s.test_state = 'pending'
        order by s.test_requested_at
        limit least(greatest(coalesce(p_limit, 10), 1), 50)
        for update skip locked
    ), claimed as (
        update public.ai_provider_status s set test_state = 'working', test_started_at = now()
        from due where s.institution_id = due.institution_id and s.provider = due.provider
        returning s.id, s.institution_id, s.provider
    )
    select coalesce(jsonb_agg(jsonb_build_object('institution_id', c.institution_id, 'provider', c.provider, 'key', k.api_key)), '[]')
    into result
    from claimed c join private.ai_keys k on k.status_id = c.id;
    return result;
end
$$;

-- A test result. Gemini passes the Flash models the key may use, best first; when the chosen model is
-- gone (or none was chosen) the best one is used.
create or replace function public.ai_worker_test_done(p_institution_id uuid, p_provider text, p_ok boolean,
    p_problem text default null, p_error text default null, p_models jsonb default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    update public.ai_provider_status set
        test_state = case when p_ok then 'ok' else 'failed' end,
        test_at = now(),
        last_ok_at = case when p_ok then now() else last_ok_at end,
        last_problem = case when p_ok then null else coalesce(p_problem, 'error') end,
        last_problem_at = case when p_ok then last_problem_at else now() end,
        last_error = case when p_ok then null else left(p_error, 500) end,
        paused_until = case when p_ok then null else paused_until end,
        models = case when p_models is not null and jsonb_typeof(p_models) = 'array' then p_models else models end,
        model_auto = case when p_models is not null and jsonb_typeof(p_models) = 'array' then p_models ->> 0 else model_auto end
    where institution_id = p_institution_id and provider = p_provider;
end
$$;

-- A problem met while working: key_refused / no_credit stop the provider until the key is changed or
-- tested again; busy changes nothing; quota rests it (Gemini: 15 minutes).
create or replace function public.ai_worker_problem(p_institution_id uuid, p_provider text, p_problem text, p_error text,
    p_pause_minutes integer default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into public.ai_provider_status (institution_id, provider) values (p_institution_id, p_provider)
    on conflict do nothing;
    update public.ai_provider_status set
        last_problem = case when p_problem in ('key_refused', 'no_credit', 'busy', 'quota', 'error') then p_problem else 'error' end,
        last_problem_at = now(),
        last_error = left(p_error, 500),
        paused_until = case when p_pause_minutes is not null
                            then now() + make_interval(mins => least(greatest(p_pause_minutes, 1), 1440)) else paused_until end
    where institution_id = p_institution_id and provider = p_provider;
end
$$;

-- A call that worked: the ledger, and the provider is fine again (unless it was refused meanwhile).
create or replace function public.ai_worker_usage(p_institution_id uuid, p_feature text, p_provider text, p_model text,
    p_in bigint, p_out bigint, p_cache_read bigint default 0, p_cache_write bigint default 0)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_day date := (select (now() at time zone time_zone)::date from public.institutions where id = p_institution_id);
begin
    insert into public.ai_usage_daily (institution_id, day, feature, provider, model, runs, tokens_in, tokens_out, cache_read, cache_write, cost_usd)
    values (p_institution_id, v_day, p_feature, p_provider, p_model, 1, coalesce(p_in, 0), coalesce(p_out, 0),
            coalesce(p_cache_read, 0), coalesce(p_cache_write, 0),
            private.ai_model_cost(p_provider, p_model, p_in, p_out, p_cache_read, p_cache_write))
    on conflict (institution_id, day, feature, provider, model) do update set
        runs = public.ai_usage_daily.runs + 1,
        tokens_in = public.ai_usage_daily.tokens_in + excluded.tokens_in,
        tokens_out = public.ai_usage_daily.tokens_out + excluded.tokens_out,
        cache_read = public.ai_usage_daily.cache_read + excluded.cache_read,
        cache_write = public.ai_usage_daily.cache_write + excluded.cache_write,
        cost_usd = public.ai_usage_daily.cost_usd + excluded.cost_usd;
    update public.ai_provider_status set last_ok_at = now(),
        last_problem = case when last_problem in ('busy', 'quota', 'error') then null else last_problem end
    where institution_id = p_institution_id and provider = p_provider;
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.ai_get(), public.ai_key_set(text, text), public.ai_key_remove(text), public.ai_key_test(text),
    public.ai_worker_tests_claim(integer), public.ai_worker_test_done(uuid, text, boolean, text, text, jsonb),
    public.ai_worker_problem(uuid, text, text, text, integer),
    public.ai_worker_usage(uuid, text, text, text, bigint, bigint, bigint, bigint), public.ai_mask(text)
    from public, anon;
grant execute on function public.ai_get(), public.ai_key_set(text, text), public.ai_key_remove(text), public.ai_key_test(text)
    to authenticated;
revoke execute on function public.ai_worker_tests_claim(integer), public.ai_worker_test_done(uuid, text, boolean, text, text, jsonb),
    public.ai_worker_problem(uuid, text, text, text, integer),
    public.ai_worker_usage(uuid, text, text, text, bigint, bigint, bigint, bigint), public.ai_mask(text)
    from authenticated;
grant execute on function public.ai_worker_tests_claim(integer), public.ai_worker_test_done(uuid, text, boolean, text, text, jsonb),
    public.ai_worker_problem(uuid, text, text, text, integer),
    public.ai_worker_usage(uuid, text, text, text, bigint, bigint, bigint, bigint), public.ai_mask(text)
    to service_role;
revoke execute on function private.ai_cfg(uuid), private.ai_admin(), private.ai_model_cost(text, text, bigint, bigint, bigint, bigint),
    private.ai_month_spent(uuid), private.ai_budget_ok(uuid), private.ai_gemini_model(uuid), private.ai_provider_ready(uuid, text),
    private.ai_provider_state(uuid, text), private.ai_feature_plan(uuid, text), private.ai_has_work(), private.ai_kick(boolean),
    private.ai_tick(), private.ai_provider_json(uuid, text)
    from public, anon, authenticated;
