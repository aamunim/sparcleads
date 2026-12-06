-- 8-D: outgoing webhooks with signed payloads, retries and a delivery log; API keys that create leads (§8.3). D213.

insert into public.notification_kinds (key, group_key, switchable, sort, title_en, title_bn) values
    ('webhook_failing', 'system', false, 250, 'Webhook problems', 'ওয়েবহুকের সমস্যা')
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.webhooks (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 80),
    url text not null check (length(url) between 12 and 500),
    events text[] not null check (cardinality(events) between 1 and 10),
    active boolean not null default true,
    -- dead deliveries in a row; five turn the webhook off
    fail_streak integer not null default 0,
    last_ok_at timestamptz,
    last_error text,
    disabled_reason text,
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now()
);
create index webhooks_inst_idx on public.webhooks (institution_id) where active;

-- The signing secret is never readable from the app; it is shown once when made or rotated.
-- lint: platform-table webhook_secrets
create table private.webhook_secrets (
    webhook_id uuid primary key references public.webhooks (id) on delete cascade,
    secret text not null
);

create table public.webhook_deliveries (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    webhook_id uuid not null references public.webhooks (id) on delete cascade,
    event text not null,
    payload jsonb not null,
    status text not null default 'pending' check (status in ('pending', 'sent', 'ok', 'failed', 'dead')),
    attempts integer not null default 0,
    next_at timestamptz not null default now(),
    request_id bigint,
    sent_at timestamptz,
    response_code integer,
    response_text text,
    created_at timestamptz not null default now(),
    done_at timestamptz
);
create index webhook_deliveries_due_idx on public.webhook_deliveries (next_at) where status in ('pending', 'failed');
create index webhook_deliveries_sent_idx on public.webhook_deliveries (sent_at) where status = 'sent';
create index webhook_deliveries_hook_idx on public.webhook_deliveries (webhook_id, created_at desc);

create table public.api_keys (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 80),
    -- the first characters, so people can tell keys apart
    prefix text not null,
    scopes text[] not null default '{leads.create}',
    source_id uuid references public.lead_sources (id) on delete set null,
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    last_used_at timestamptz,
    use_count integer not null default 0,
    revoked_at timestamptz,
    revoked_by uuid references auth.users (id) on delete set null
);

-- lint: platform-table api_key_hashes
create table private.api_key_hashes (
    key_id uuid primary key references public.api_keys (id) on delete cascade,
    hash text not null unique
);

-- Requests per key and minute, for the rate limit.
-- lint: platform-table api_key_hits
create table private.api_key_hits (
    key_id uuid not null references public.api_keys (id) on delete cascade,
    minute timestamptz not null,
    n integer not null default 0,
    primary key (key_id, minute)
);

alter table private.webhook_secrets enable row level security;
alter table private.api_key_hashes enable row level security;
alter table private.api_key_hits enable row level security;
revoke all on private.webhook_secrets, private.api_key_hashes, private.api_key_hits from public, anon, authenticated;
alter table public.webhooks enable row level security;
alter table public.webhook_deliveries enable row level security;
alter table public.api_keys enable row level security;
revoke all on public.webhooks, public.webhook_deliveries, public.api_keys from anon, authenticated;
create policy webhooks_select on public.webhooks for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('settings.manage')));
create policy webhook_deliveries_select on public.webhook_deliveries for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('settings.manage')));
create policy api_keys_select on public.api_keys for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('settings.manage')));
grant select on public.webhooks, public.webhook_deliveries, public.api_keys to authenticated;

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

create or replace function private.webhook_events()
returns text[]
language sql
immutable
set search_path = ''
as $$
    select array['lead.created', 'lead.assigned', 'stage.changed', 'admission.created', 'payment.received']
$$;

