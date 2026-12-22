-- D321: the platform's own SMS sender and AI keys, paid for with credits (§5.2, §7.1, §8.5.8).

update public.setting_definitions set schema = jsonb_set(schema, '{properties,use_platform}', '{"type": "boolean"}'),
    default_value = default_value || '{"use_platform": false}'
where key = 'ai';

-- One row: what the platform offers. The SMS key is never read back; the AI keys are secrets of the ai-worker function.
-- lint: platform-table platform_service
create table private.platform_service (
    id boolean primary key default true check (id),
    sms jsonb not null default '{}' check (jsonb_typeof(sms) = 'object'),
    sms_key text check (length(sms_key) <= 500),
    ai jsonb not null default '{}' check (jsonb_typeof(ai) = 'object'),
    updated_at timestamptz not null default now()
);
alter table private.platform_service enable row level security;
revoke all on private.platform_service from public, anon, authenticated;
insert into private.platform_service default values;

-- "Use the platform's SMS" is a provider row of the institution with no address and no key of its own.
alter table public.sms_providers add column is_platform boolean not null default false;
create unique index sms_providers_one_platform on public.sms_providers (institution_id) where is_platform;
-- Credits spent on this SMS (0 for the institution's own SMS company).
alter table public.sms_messages add column credits integer not null default 0;

create or replace function private.platform_sms_offered()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((select (sms ->> 'on')::boolean and sms_key is not null and sms ? 'send_url' and sms ? 'sender_id'
                     from private.platform_service), false)
$$;

create or replace function private.platform_ai_offers(p_provider text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((select (ai ->> p_provider)::boolean from private.platform_service), false)
$$;

create or replace function private.sms_platform_on(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select private.platform_sms_offered() and exists (select 1 from public.sms_providers
        where institution_id = p_institution_id and is_platform and is_active)
$$;

create or replace function private.ai_platform_on(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((private.ai_cfg(p_institution_id) ->> 'use_platform')::boolean, false)
        and (private.platform_ai_offers('claude') or private.platform_ai_offers('gemini'))
$$;

create or replace function private.credit_left(p_institution_id uuid, p_kind text)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((select balance from public.credit_wallets where institution_id = p_institution_id and kind = p_kind), 0)
$$;

-- credit_use, with one ledger line per ref instead of one per SMS or AI answer.
create or replace function private.credit_spend(p_institution_id uuid, p_kind text, p_n integer, p_ref text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    line uuid;
    before_ uuid;
begin
    -- one spend at a time: the wallet's lock also guards the ledger line
    perform 1 from public.credit_wallets where institution_id = p_institution_id and kind = p_kind for update;
    select id into before_ from public.credit_ledger
    where institution_id = p_institution_id and kind = p_kind and reason = 'usage' and ref = left(p_ref, 120) limit 1;
    if not private.credit_use(p_institution_id, p_kind, p_n, p_ref) then
        return false;
    end if;
    if before_ is not null then
        delete from public.credit_ledger where id = (select id from public.credit_ledger
            where institution_id = p_institution_id and kind = p_kind and reason = 'usage' and ref = left(p_ref, 120) and id <> before_ limit 1)
        returning id into line;
        if line is not null then
            update public.credit_ledger set delta = delta - p_n where id = before_;
        end if;
    end if;
    return true;
end
$$;

-- Gives back credit that was spent for nothing (the SMS company refused the message).
create or replace function private.credit_return(p_institution_id uuid, p_kind text, p_n integer, p_ref text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    lot uuid;
begin
    perform 1 from public.credit_wallets where institution_id = p_institution_id and kind = p_kind for update;
    select id into lot from public.credit_ledger
    where institution_id = p_institution_id and kind = p_kind and delta > 0 and remaining is not null and (expires_at is null or expires_at > now())
    order by expires_at desc nulls first, created_at desc limit 1;
    if lot is null then
        insert into public.credit_ledger (institution_id, kind, delta, reason, ref, remaining, expires_at)
        values (p_institution_id, p_kind, p_n, 'adjustment', left(p_ref, 120), p_n,
            now() + make_interval(months => private.platform_number('credit_expiry_months', 12)));
    else
        update public.credit_ledger set remaining = remaining + p_n where id = lot;
        update public.credit_ledger set delta = delta + p_n
        where id = (select id from public.credit_ledger where institution_id = p_institution_id and kind = p_kind
                    and reason = 'usage' and ref = left(p_ref, 120) limit 1);
    end if;
    update public.credit_wallets set balance = balance + p_n, updated_at = now(), alerted = case when alerted = 0 then null else alerted end
    where institution_id = p_institution_id and kind = p_kind;
end
$$;

-- The keys the ai-worker gets for a job. "platform" stands for the platform's key, which only the worker has.
create or replace function private.ai_job_keys(p_institution_id uuid, p_providers jsonb)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when private.ai_platform_on(p_institution_id)
        then (select coalesce(jsonb_object_agg(p, 'platform'), '{}') from jsonb_array_elements_text(p_providers) p where private.platform_ai_offers(p))
        else (select coalesce(jsonb_object_agg(s.provider, k.api_key), '{}')
              from public.ai_provider_status s join private.ai_keys k on k.status_id = s.id
              where s.institution_id = p_institution_id and p_providers ? s.provider) end
$$;

-- Settings → SMS: use the platform's SMS service, or stop using it.
create or replace function public.sms_platform_use(p_on boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sms_admin();
    prov uuid;
    s jsonb;
begin
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    if p_on then
        if not private.platform_sms_offered() then
            raise exception 'The platform''s SMS service is not available yet.' using errcode = '22023';
        end if;
        select sms into s from private.platform_service;
        update public.sms_providers set is_active = false, updated_at = now() where institution_id = inst and is_active and not is_platform;
        select id into prov from public.sms_providers where institution_id = inst and is_platform;
        if prov is null then
            insert into public.sms_providers (institution_id, name, send_url, is_active, is_platform)
            values (inst, 'SMS credit', 'https://platform.invalid/', true, true) returning id into prov;
        else
            update public.sms_providers set is_active = true, updated_at = now() where id = prov;
        end if;
        if exists (select 1 from public.sms_senders where provider_id = prov) then
            update public.sms_senders set sender_id = s ->> 'sender_id', kind = coalesce(s ->> 'sender_kind', 'masking'), is_active = true, is_default = true
            where provider_id = prov;
        else
            insert into public.sms_senders (institution_id, provider_id, sender_id, kind, is_active, is_default)
            values (inst, prov, s ->> 'sender_id', coalesce(s ->> 'sender_kind', 'masking'), true, true);
        end if;
    else
        update public.sms_providers set is_active = false, updated_at = now() where institution_id = inst and is_platform;
    end if;
    perform private.audit(inst, 'sms.platform_service', 'sms_providers', prov::text, null, jsonb_build_object('on', p_on));
end
$$;

-- Console → Settings → Platform SMS and AI.
create or replace function public.platform_service_get()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.is_platform_admin() then
        raise exception 'Platform access only.' using errcode = '42501';
    end if;
    return (select jsonb_build_object('sms', ps.sms, 'sms_key_set', ps.sms_key is not null, 'ai', ps.ai,
        'sms_users', (select count(*) from public.sms_providers where is_platform and is_active),
        'can_change', public.has_platform_permission('platform.billing')) from private.platform_service ps);
end
$$;

create or replace function public.platform_service_save(p jsonb, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    was private.platform_service;
    s jsonb := coalesce(p -> 'sms', '{}');
    a jsonb := coalesce(p -> 'ai', '{}');
    v_on boolean := coalesce((s ->> 'on')::boolean, false);
    v_url text := btrim(coalesce(s ->> 'send_url', ''));
    v_sender text := btrim(coalesce(s ->> 'sender_id', ''));
    v_kind text := case when s ->> 'sender_kind' = 'non_masking' then 'non_masking' else 'masking' end;
    v_match text := nullif(btrim(coalesce(s ->> 'success_match', '')), '');
    v_key text := nullif(btrim(coalesce(s ->> 'api_key', '')), '');
    v_sms jsonb;
    v_ai jsonb;
begin
    if not public.has_platform_permission('platform.billing') then
        raise exception 'You don''t have permission.' using errcode = '42501';
    end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then
        raise exception 'Give a reason.' using errcode = '22023';
    end if;
    select * into was from private.platform_service for update;
    if v_url <> '' and (v_url !~ '^https?://' or length(v_url) > 1000 or position('{number}' in v_url) = 0 or position('{message}' in v_url) = 0) then
        raise exception 'The send address must start with http:// or https:// and contain {number} and {message}.' using errcode = '22023';
    end if;
    if v_sender <> '' and (case v_kind when 'masking' then v_sender !~ '^[A-Za-z0-9 .&-]{1,11}$' else v_sender !~ '^\+?[0-9]{5,15}$' end) then
        raise exception 'The sender ID is a name of up to 11 letters, or a number.' using errcode = '22023';
    end if;
    if v_match is not null then
        begin
            perform '' ~ v_match;
        exception when others then
            raise exception 'The "sent" pattern is not a valid regular expression.' using errcode = '22023';
        end;
    end if;
    if v_on and (v_url = '' or v_sender = '' or coalesce(v_key, was.sms_key) is null) then
        raise exception 'Platform SMS needs a send address, a sender ID and a key before it is turned on.' using errcode = '22023';
    end if;
    if coalesce((a ->> 'gemini')::boolean, false) and coalesce(btrim(a ->> 'gemini_model'), '') = '' then
        raise exception 'Give the Gemini model.' using errcode = '22023';
    end if;
    v_sms := jsonb_strip_nulls(jsonb_build_object('on', v_on, 'send_url', nullif(v_url, ''), 'sender_id', nullif(v_sender, ''), 'sender_kind', v_kind,
        'method', case when s ->> 'method' = 'POST' then 'POST' else 'GET' end,
        'number_format', case when s ->> 'number_format' in ('0', '880', '+880') then s ->> 'number_format' else '880' end,
        'success_match', left(v_match, 200)));
    v_ai := jsonb_strip_nulls(jsonb_build_object('claude', coalesce((a ->> 'claude')::boolean, false), 'gemini', coalesce((a ->> 'gemini')::boolean, false),
        'gemini_model', nullif(left(btrim(a ->> 'gemini_model'), 80), '')));
    update private.platform_service set sms = v_sms, ai = v_ai, sms_key = coalesce(v_key, sms_key), updated_at = now() where id;
    -- the sender ID the institutions see
    if v_sender <> '' then
        update public.sms_senders x set sender_id = v_sender, kind = v_kind from public.sms_providers y where y.id = x.provider_id and y.is_platform;
    end if;
    perform private.platform_audit_write('platform_service.save', null, left(btrim(p_reason), 300),
        jsonb_build_object('sms', was.sms, 'ai', was.ai), jsonb_build_object('sms', v_sms, 'ai', v_ai, 'key_changed', v_key is not null));
end
$$;

create or replace function private.sms_ready(p_institution_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
    select p.id from public.sms_providers p left join private.sms_provider_keys k on k.provider_id = p.id
    where p.institution_id = p_institution_id and p.is_active
      and case when p.is_platform then private.platform_sms_offered() else k.provider_id is not null end
$$;

create or replace function private.sms_dispatch(p_message bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    m record;
    prov public.sms_providers;
    v_key text;
    url text;
    rid bigint;
    gate jsonb;
    ps private.platform_service;
    charged integer := 0;
begin
    select s.id, s.institution_id, s.phone, s.body, s.ledger_id, b.sender_text, s.parts, s.batch_id into m
    from public.sms_messages s join public.sms_batches b on b.id = s.batch_id
    where s.id = p_message and s.status = 'queued';
    if m.id is null then
        return;
    end if;
    select p.* into prov from public.sms_providers p where p.id = private.sms_ready(m.institution_id);
    if prov.id is null then
        return;
    end if;
    -- a STOP that arrived after queuing still stops it (§1.25.6)
    if m.ledger_id is not null then
        gate := private.message_recheck(m.ledger_id);
        if not coalesce((gate ->> 'allow')::boolean, false) then
            update public.sms_messages set status = 'cancelled', done_at = now(),
                error = 'Not sent: this number asked for no SMS.'
            where id = m.id;
            return;
        end if;
    end if;
    if prov.is_platform then
        -- the platform's own SMS account, paid with the institution's credits: one per part (D321)
        select * into ps from private.platform_service;
        prov.send_url := ps.sms ->> 'send_url';
        prov.method := coalesce(ps.sms ->> 'method', 'GET');
        prov.number_format := coalesce(ps.sms ->> 'number_format', '880');
        m.sender_text := ps.sms ->> 'sender_id';
        v_key := ps.sms_key;
        if not private.credit_spend(m.institution_id, 'sms', m.parts, 'sms:' || m.batch_id) then
            update public.sms_messages set error = 'Waiting for SMS credit' where id = m.id and error is distinct from 'Waiting for SMS credit';
            return;
        end if;
        charged := m.parts;
    else
        select api_key into v_key from private.sms_provider_keys where provider_id = prov.id;
    end if;
    url := replace(replace(replace(replace(prov.send_url,
        '{api_key}', private.url_encode(v_key)),
        '{sender_id}', private.url_encode(m.sender_text)),
        '{number}', private.url_encode(private.sms_number(m.phone, prov.number_format))),
        '{message}', private.url_encode(m.body));
    -- our own number for this SMS, for companies that send it back in the delivery report (D312)
    url := replace(url, '{ref}', m.id::text);
    rid := private.web_request(prov.method, url, 20000);
    if rid is null then
        if charged > 0 then
            perform private.credit_return(m.institution_id, 'sms', charged, 'sms:' || m.batch_id);
        end if;
        update public.sms_messages set status = 'failed', tries = tries + 1, done_at = now(),
            error = 'This server can''t make web requests (pg_net is off).'
        where id = m.id;
        return;
    end if;
    update public.sms_messages set status = 'sending', request_id = rid, credits = charged, error = null,
        provider_ref = case when position('{ref}' in prov.send_url) > 0 then m.id::text end, tries = tries + 1, done_at = now() where id = m.id;
end
$$;

create or replace function private.sms_send_some(p_institution_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    cfg jsonb := private.sms_cfg(p_institution_id);
    mid bigint;
    n integer := 0;
begin
    if not coalesce((cfg ->> 'enabled')::boolean, false) or private.sms_ready(p_institution_id) is null then
        return 0;
    end if;
    -- the platform's service with no credit left: everything waits (D321)
    if private.sms_platform_on(p_institution_id) and private.credit_left(p_institution_id, 'sms') = 0 then
        update public.sms_messages set error = 'Waiting for SMS credit'
        where institution_id = p_institution_id and status = 'queued' and error is distinct from 'Waiting for SMS credit';
        return 0;
    end if;
    for mid in
        select s.id from public.sms_messages s join public.sms_batches b on b.id = s.batch_id
        where s.institution_id = p_institution_id and s.status = 'queued' and b.status = 'sending'
          and (b.scheduled_at is null or b.scheduled_at <= now())
          and (s.not_before is null or s.not_before <= now())
        order by s.id
        limit coalesce((cfg ->> 'per_minute')::int, 60)
        for update of s skip locked
    loop
        perform private.sms_dispatch(mid);
        n := n + 1;
    end loop;
    return n;
end
$$;

create or replace function private.sms_read_answers()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    m record;
    r record;
    problem text;
    n integer := 0;
begin
    for m in select s.id, s.request_id, s.institution_id, s.batch_id, s.credits,
                    case when p.is_platform then (select ps.sms ->> 'success_match' from private.platform_service ps) else p.success_match end as success_match
             from public.sms_messages s
             left join public.sms_batches b on b.id = s.batch_id left join public.sms_providers p on p.id = b.provider_id
             where s.status = 'sending' and s.request_id is not null loop
        select * into r from private.web_answer(m.request_id) a;
        if not found then
            continue;
        end if;
        problem := private.sms_problem(r.status_code, r.content, r.error_msg, r.timed_out, m.success_match);
        update public.sms_messages set status = case when problem is null then 'sent' else 'failed' end,
            http_status = r.status_code, response = left(regexp_replace(coalesce(r.content, ''), '\s+', ' ', 'g'), 1000),
            provider_ref = coalesce(provider_ref, private.sms_ref(r.content)),
            error = problem, sent_at = case when problem is null then now() end, done_at = now()
        where id = m.id;
        -- the SMS company refused it: the credit comes back
        if problem is not null and m.credits > 0 then
            perform private.credit_return(m.institution_id, 'sms', m.credits, 'sms:' || m.batch_id);
            update public.sms_messages set credits = 0 where id = m.id;
        end if;
        n := n + 1;
    end loop;
    -- done_at holds the time it was handed to the SMS company
    update public.sms_messages set status = 'failed', error = 'No answer from the SMS company.', done_at = now()
    where status = 'sending' and done_at < now() - interval '15 minutes';
    return n;
end
$$;

create or replace function public.sms_provider_save(p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sms_admin();
    v_name text := btrim(coalesce(p ->> 'name', ''));
    v_url text := btrim(coalesce(p ->> 'send_url', ''));
    v_balance text := nullif(btrim(coalesce(p ->> 'balance_url', '')), '');
    v_match text := nullif(btrim(coalesce(p ->> 'success_match', '')), '');
    v_key text := nullif(btrim(coalesce(p ->> 'api_key', '')), '');
    v_active boolean := coalesce((p ->> 'is_active')::boolean, false);
    rid uuid;
begin
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    if exists (select 1 from public.sms_providers where id = p_id and institution_id = inst and is_platform) then
        raise exception 'This is the platform''s SMS service. It can''t be edited here.' using errcode = '22023';
    end if;
    if v_name = '' then
        raise exception 'Give the SMS company a name.' using errcode = '22023';
    end if;
    if v_url !~ '^https?://' or position('{number}' in v_url) = 0 or position('{message}' in v_url) = 0 then
        raise exception 'The send address must start with http:// or https:// and contain {number} and {message}.' using errcode = '22023';
    end if;
    if v_balance is not null and v_balance !~ '^https?://' then
        raise exception 'The balance address must start with http:// or https://.' using errcode = '22023';
    end if;
    if v_match is not null then
        begin
            perform '' ~ v_match;
        exception when others then
            raise exception 'The "sent" pattern is not a valid regular expression.' using errcode = '22023';
        end;
    end if;
    if v_active then
        update public.sms_providers set is_active = false, updated_at = now()
        where institution_id = inst and is_active and id is distinct from p_id;
    end if;
    if p_id is null then
        insert into public.sms_providers (institution_id, name, send_url, method, balance_url, number_format, success_match, is_active)
        values (inst, v_name, v_url, coalesce(p ->> 'method', 'GET'), v_balance, coalesce(p ->> 'number_format', '880'), v_match, v_active)
        returning id into rid;
    else
        update public.sms_providers set name = v_name, send_url = v_url, method = coalesce(p ->> 'method', method), balance_url = v_balance,
            number_format = coalesce(p ->> 'number_format', number_format), success_match = v_match, is_active = v_active, updated_at = now()
        where id = p_id and institution_id = inst
        returning id into rid;
        if rid is null then
            raise exception 'SMS company not found.' using errcode = 'P0002';
        end if;
    end if;
    -- an empty key keeps the stored one
    if v_key is not null then
        insert into private.sms_provider_keys (provider_id, api_key) values (rid, v_key)
        on conflict (provider_id) do update set api_key = excluded.api_key;
        update public.sms_providers set key_hint = left(v_key, 3) || '…' || right(v_key, 4) where id = rid;
    end if;
    perform private.audit(inst, 'sms.provider_saved', 'sms_providers', rid::text, null, jsonb_build_object('name', v_name, 'active', v_active,
        'key_changed', v_key is not null));
    return rid;
end
$$;

create or replace function public.sms_provider_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sms_admin();
begin
    if exists (select 1 from public.sms_providers where id = p_id and institution_id = inst and is_platform) then
        raise exception 'This is the platform''s SMS service. It can''t be edited here.' using errcode = '22023';
    end if;
    delete from public.sms_providers where id = p_id and institution_id = inst;
    if not found then
        raise exception 'SMS company not found.' using errcode = 'P0002';
    end if;
    perform private.audit(inst, 'sms.provider_deleted', 'sms_providers', p_id::text, null, null);
end
$$;

create or replace function public.sms_sender_save(p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sms_admin();
    v_provider uuid := (p ->> 'provider_id')::uuid;
    v_sender text := btrim(coalesce(p ->> 'sender_id', ''));
    v_kind text := coalesce(p ->> 'kind', 'masking');
    v_default boolean := coalesce((p ->> 'is_default')::boolean, false);
    rid uuid;
begin
    if exists (select 1 from public.sms_providers where id = v_provider and institution_id = inst and is_platform) then
        raise exception 'This is the platform''s SMS service. It can''t be edited here.' using errcode = '22023';
    end if;
    if not exists (select 1 from public.sms_providers where id = v_provider and institution_id = inst) then
        raise exception 'SMS company not found.' using errcode = 'P0002';
    end if;
    if v_kind = 'masking' and v_sender !~ '^[A-Za-z0-9 .&-]{1,11}$' then
        raise exception 'A masking sender ID is a name of up to 11 letters.' using errcode = '22023';
    end if;
    if v_kind = 'non_masking' and v_sender !~ '^\+?[0-9]{5,15}$' then
        raise exception 'A non-masking sender ID is a number.' using errcode = '22023';
    end if;
    if v_default then
        update public.sms_senders set is_default = false
        where institution_id = inst and provider_id = v_provider and kind = v_kind and is_default and id is distinct from p_id;
    end if;
    if p_id is null then
        insert into public.sms_senders (institution_id, provider_id, sender_id, kind, label, is_active, is_default)
        values (inst, v_provider, v_sender, v_kind, nullif(btrim(p ->> 'label'), ''), coalesce((p ->> 'is_active')::boolean, true), v_default)
        returning id into rid;
    else
        update public.sms_senders set sender_id = v_sender, kind = v_kind, label = nullif(btrim(p ->> 'label'), ''),
            is_active = coalesce((p ->> 'is_active')::boolean, true), is_default = v_default
        where id = p_id and institution_id = inst and provider_id = v_provider
        returning id into rid;
        if rid is null then
            raise exception 'Sender ID not found.' using errcode = 'P0002';
        end if;
    end if;
    return rid;
end
$$;

create or replace function public.sms_sender_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sms_admin();
begin
    if exists (select 1 from public.sms_senders s join public.sms_providers p on p.id = s.provider_id
               where s.id = p_id and s.institution_id = inst and p.is_platform) then
        raise exception 'This is the platform''s SMS service. It can''t be edited here.' using errcode = '22023';
    end if;
    delete from public.sms_senders where id = p_id and institution_id = inst;
end
$$;

create or replace function public.sms_balance_get()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    c public.sms_balance_cache;
    r record;
    num numeric;
    low integer := coalesce((private.sms_cfg(public.current_institution_id()) ->> 'low_balance')::int, 500);
    prov public.sms_providers;
begin
    if not (public.sms_can_send() or public.has_permission('settings.manage')) then
        raise exception 'You can''t send SMS. (Settings → SMS)' using errcode = '42501';
    end if;
    if private.sms_platform_on(inst) then
        return jsonb_build_object('available', true, 'provider', 'SMS credit', 'balance', private.credit_left(inst, 'sms'), 'waiting', false,
            'read_at', now(), 'low', 0, 'is_low', private.credit_left(inst, 'sms') = 0);
    end if;
    select p.* into prov from public.sms_providers p where p.id = private.sms_ready(inst);
    if prov.id is null or prov.balance_url is null then
        return jsonb_build_object('available', false, 'provider', prov.name);
    end if;
    select * into c from public.sms_balance_cache where institution_id = inst;
    if c.request_id is not null and (c.read_at is null or c.read_at < c.asked_at) then
        select * into r from private.web_answer(c.request_id) a;
        if found then
            begin
                num := coalesce((select (e.value #>> '{}')::numeric from jsonb_each(r.content::jsonb) e where lower(e.key) = 'balance'), null);
            exception when others then
                num := null;
            end;
            if num is null then
                num := (regexp_match(coalesce(r.content, ''), '([0-9]+(\.[0-9]+)?)'))[1]::numeric;
            end if;
            update public.sms_balance_cache set raw = left(r.content, 1000), balance = num, read_at = now()
            where institution_id = inst
            returning * into c;
        end if;
    end if;
    return jsonb_build_object('available', true, 'provider', prov.name, 'balance', c.balance, 'raw', c.raw, 'read_at', c.read_at,
        'waiting', c.request_id is not null and (c.read_at is null or c.read_at < c.asked_at), 'low', low,
        'is_low', c.balance is not null and c.balance < low);
end
$$;

create or replace function public.sms_balance_ask(p_force boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    prov public.sms_providers;
    v_key text;
    c public.sms_balance_cache;
    rid bigint;
begin
    if not (public.sms_can_send() or public.has_permission('settings.manage')) then
        raise exception 'You can''t send SMS. (Settings → SMS)' using errcode = '42501';
    end if;
    if private.sms_platform_on(inst) then
        return jsonb_build_object('available', true, 'provider', 'SMS credit', 'balance', private.credit_left(inst, 'sms'), 'waiting', false,
            'read_at', now(), 'low', 0, 'is_low', private.credit_left(inst, 'sms') = 0);
    end if;
    select p.* into prov from public.sms_providers p where p.id = private.sms_ready(inst);
    if prov.id is null or prov.balance_url is null then
        return jsonb_build_object('available', false, 'provider', prov.name);
    end if;
    select * into c from public.sms_balance_cache where institution_id = inst;
    if not coalesce(p_force, false) and c.asked_at > now() - interval '10 seconds' then
        return public.sms_balance_get();
    end if;
    select api_key into v_key from private.sms_provider_keys where provider_id = prov.id;
    rid := private.web_request('GET', replace(prov.balance_url, '{api_key}', private.url_encode(v_key)), 15000);
    insert into public.sms_balance_cache (institution_id, request_id, asked_at) values (inst, rid, now())
    on conflict (institution_id) do update set request_id = excluded.request_id, asked_at = excluded.asked_at;
    return public.sms_balance_get();
end
$$;

create or replace function public.sms_admin_get()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sms_admin();
begin
    return jsonb_build_object(
        'settings', private.sms_cfg(inst),
        'module_on', private.module_enabled(inst, 'sms'),
        'pg_net', private.web_ready(),
        'providers', coalesce((
            select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'send_url', p.send_url, 'method', p.method,
                    'balance_url', p.balance_url, 'number_format', p.number_format, 'success_match', p.success_match,
                    'is_active', p.is_active, 'key_set', exists (select 1 from private.sms_provider_keys k where k.provider_id = p.id),
                    'key_hint', p.key_hint,
                    'senders', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'sender_id', s.sender_id, 'kind', s.kind,
                            'label', s.label, 'is_active', s.is_active, 'is_default', s.is_default) order by s.kind, s.sender_id)
                        from public.sms_senders s where s.provider_id = p.id), '[]')) order by p.is_active desc, p.name)
            from public.sms_providers p where p.institution_id = inst and not p.is_platform), '[]'),
        'platform', jsonb_build_object('available', private.platform_sms_offered(), 'on', private.sms_platform_on(inst),
            'sender', (select ps.sms ->> 'sender_id' from private.platform_service ps), 'credit', private.credit_left(inst, 'sms')));
end
$$;

create or replace function public.lead_sms_preview(p jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sms_need_sender();
    lim integer := coalesce((private.sms_cfg(inst) ->> 'max_per_send')::int, 5000);
    msg text := nullif(btrim(p ->> 'message'), '');
    stop_len integer := coalesce(length(private.sms_stop_sample(inst)), 0);
    r jsonb;
begin
    with allr as materialized (select * from private.sms_lead_rows(inst, p)),
    v as (select * from allr where visible),
    g as (select * from v where in_group and phone is not null),
    ok as (select * from g where stopped is null),
    pick as (select distinct on (phone) * from ok order by phone, created_at desc)
    select jsonb_build_object(
        'selected', (select count(*) from allr),
        'visible', (select count(*) from v),
        'other_group', (select count(*) from v where not in_group),
        'no_number', (select count(*) from v where in_group and phone is null),
        'same_number', (select count(*) from ok) - (select count(*) from pick),
        'alt_used', (select count(*) from pick where alt_used),
        'got_sms_before', (select count(*) from pick where got_before),
        'stopped', (select count(*) from g where stopped is not null),
        'will_get', (select count(*) from pick),
        'capped', (select count(*) from allr) > lim,
        'limit', lim,
        'parts', case when msg is null then 0 else
            (select coalesce(sum(public.sms_parts(left(private.sms_fill(msg, name, course, stage, student_ref, fee_due, owner, owner_phone),
                1600 - stop_len) || coalesce(private.sms_stop_sample(inst), ''))), 0) from pick) end,
        'stop_len', stop_len,
        'credit', case when private.sms_platform_on(inst) then private.credit_left(inst, 'sms') end,
        'first', (select jsonb_build_object('lead_id', lead_id, 'name', name, 'phone', phone,
                'body', case when msg is null then null else private.sms_fill(msg, name, course, stage, student_ref, fee_due, owner, null) end)
            from pick order by created_at desc limit 1),
        'names', (select coalesce(jsonb_agg(jsonb_build_object('lead_id', lead_id, 'name', name, 'phone', phone,
                'alt', alt_used, 'before', got_before) order by created_at desc), '[]')
            from (select * from pick order by created_at desc limit 50) x)
    ) into r;
    return r;
end
$$;

create or replace function public.lead_sms_send(p jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sms_need_sender();
    cfg jsonb := private.sms_cfg(inst);
    prov uuid := private.sms_ready(inst);
    grp text := coalesce(p ->> 'group', 'active');
    msg text := btrim(coalesce(p ->> 'message', ''));
    s public.sms_senders;
    at timestamptz := nullif(p ->> 'at', '')::timestamptz;
    bid uuid;
    rec record;
    pt uuid;
    gate jsonb;
    body text;
    n integer := 0;
    skipped integer := 0;
    parts integer := 0;
    np integer;
    bal record;
begin
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    if length(msg) not between 1 and 1000 then
        raise exception 'Write a message of up to 1000 letters.' using errcode = '22023';
    end if;
    if jsonb_typeof(p -> 'ids') = 'array' and jsonb_array_length(p -> 'ids') > coalesce((cfg ->> 'max_per_send')::int, 5000) then
        raise exception 'Too many leads in one send (most %).', coalesce((cfg ->> 'max_per_send')::int, 5000) using errcode = '22023';
    end if;
    if at is not null and at > now() + interval '60 days' then
        raise exception 'Pick a time within 60 days.' using errcode = '22023';
    end if;
    if at is not null and at <= now() + interval '1 minute' then
        at := null;
    end if;
    select * into s from public.sms_senders
    where id = nullif(p ->> 'sender', '')::uuid and institution_id = inst and provider_id = prov and is_active;
    if s.id is null then
        raise exception 'Choose an active sender ID of the SMS company in use.' using errcode = '22023';
    end if;
    insert into public.sms_batches (institution_id, audience, group_key, name, filter_label, message, sender_ref, sender_text,
        sender_kind, provider_id, scheduled_at, created_by)
    values (inst, 'leads', grp, nullif(left(btrim(p ->> 'name'), 80), ''), nullif(left(btrim(p ->> 'filter_label'), 200), ''),
        msg, s.id, s.sender_id, s.kind, prov, at, auth.uid())
    returning id into bid;
    for rec in
        select distinct on (r.phone) r.*
        from private.sms_lead_rows(inst, p) r
        where r.visible and r.in_group and r.phone is not null
        order by r.phone, r.created_at desc
    loop
        pt := private.contact_point(inst, 'phone', rec.phone, true);
        gate := private.message_reserve(inst, pt, 'sms', 'promotional', 'sms_batch', bid::text, 'sms_center', coalesce(at, now()));
        if not coalesce((gate ->> 'allow')::boolean, false) then
            skipped := skipped + 1;
            continue;
        end if;
        body := left(private.sms_fill(msg, rec.name, rec.course, rec.stage, rec.student_ref, rec.fee_due, rec.owner, rec.owner_phone), 1600);
        if body = '' then
            skipped := skipped + 1;
            continue;
        end if;
        insert into public.sms_messages (institution_id, batch_id, lead_id, name, phone, body, parts, ledger_id, not_before)
        values (inst, bid, rec.lead_id, left(rec.name, 120), rec.phone, body, public.sms_parts(body), (gate ->> 'ledger_id')::bigint,
            nullif(gate ->> 'not_before', '')::timestamptz)
        returning sms_messages.parts into np;
        n := n + 1;
        parts := parts + np;
    end loop;
    if n = 0 then
        raise exception 'Nobody here can get an SMS (no mobile number, not in this group, or asked for no SMS).' using errcode = '22023';
    end if;
    if private.sms_platform_on(inst) and parts > private.credit_left(inst, 'sms') then
        raise exception 'Not enough SMS credit (needs %, have %).', parts, private.credit_left(inst, 'sms') using errcode = '22023';
    end if;
    -- a send larger than the known balance is refused before it queues (mockup review 2)
    select c.balance, c.read_at into bal from public.sms_balance_cache c where c.institution_id = inst;
    if not private.sms_platform_on(inst) and bal.balance is not null and bal.read_at > now() - interval '30 minutes' and parts > bal.balance then
        raise exception 'Not enough SMS balance (needs %, have %).', parts, round(bal.balance) using errcode = '22023';
    end if;
    update public.sms_batches set total = n where id = bid;
    perform private.audit(inst, 'sms.batch', 'sms_batch', bid::text, null,
        jsonb_build_object('group', grp, 'queued', n, 'parts', parts, 'sender', s.sender_id, 'scheduled_at', at));
    return jsonb_build_object('batch_id', bid, 'queued', n, 'parts', parts, 'skipped', skipped, 'scheduled_at', at);
end
$$;

create or replace function private.ai_budget_ok(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select case when private.ai_platform_on(p_institution_id) then private.credit_left(p_institution_id, 'ai') > 0 else
        coalesce((private.ai_cfg(p_institution_id) ->> 'monthly_budget')::numeric, 80) = 0
        or private.ai_month_spent(p_institution_id) < coalesce((private.ai_cfg(p_institution_id) ->> 'monthly_budget')::numeric, 80) end
$$;

create or replace function private.ai_provider_ready(p_institution_id uuid, p_provider text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select case when private.ai_platform_on(p_institution_id) then private.ai_provider_state(p_institution_id, p_provider) = 'ready' else
       private.module_enabled(p_institution_id, 'ai')
       and coalesce((private.ai_cfg(p_institution_id) #>> array['providers', p_provider, 'on'])::boolean, p_provider = 'claude')
       and exists (select 1 from private.ai_keys k join public.ai_provider_status s2 on s2.id = k.status_id where s2.institution_id = p_institution_id and s2.provider = p_provider)
       and not exists (select 1 from public.ai_provider_status s
                       where s.institution_id = p_institution_id and s.provider = p_provider
                         and (s.last_problem in ('key_refused', 'no_credit') or s.paused_until > now()))
       and (p_provider <> 'gemini' or private.ai_gemini_model(p_institution_id) is not null) end
$$;

create or replace function private.ai_provider_state(p_institution_id uuid, p_provider text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select case
        when not private.module_enabled(p_institution_id, 'ai') then 'module_off'
        when private.ai_platform_on(p_institution_id) then case
            when not private.platform_ai_offers(p_provider) then 'no_key'
            when s.paused_until > now() then 'resting'
            when private.credit_left(p_institution_id, 'ai') = 0 then 'credit_used'
            when p_provider = 'gemini' and private.ai_gemini_model(p_institution_id) is null then 'no_model'
            else 'ready' end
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

create or replace function private.ai_gemini_model(p_institution_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select case
        when private.ai_platform_on(p_institution_id) then (select nullif(ps.ai ->> 'gemini_model', '') from private.platform_service ps)
        when chosen <> '' and (jsonb_array_length(s.models) = 0 or s.models ? chosen) then chosen
        else coalesce(s.model_auto, nullif(chosen, ''))
    end
    from (select coalesce(private.ai_cfg(p_institution_id) #>> '{providers,gemini,model}', '') as chosen) c
    left join public.ai_provider_status s on s.institution_id = p_institution_id and s.provider = 'gemini'
$$;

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
    -- the platform's key: one credit per answer (D321)
    if private.ai_platform_on(p_institution_id) then
        perform private.credit_spend(p_institution_id, 'ai', 1, 'ai:' || p_feature || ':' || v_day);
    end if;
end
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
        'budget_ok', private.ai_budget_ok(inst),
        'platform', jsonb_build_object('available', private.platform_ai_offers('claude') or private.platform_ai_offers('gemini'),
            'on', private.ai_platform_on(inst), 'credit', private.credit_left(inst, 'ai')));
end
$$;

create or replace function public.ai_chance_request(p_lead_id uuid, p_force boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.ai_chance_lead(p_lead_id);
    j jsonb;
begin
    if private.ai_platform_on(l.institution_id) and private.credit_left(l.institution_id, 'ai') = 0 then
        raise exception 'AI credit is used up. An admin can top up in More → Plan and usage.' using errcode = '22023';
    end if;
    if not private.ai_chance_ready(l.institution_id) then
        raise exception 'The AI chance is not set up. An admin can set it up in Settings → AI.' using errcode = '22023';
    end if;
    if l.closed_at is not null then
        raise exception 'This lead is closed.' using errcode = '22023';
    end if;
    j := private.ai_chance_json(p_lead_id);
    if not coalesce(p_force, false) and (j ->> 'today_same')::boolean then
        return j || jsonb_build_object('asked', false);
    end if;
    if (select coalesce(sum(r.leads), 0) from public.ai_chance_requests r
        where r.user_id = auth.uid() and not r.many and r.created_at > now() - interval '1 hour') >= 40 then
        raise exception 'You asked for 40 checks in the last hour. Try again later.' using errcode = '54000';
    end if;
    insert into public.ai_chance_requests (institution_id, user_id) values (l.institution_id, auth.uid());
    perform private.ai_chance_enqueue(l.institution_id, p_lead_id, 'check', now(), auth.uid());
    perform private.ai_kick(true);
    return private.ai_chance_json(p_lead_id) || jsonb_build_object('asked', true);
end
$$;

create or replace function public.ai_chance_claim(p_limit integer default 3)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    r record;
    out_ jsonb := '[]';
    n integer := 0;
    cfg jsonb;
    plan jsonb;
    keys jsonb;
begin
    -- give back looks stuck in "working" for 10 minutes; after 3 tries they give up
    update public.lead_chances set status = case when tries >= 3 then 'failed' else 'pending' end,
        error = case when tries >= 3 then 'The AI did not answer in time.' else error end, due_at = now()
    where status = 'working' and started_at < now() - interval '10 minutes';
    for r in
        select c.lead_id, c.institution_id, c.queue_kind from public.lead_chances c
        join public.leads l on l.id = c.lead_id
        where c.status = 'pending' and c.due_at <= now() and l.closed_at is null and l.deleted_at is null
        order by array_position(array['check', 'group_now', 'group', 'auto'], c.queue_kind), c.due_at
        limit 200
        for update of c skip locked
    loop
        exit when n >= least(greatest(coalesce(p_limit, 3), 1), 10);
        continue when not private.ai_chance_ready(r.institution_id) or not private.ai_chance_may_run(r.institution_id, r.queue_kind);
        cfg := private.ai_chance_cfg(r.institution_id);
        plan := private.ai_chance_plan(r.institution_id);
        -- Claude is left out of an automatic or group look when the budget is used up
        if not (plan ->> 'budget_ok')::boolean and r.queue_kind <> 'check' then
            plan := jsonb_set(plan, '{providers}', coalesce((select jsonb_agg(p) from jsonb_array_elements_text(plan -> 'providers') p
                                                            where p <> 'claude'), '[]'));
            continue when jsonb_array_length(plan -> 'providers') = 0;
        end if;
        keys := private.ai_job_keys(r.institution_id, plan -> 'providers');
        update public.lead_chances set status = 'working', started_at = now(), tries = tries + 1, stale = false,
            last_kind = queue_kind, updated_at = now()
        where lead_id = r.lead_id;
        out_ := out_ || jsonb_build_array(jsonb_build_object(
            'institution_id', r.institution_id, 'lead_id', r.lead_id, 'kind', r.queue_kind,
            'mode', plan ->> 'mode', 'providers', plan -> 'providers', 'keys', keys,
            'model', coalesce(cfg ->> 'model', 'claude-sonnet-5-5'), 'effort', coalesce(cfg ->> 'effort', 'medium'),
            'gemini_model', private.ai_gemini_model(r.institution_id),
            'guidance', public.ai_mask(left(coalesce(cfg ->> 'guidance', ''), 2000)),
            'input', private.ai_chance_input(r.lead_id)));
        n := n + 1;
    end loop;
    return out_;
end
$$;

create or replace function public.ai_credit_claim(p_limit integer default 3)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    r record;
    out_ jsonb := '[]';
    n integer := 0;
    cfg jsonb;
    plan jsonb;
    keys jsonb;
    inp jsonb;
begin
    update public.admission_credits set status = case when tries >= 3 then 'failed' else 'pending' end,
        error = case when tries >= 3 then 'The AI did not answer in time.' else error end, due_at = now()
    where status = 'working' and started_at < now() - interval '10 minutes';
    for r in
        select c.lead_id, c.institution_id, c.queue_kind from public.admission_credits c
        join public.leads l on l.id = c.lead_id
        where c.status = 'pending' and c.due_at <= now() and l.admitted_at is not null and l.cancelled_at is null and l.deleted_at is null
        order by array_position(array['redo', 'auto', 'group'], c.queue_kind), c.due_at
        limit 200
        for update of c skip locked
    loop
        exit when n >= least(greatest(coalesce(p_limit, 3), 1), 10);
        continue when not private.ai_credit_ready(r.institution_id);
        cfg := private.ai_credit_cfg(r.institution_id);
        plan := private.ai_credit_plan(r.institution_id);
        if not (plan ->> 'budget_ok')::boolean and r.queue_kind <> 'redo' then
            plan := jsonb_set(plan, '{providers}', coalesce((select jsonb_agg(p) from jsonb_array_elements_text(plan -> 'providers') p
                                                            where p <> 'claude'), '[]'));
            continue when jsonb_array_length(plan -> 'providers') = 0;
        end if;
        inp := private.ai_credit_input(r.lead_id);
        continue when inp is null;
        keys := private.ai_job_keys(r.institution_id, plan -> 'providers');
        update public.admission_credits set status = 'working', started_at = now(), tries = tries + 1, updated_at = now()
        where lead_id = r.lead_id;
        out_ := out_ || jsonb_build_array(jsonb_build_object(
            'institution_id', r.institution_id, 'lead_id', r.lead_id, 'kind', r.queue_kind,
            'mode', plan ->> 'mode', 'providers', plan -> 'providers', 'keys', keys,
            'model', coalesce(cfg ->> 'model', 'claude-sonnet-5-5'), 'effort', coalesce(cfg ->> 'effort', 'medium'),
            'gemini_model', private.ai_gemini_model(r.institution_id),
            'guidance', public.ai_mask(left(coalesce(cfg ->> 'guidance', ''), 2000)),
            'people', inp -> 'people', 'input', inp -> 'input'));
        n := n + 1;
    end loop;
    return out_;
end
$$;

create or replace function public.sup_ai_claim(p_limit integer default 3)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    j record;
    out_ jsonb := '[]';
    n integer := 0;
    cfg jsonb;
    plan jsonb;
    keys jsonb;
    inp jsonb;
    tz text;
    today date;
    people uuid[];
    ak public.supervisor_asks;
begin
    update public.supervisor_ai_jobs set status = case when tries >= 3 then 'failed' else 'pending' end,
        error = case when tries >= 3 then 'The AI did not answer in time.' else error end, due_at = now()
    where status = 'working' and started_at < now() - interval '10 minutes';
    update public.note_insights n set status = case when n.tries >= 3 then 'failed' else 'pending' end, job_id = null
    where n.status = 'working' and not exists (select 1 from public.supervisor_ai_jobs sj where sj.id = n.job_id and sj.status = 'working');
    update public.supervisor_asks a set status = 'failed', error = coalesce(a.error, 'The AI could not answer.')
    where a.status in ('pending', 'working')
      and exists (select 1 from public.supervisor_ai_jobs sj where sj.ask_id = a.id and sj.status = 'failed');

    for j in
        select * from public.supervisor_ai_jobs
        where status = 'pending' and due_at <= now()
        order by array_position(array['ask', 'tip', 'coach', 'daily', 'weekly', 'notes'], kind), due_at
        limit 100
        for update skip locked
    loop
        exit when n >= least(greatest(coalesce(p_limit, 3), 1), 10);
        continue when not private.sup_ai_ready(j.institution_id);
        cfg := private.sup_ai_cfg(j.institution_id);
        plan := private.sup_ai_plan(j.institution_id);
        if not (plan ->> 'budget_ok')::boolean and j.kind not in ('ask', 'tip', 'coach') then
            plan := jsonb_set(plan, '{providers}', coalesce((select jsonb_agg(p) from jsonb_array_elements_text(plan -> 'providers') p
                                                            where p <> 'claude'), '[]'));
            continue when jsonb_array_length(plan -> 'providers') = 0;
        end if;
        tz := coalesce((select time_zone from public.institutions where id = j.institution_id), 'Asia/Dhaka');
        today := (now() at time zone tz)::date;
        inp := case j.kind
            when 'notes' then private.sup_notes_todo(j.institution_id, j.id, 20)
            when 'daily' then private.sup_report_input(j.institution_id,
                case when j.reader is null then private.sup_people(j.institution_id, null) || array(
                         select user_id from public.memberships where institution_id = j.institution_id and status = 'active')
                     else private.sup_people(j.institution_id, j.reader) end,
                (j.period::timestamp at time zone tz), ((j.period + 1)::timestamp at time zone tz))
            when 'weekly' then private.sup_report_input(j.institution_id,
                array(select user_id from public.memberships where institution_id = j.institution_id and status = 'active'),
                ((j.period - 6)::timestamp at time zone tz), ((j.period + 1)::timestamp at time zone tz))
            when 'coach' then private.sup_report_input(j.institution_id, array[j.subject],
                now() - interval '14 days', now()) || jsonb_build_object('person', private.sup_first_name(j.subject),
                'team', private.sup_report_input(j.institution_id, private.sup_people(j.institution_id, j.reader),
                                                 now() - interval '14 days', now()) -> 'team')
            when 'tip' then private.sup_report_input(j.institution_id, array[j.reader], now() - interval '7 days', now())
                || jsonb_build_object('today_tasks', jsonb_array_length(coalesce((
                       select jsonb_agg(1) from public.supervisor_findings f where f.institution_id = j.institution_id
                         and f.user_id = j.reader and f.status = 'open'), '[]')))
            else null end;
        if j.kind = 'ask' then
            select * into ak from public.supervisor_asks where id = j.ask_id;
            people := private.sup_people(j.institution_id, ak.user_id);
            inp := jsonb_build_object('question', public.ai_mask(ak.question), 'asker', private.sup_first_name(ak.user_id),
                'numbers', private.sup_report_input(j.institution_id, people, now() - interval '30 days', now()));
            update public.supervisor_asks set status = 'working' where id = j.ask_id;
        end if;
        if inp is null then
            update public.supervisor_ai_jobs set status = 'done', done_at = now(), error = 'Nothing to read.' where id = j.id;
            continue;
        end if;
        keys := private.ai_job_keys(j.institution_id, plan -> 'providers');
        update public.supervisor_ai_jobs set status = 'working', started_at = now(), tries = tries + 1 where id = j.id;
        out_ := out_ || jsonb_build_array(jsonb_build_object(
            'id', j.id, 'institution_id', j.institution_id, 'kind', j.kind, 'period', j.period,
            'mode', plan ->> 'mode', 'providers', plan -> 'providers', 'keys', keys,
            'model', cfg ->> 'model', 'effort', cfg ->> 'effort', 'gemini_model', private.ai_gemini_model(j.institution_id),
            'input', inp - 'refs', 'refs', inp -> 'refs'));
        n := n + 1;
    end loop;
    return out_;
end
$$;

create or replace function public.sup_chat_claim(p_limit integer default 3)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    r record;
    out_ jsonb := '[]';
    n integer := 0;
    cfg jsonb;
    plan jsonb;
    keys jsonb;
    tz text;
begin
    update public.supervisor_chat_messages set status = case when tries >= 2 then 'failed' else 'pending' end,
        error = case when tries >= 2 then 'AI সময়মতো উত্তর দেয়নি।' else error end
    where status = 'working' and started_at < now() - interval '10 minutes';
    for r in
        select m.id, m.institution_id, m.chat_id, c.user_id, c.memory
        from public.supervisor_chat_messages m join public.supervisor_chats c on c.id = m.chat_id
        where m.status = 'pending' and m.role = 'assistant'
        order by m.created_at
        limit 50
        for update of m skip locked
    loop
        exit when n >= least(greatest(coalesce(p_limit, 3), 1), 5);
        continue when not private.sup_chat_ready(r.institution_id);
        cfg := private.sup_ai_cfg(r.institution_id);
        plan := private.sup_ai_plan(r.institution_id);
        tz := coalesce((select time_zone from public.institutions where id = r.institution_id), 'Asia/Dhaka');
        keys := private.ai_job_keys(r.institution_id, plan -> 'providers');
        update public.supervisor_chat_messages set status = 'working', started_at = now(), tries = tries + 1 where id = r.id;
        out_ := out_ || jsonb_build_array(jsonb_build_object(
            'id', r.id, 'institution_id', r.institution_id, 'chat_id', r.chat_id,
            'mode', plan ->> 'mode', 'providers', plan -> 'providers', 'keys', keys,
            'model', cfg ->> 'model', 'effort', cfg ->> 'effort', 'gemini_model', private.ai_gemini_model(r.institution_id),
            'context', jsonb_build_object(
                'now', to_char(now() at time zone tz, 'YYYY-MM-DD HH24:MI'), 'weekday', to_char(now() at time zone tz, 'FMDay'),
                'asker', private.sup_first_name(r.user_id), 'memory', r.memory,
                'history', (select coalesce(jsonb_agg(jsonb_build_object('role', h.role, 'text', left(public.ai_mask(h.body), 1500))
                                                      order by h.created_at), '[]')
                            from (select * from public.supervisor_chat_messages h where h.chat_id = r.chat_id and h.id <> r.id
                                  and h.body <> '' order by h.created_at desc limit 12) h),
                'people', (select coalesce(jsonb_agg(jsonb_build_object('id', mb.user_id, 'name', private.sup_first_name(mb.user_id))), '[]')
                           from public.memberships mb where mb.institution_id = r.institution_id and mb.status = 'active'),
                'courses', (select coalesce(jsonb_agg(c.name order by c.sort_order, c.name), '[]') from public.courses c
                            where c.institution_id = r.institution_id and coalesce(c.is_active, true)),
                'stages', (select coalesce(jsonb_agg(s.name order by s.sort_order), '[]') from public.pipeline_stages s
                           where s.institution_id = r.institution_id and coalesce(s.is_active, true)))));
        n := n + 1;
    end loop;
    return out_;
end
$$;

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
            'keys', private.ai_job_keys(r.institution_id, provs),
            'model', coalesce(cfg ->> 'model', 'claude-sonnet-5-5'), 'gemini_model', private.ai_gemini_model(r.institution_id),
            'ask', r.ask || jsonb_build_object('institution', (select i.name from public.institutions i where i.id = r.institution_id),
                'courses', (select coalesce(jsonb_agg(c.name order by c.sort_order, c.name), '[]') from public.courses c
                            where c.institution_id = r.institution_id and coalesce(c.is_active, true)))));
    end loop;
    return out_;
end
$$;

revoke execute on function private.platform_sms_offered(), private.platform_ai_offers(text), private.sms_platform_on(uuid), private.ai_platform_on(uuid),
    private.credit_left(uuid, text), private.credit_spend(uuid, text, integer, text), private.credit_return(uuid, text, integer, text),
    private.ai_job_keys(uuid, jsonb) from public, anon, authenticated;
revoke execute on function public.sms_platform_use(boolean), public.platform_service_get(), public.platform_service_save(jsonb, text) from public, anon;
grant execute on function public.sms_platform_use(boolean), public.platform_service_get(), public.platform_service_save(jsonb, text) to authenticated;