-- https only, a real host name: no IP addresses, localhost or internal names, no user:password.
create or replace function private.webhook_url_ok(p_url text)
returns boolean
language sql
immutable
set search_path = ''
as $$
    select coalesce(p_url ~ '^https://[A-Za-z0-9.-]+(:[0-9]{2,5})?(/[^\s]*)?$'
        and lower(substring(p_url from '^https://([A-Za-z0-9.-]+)')) !~ '(^localhost$|\.localhost$|\.local$|\.internal$|\.lan$|^[0-9.]+$)'
        and substring(p_url from '^https://([A-Za-z0-9.-]+)') like '%.%', false)
$$;

create or replace function private.webhook_require(p_id uuid)
returns public.webhooks
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    w public.webhooks;
begin
    if not public.has_permission('settings.manage') then
        raise exception 'Only admins can change integrations.' using errcode = '42501';
    end if;
    select * into w from public.webhooks where id = p_id and institution_id = public.current_institution_id();
    if w.id is null then
        raise exception 'Webhook not found.' using errcode = 'P0002';
    end if;
    return w;
end
$$;

-- What a webhook says about a lead: no notes, scores or custom fields.
create or replace function private.webhook_lead_json(p_lead uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', l.id, 'name', l.name, 'phone', l.phone, 'email', l.email, 'area', l.area,
        'stage', s.key, 'stage_name', s.name, 'source', src.key,
        'courses', coalesce((select jsonb_agg(c.name order by c.name) from public.courses c where c.id = any (l.course_ids)), '[]'),
        'assigned_to', private.person_name(l.assigned_to), 'created_at', l.created_at, 'admitted_at', l.admitted_at)
    from public.leads l
    left join public.pipeline_stages s on s.id = l.stage_id
    left join public.lead_sources src on src.id = l.source_id
    where l.id = p_lead
$$;

-- Queues one delivery per active webhook that listens to the event. Practice spaces never send (D55).
create or replace function private.webhook_emit(p_institution_id uuid, p_event text, p_data jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    n integer;
begin
    if not exists (select 1 from public.webhooks w where w.institution_id = p_institution_id and w.active
                   and p_event = any (w.events))
       or exists (select 1 from public.institutions i where i.id = p_institution_id and i.is_practice) then
        return 0;
    end if;
    with ins as (
        insert into public.webhook_deliveries (institution_id, webhook_id, event, payload)
        select p_institution_id, w.id, p_event, jsonb_build_object('event', p_event, 'created_at', now(),
            'institution', (select i.slug from public.institutions i where i.id = p_institution_id), 'data', p_data)
        from public.webhooks w
        where w.institution_id = p_institution_id and w.active and p_event = any (w.events)
        returning 1)
    select count(*) into n from ins;
    return n;
end
$$;

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

create or replace function private.webhook_lead_trigger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.is_demo or new.deleted_at is not null then
        return null;
    end if;
    if tg_op = 'INSERT' then
        perform private.webhook_emit(new.institution_id, 'lead.created', jsonb_build_object('lead', private.webhook_lead_json(new.id)));
        return null;
    end if;
    if new.stage_id is distinct from old.stage_id then
        perform private.webhook_emit(new.institution_id, 'stage.changed', jsonb_build_object(
            'lead', private.webhook_lead_json(new.id),
            'from', (select key from public.pipeline_stages where id = old.stage_id),
            'to', (select key from public.pipeline_stages where id = new.stage_id)));
    end if;
    if new.assigned_to is distinct from old.assigned_to and new.assigned_to is not null then
        perform private.webhook_emit(new.institution_id, 'lead.assigned', jsonb_build_object('lead', private.webhook_lead_json(new.id)));
    end if;
    if old.admitted_at is null and new.admitted_at is not null then
        perform private.webhook_emit(new.institution_id, 'admission.created', jsonb_build_object('lead', private.webhook_lead_json(new.id)));
    end if;
    return null;
end
$$;

create trigger leads_webhook_insert after insert on public.leads
    for each row execute function private.webhook_lead_trigger();
create trigger leads_webhook_update after update of stage_id, assigned_to, admitted_at on public.leads
    for each row execute function private.webhook_lead_trigger();

create or replace function private.webhook_payment_trigger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.kind = 'payment' then
        perform private.webhook_emit(new.institution_id, 'payment.received', jsonb_build_object(
            'payment', jsonb_build_object('id', new.id, 'receipt_no', new.receipt_no, 'amount', new.amount, 'method', new.method,
                'paid_at', new.paid_at, 'course', (select name from public.courses where id = new.course_id)),
            'lead', private.webhook_lead_json(new.lead_id)));
    end if;
    return null;
end
$$;

create trigger fee_payments_webhook after insert on public.fee_payments
    for each row execute function private.webhook_payment_trigger();

-- ---------------------------------------------------------------------------
-- Sending: every minute. Signed with HMAC-SHA256 over "<unix time>.<body>" (header X-AT-Signature: t=…,v1=…).
-- Retries after 1, 5, 30, 120 and 720 minutes; then the delivery is dead. Five dead in a row turn the webhook off.
-- ---------------------------------------------------------------------------

create or replace function private.webhook_failed(d public.webhook_deliveries, p_code integer, p_text text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    waits integer[] := array[1, 5, 30, 120, 720];
    w public.webhooks;
    u uuid;
begin
    if d.attempts >= 6 then
        update public.webhook_deliveries set status = 'dead', response_code = p_code, response_text = left(p_text, 500), done_at = now()
        where id = d.id;
        update public.webhooks set fail_streak = fail_streak + 1, last_error = left(coalesce(p_text, 'HTTP ' || p_code), 300)
        where id = d.webhook_id returning * into w;
        if w.fail_streak >= 5 and w.active then
            update public.webhooks set active = false, disabled_reason = 'Five deliveries failed in a row' where id = w.id;
            for u in select ms.user_id from public.memberships ms where ms.institution_id = w.institution_id and ms.status = 'active'
                     and ms.role_key in ('owner', 'admin') loop
                perform private.notify_i18n(w.institution_id, u, 'webhook_failing', jsonb_build_object(
                    'en', jsonb_build_object('title', '⚠️ Webhook turned off: ' || w.name, 'body', 'Five deliveries failed in a row. Check the address and turn it on again.'),
                    'bn', jsonb_build_object('title', '⚠️ ওয়েবহুক বন্ধ হয়েছে: ' || w.name, 'body', 'পরপর পাঁচবার পাঠানো যায়নি। ঠিকানা দেখে আবার চালু করুন।')),
                    jsonb_build_object('route', '/integrations'), 'webhook_off:' || w.id);
            end loop;
        end if;
    else
        update public.webhook_deliveries set status = 'failed', response_code = p_code, response_text = left(p_text, 500),
            next_at = now() + make_interval(mins => waits[greatest(d.attempts, 1)])
        where id = d.id;
        update public.webhooks set last_error = left(coalesce(p_text, 'HTTP ' || p_code), 300) where id = d.webhook_id;
    end if;
end
$$;

create or replace function private.webhooks_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    d public.webhook_deliveries;
    a record;
    url text;
    secret text;
    t text;
    rid bigint;
    n integer := 0;
begin
    -- answers to what was sent
    for d in select * from public.webhook_deliveries where status = 'sent' order by sent_at limit 200 loop
        select * into a from private.web_answer(d.request_id) limit 1;
        if a is null then
            if d.sent_at < now() - interval '2 minutes' then
                perform private.webhook_failed(d, null, 'No answer');
            end if;
        elsif coalesce(a.timed_out, false) or a.status_code is null or a.status_code not between 200 and 299 then
            perform private.webhook_failed(d, a.status_code, coalesce(a.error_msg, left(a.content, 300), 'Timed out'));
        else
            update public.webhook_deliveries set status = 'ok', response_code = a.status_code, response_text = left(a.content, 500),
                done_at = now() where id = d.id;
            update public.webhooks set fail_streak = 0, last_ok_at = now(), last_error = null where id = d.webhook_id;
        end if;
    end loop;
    if not private.web_ready() then
        return 0;
    end if;
    -- what is due
    for d in select dl.* from public.webhook_deliveries dl join public.webhooks w on w.id = dl.webhook_id
             where dl.status in ('pending', 'failed') and dl.next_at <= now() and (w.active or dl.event = 'test.ping')
             order by dl.next_at limit 100 loop
        select w.url, s.secret into url, secret from public.webhooks w join private.webhook_secrets s on s.webhook_id = w.id
        where w.id = d.webhook_id;
        t := extract(epoch from now())::bigint::text;
        rid := private.web_post_json(url, jsonb_build_object(
                'Content-Type', 'application/json',
                'User-Agent', 'AdmissionTracker-Webhook/1',
                'X-AT-Event', d.event,
                'X-AT-Delivery', d.id::text,
                'X-AT-Signature', 't=' || t || ',v1=' || encode(extensions.hmac(t || '.' || (d.payload || jsonb_build_object('id', d.id))::text,
                    secret, 'sha256'), 'hex')),
            d.payload || jsonb_build_object('id', d.id), 10000);
        update public.webhook_deliveries set status = 'sent', request_id = rid, sent_at = now(), attempts = attempts + 1 where id = d.id;
        n := n + 1;
    end loop;
    delete from public.webhook_deliveries where created_at < now() - interval '30 days' and status in ('ok', 'dead');
    delete from private.api_key_hits where minute < now() - interval '1 hour';
    return n;
end
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('webhooks-tick', '* * * * *', 'select private.webhooks_tick()');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Settings → Integrations (settings.manage)
-- ---------------------------------------------------------------------------

create or replace function public.integrations_get()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.has_permission('settings.manage') then
        raise exception 'Only admins can change integrations.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'events', to_jsonb(private.webhook_events()),
        'webhooks', (select coalesce(jsonb_agg(jsonb_build_object('id', w.id, 'name', w.name, 'url', w.url, 'events', w.events,
                'active', w.active, 'last_ok_at', w.last_ok_at, 'last_error', w.last_error, 'disabled_reason', w.disabled_reason,
                'fail_streak', w.fail_streak,
                'waiting', (select count(*) from public.webhook_deliveries d where d.webhook_id = w.id and d.status in ('pending', 'sent', 'failed')),
                'ok_7d', (select count(*) from public.webhook_deliveries d where d.webhook_id = w.id and d.status = 'ok'
                          and d.created_at > now() - interval '7 days'),
                'dead_7d', (select count(*) from public.webhook_deliveries d where d.webhook_id = w.id and d.status = 'dead'
                            and d.created_at > now() - interval '7 days')) order by w.created_at), '[]')
            from public.webhooks w where w.institution_id = inst),
        'api_keys', (select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 'name', k.name, 'prefix', k.prefix, 'scopes', k.scopes,
                'source', (select s.key from public.lead_sources s where s.id = k.source_id), 'created_at', k.created_at,
                'created_by', private.person_name(k.created_by), 'last_used_at', k.last_used_at, 'use_count', k.use_count,
                'revoked_at', k.revoked_at) order by k.revoked_at nulls first, k.created_at desc), '[]')
            from public.api_keys k where k.institution_id = inst));
end
$$;

create or replace function public.webhook_save(p_id uuid, p_name text, p_url text, p_events text[], p_active boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    w public.webhooks;
    before jsonb;
    ev text[];
    v_secret text;
begin
    if inst is null or not public.has_permission('settings.manage') then
        raise exception 'Only admins can change integrations.' using errcode = '42501';
    end if;
    if not private.webhook_url_ok(btrim(p_url)) then
        raise exception 'Use an https:// address with a public host name.' using errcode = '22023';
    end if;
    ev := array(select distinct e from unnest(p_events) e where e = any (private.webhook_events()) order by 1);
    if cardinality(ev) = 0 then
        raise exception 'Pick at least one event.' using errcode = '22023';
    end if;
    if p_id is null then
        if (select count(*) from public.webhooks where institution_id = inst) >= 10 then
            raise exception 'At most 10 webhooks.' using errcode = '22023';
        end if;
        insert into public.webhooks (institution_id, name, url, events, active, created_by)
        values (inst, btrim(p_name), btrim(p_url), ev, coalesce(p_active, true), auth.uid())
        returning * into w;
        v_secret := 'whsec_' || private.random_token();
        insert into private.webhook_secrets (webhook_id, secret) values (w.id, v_secret);
    else
        w := private.webhook_require(p_id);
        before := jsonb_build_object('name', w.name, 'url', w.url, 'events', w.events, 'active', w.active);
        update public.webhooks set name = btrim(p_name), url = btrim(p_url), events = ev, active = coalesce(p_active, true),
            fail_streak = case when coalesce(p_active, true) and not w.active then 0 else fail_streak end,
            disabled_reason = case when coalesce(p_active, true) then null else disabled_reason end
        where id = w.id returning * into w;
    end if;
    perform private.audit(inst, case when p_id is null then 'webhook.created' else 'webhook.changed' end, 'webhook', w.id::text, before,
        jsonb_build_object('name', w.name, 'url', w.url, 'events', w.events, 'active', w.active));
    return jsonb_strip_nulls(jsonb_build_object('id', w.id, 'secret', v_secret));
end
$$;

create or replace function public.webhook_rotate(p_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    w public.webhooks := private.webhook_require(p_id);
    v_secret text := 'whsec_' || private.random_token();
begin
    update private.webhook_secrets set secret = v_secret where webhook_id = w.id;
    perform private.audit(w.institution_id, 'webhook.secret_rotated', 'webhook', w.id::text, null, jsonb_build_object('name', w.name));
    return jsonb_build_object('id', w.id, 'secret', v_secret);
end
$$;

create or replace function public.webhook_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    w public.webhooks := private.webhook_require(p_id);
begin
    delete from public.webhooks where id = w.id;
    perform private.audit(w.institution_id, 'webhook.deleted', 'webhook', w.id::text,
        jsonb_build_object('name', w.name, 'url', w.url), null);
end
$$;

-- A test.ping to this one webhook, even when it is turned off.
create or replace function public.webhook_test(p_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    w public.webhooks := private.webhook_require(p_id);
    v_id uuid;
begin
    insert into public.webhook_deliveries (institution_id, webhook_id, event, payload)
    values (w.institution_id, w.id, 'test.ping', jsonb_build_object('event', 'test.ping', 'created_at', now(),
        'institution', (select i.slug from public.institutions i where i.id = w.institution_id),
        'data', jsonb_build_object('message', 'Hello from Admission Tracker')))
    returning id into v_id;
    return v_id;
end
$$;

create or replace function public.webhook_deliveries_list(p_id uuid, p_limit integer default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    w public.webhooks := private.webhook_require(p_id);
begin
    return (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'event', d.event, 'status', d.status, 'attempts', d.attempts,
                'next_at', case when d.status = 'failed' then d.next_at end, 'response_code', d.response_code,
                'response_text', d.response_text, 'created_at', d.created_at, 'done_at', d.done_at, 'payload', d.payload)
                order by d.created_at desc), '[]')
            from (select * from public.webhook_deliveries where webhook_id = w.id order by created_at desc
                  limit least(greatest(coalesce(p_limit, 50), 1), 200)) d);
end
$$;

create or replace function public.webhook_redeliver(p_delivery uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    d public.webhook_deliveries;
    v_id uuid;
begin
    select * into d from public.webhook_deliveries where id = p_delivery and institution_id = public.current_institution_id();
    if d.id is null then
        raise exception 'Delivery not found.' using errcode = 'P0002';
    end if;
    perform private.webhook_require(d.webhook_id);
    insert into public.webhook_deliveries (institution_id, webhook_id, event, payload)
    values (d.institution_id, d.webhook_id, d.event, d.payload || jsonb_build_object('redelivery_of', d.id))
    returning id into v_id;
    return v_id;
end
$$;

-- An API key is shown once. Only its sha256 is kept.
create or replace function public.api_key_create(p_name text, p_source_key text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_key text := 'atk_' || private.random_token();
    k public.api_keys;
    src uuid;
begin
    if inst is null or not public.has_permission('settings.manage') then
        raise exception 'Only admins can change integrations.' using errcode = '42501';
    end if;
    if (select count(*) from public.api_keys where institution_id = inst and revoked_at is null) >= 10 then
        raise exception 'At most 10 active keys. Revoke one first.' using errcode = '22023';
    end if;
    if nullif(btrim(p_source_key), '') is not null then
        select id into src from public.lead_sources where institution_id = inst and key = btrim(p_source_key);
        if src is null then
            raise exception 'Unknown source.' using errcode = '22023';
        end if;
    end if;
    insert into public.api_keys (institution_id, name, prefix, source_id, created_by)
    values (inst, btrim(p_name), left(v_key, 10), src, auth.uid()) returning * into k;
    insert into private.api_key_hashes (key_id, hash) values (k.id, private.sha256_hex(v_key));
    perform private.audit(inst, 'api_key.created', 'api_key', k.id::text, null, jsonb_build_object('name', k.name, 'prefix', k.prefix));
    return jsonb_build_object('id', k.id, 'key', v_key, 'prefix', k.prefix);
end
$$;

create or replace function public.api_key_revoke(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    k public.api_keys;
begin
    if not public.has_permission('settings.manage') then
        raise exception 'Only admins can change integrations.' using errcode = '42501';
    end if;
    update public.api_keys set revoked_at = now(), revoked_by = auth.uid()
    where id = p_id and institution_id = public.current_institution_id() and revoked_at is null
    returning * into k;
    if k.id is null then
        raise exception 'Key not found.' using errcode = 'P0002';
    end if;
    perform private.audit(k.institution_id, 'api_key.revoked', 'api_key', k.id::text, null, jsonb_build_object('name', k.name, 'prefix', k.prefix));
end
$$;

-- ---------------------------------------------------------------------------
-- Incoming: POST /functions/v1/lead-api with the key (service role only). 60 requests a minute per key.
-- Errors: 28000 bad key, 54000 too many, 22023 bad input, P0001 a plan limit.
-- ---------------------------------------------------------------------------

create or replace function public.api_lead_create(p_key text, p_lead jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    k public.api_keys;
    hits integer;
    v_phone text;
    v_email text;
    existing uuid;
    v_id uuid;
    course uuid;
    src uuid;
begin
    select ak.* into k from private.api_key_hashes h join public.api_keys ak on ak.id = h.key_id
    where h.hash = private.sha256_hex(coalesce(p_key, '')) and ak.revoked_at is null;
    if k.id is null or not ('leads.create' = any (k.scopes))
       or exists (select 1 from public.institutions i where i.id = k.institution_id and i.status not in ('active', 'trial')) then
        raise exception 'Invalid API key.' using errcode = '28000';
    end if;
    insert into private.api_key_hits (key_id, minute, n) values (k.id, date_trunc('minute', now()), 1)
    on conflict (key_id, minute) do update set n = private.api_key_hits.n + 1
    returning n into hits;
    if hits > 60 then
        raise exception 'Too many requests. Try again in a minute.' using errcode = '54000';
    end if;
    update public.api_keys set last_used_at = now(), use_count = use_count + 1 where id = k.id;
    if jsonb_typeof(p_lead) is distinct from 'object' then
        raise exception 'Send a JSON object.' using errcode = '22023';
    end if;
    v_phone := public.bd_mobile(p_lead ->> 'phone');
    if v_phone is null then
        raise exception 'phone must be a Bangladesh mobile number.' using errcode = '22023';
    end if;
    v_email := nullif(lower(btrim(coalesce(p_lead ->> 'email', ''))), '');
    if v_email is not null and v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
        raise exception 'email is not valid.' using errcode = '22023';
    end if;
    select id into existing from public.leads
    where institution_id = k.institution_id and deleted_at is null and merged_into is null
      and (phone = v_phone or alt_phone = v_phone or v_phone = any (extra_phones))
    order by created_at limit 1;
    if existing is not null then
        insert into public.lead_activity (institution_id, lead_id, action, details)
        values (k.institution_id, existing, 'api', jsonb_build_object('again', true, 'key', k.name,
            'external_id', left(p_lead ->> 'external_id', 100), 'note', left(p_lead ->> 'note', 500)));
        return jsonb_build_object('id', existing, 'duplicate', true);
    end if;
    src := coalesce((select id from public.lead_sources where institution_id = k.institution_id and key = p_lead ->> 'source'),
        k.source_id, (select id from public.lead_sources where institution_id = k.institution_id and key = 'website'));
    perform set_config('app.lead_system_write', 'on', true);
    v_id := private.lead_insert(k.institution_id, jsonb_strip_nulls(jsonb_build_object(
        'name', left(coalesce(nullif(btrim(p_lead ->> 'name'), ''), 'Web applicant'), 120),
        'phone', v_phone, 'email', v_email, 'area', left(nullif(btrim(p_lead ->> 'area'), ''), 120),
        'notes', left(nullif(btrim(p_lead ->> 'note'), ''), 5000), 'source_id', src, 'assignment_method', 'form')));
    course := (select id from public.courses where institution_id = k.institution_id and is_active
               and (id::text = p_lead ->> 'course' or lower(name) = lower(btrim(p_lead ->> 'course'))) limit 1);
    if course is not null then
        insert into public.lead_courses (lead_id, course_id, institution_id) values (v_id, course, k.institution_id);
        update public.leads set course_ids = array[course], pipeline_course_id = course where id = v_id;
    end if;
    perform set_config('app.lead_system_write', 'off', true);
    insert into public.lead_activity (institution_id, lead_id, action, details)
    values (k.institution_id, v_id, 'api', jsonb_build_object('key', k.name, 'external_id', left(p_lead ->> 'external_id', 100)));
    return jsonb_build_object('id', v_id, 'duplicate', false);
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke all on function private.webhook_events(), private.webhook_url_ok(text), private.webhook_require(uuid),
    private.webhook_lead_json(uuid), private.webhook_emit(uuid, text, jsonb), private.webhook_lead_trigger(),
    private.webhook_payment_trigger(), private.webhook_failed(public.webhook_deliveries, integer, text), private.webhooks_tick()
    from public, anon, authenticated;
revoke all on function public.integrations_get(), public.webhook_save(uuid, text, text, text[], boolean), public.webhook_rotate(uuid),
    public.webhook_delete(uuid), public.webhook_test(uuid), public.webhook_deliveries_list(uuid, integer), public.webhook_redeliver(uuid),
    public.api_key_create(text, text), public.api_key_revoke(uuid), public.api_lead_create(text, jsonb)
    from public, anon;
grant execute on function public.integrations_get(), public.webhook_save(uuid, text, text, text[], boolean), public.webhook_rotate(uuid),
    public.webhook_delete(uuid), public.webhook_test(uuid), public.webhook_deliveries_list(uuid, integer), public.webhook_redeliver(uuid),
    public.api_key_create(text, text), public.api_key_revoke(uuid)
    to authenticated;
revoke all on function public.api_lead_create(text, jsonb) from authenticated;
grant execute on function public.api_lead_create(text, jsonb) to service_role;
