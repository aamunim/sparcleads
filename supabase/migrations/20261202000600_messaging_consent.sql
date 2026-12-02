-- 1-I1: messaging consent, opt-out, frequency caps and sending hours (§1.25). One gate,
-- can_message(), that every sending path calls; a ledger of queued and sent messages for caps;
-- STOP keywords from incoming SMS / WhatsApp; the opt-out link. Decisions D45–D48.

-- ---------------------------------------------------------------------------
-- Policy and rights
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('messaging_policy',
     '{"type": "object", "additionalProperties": false, "properties": {
        "promo_requires_opt_in": {"type": "object", "additionalProperties": false, "properties": {
            "sms": {"type": "boolean"}, "whatsapp": {"type": "boolean"}, "email": {"type": "boolean"}}},
        "optout_blocks_transactional": {"type": "boolean"},
        "keywords": {"type": "object", "additionalProperties": false, "properties": {
            "stop": {"type": "array", "maxItems": 20, "items": {"type": "string", "minLength": 1, "maxLength": 20}},
            "stop_all": {"type": "array", "maxItems": 20, "items": {"type": "string", "minLength": 1, "maxLength": 20}},
            "start": {"type": "array", "maxItems": 20, "items": {"type": "string", "minLength": 1, "maxLength": 20}}}},
        "confirm_text": {"type": "object", "additionalProperties": false, "properties": {
            "en": {"type": "string", "minLength": 1, "maxLength": 160}, "bn": {"type": "string", "minLength": 1, "maxLength": 70}}},
        "promo_window": {"type": "object", "additionalProperties": false, "required": ["start", "end", "days"], "properties": {
            "start": {"type": "string", "pattern": "^([01][0-9]|2[0-3]):[0-5][0-9]$"},
            "end": {"type": "string", "pattern": "^([01][0-9]|2[0-3]):[0-5][0-9]$"},
            "days": {"type": "array", "minItems": 1, "uniqueItems": true, "items": {"enum": ["sat", "sun", "mon", "tue", "wed", "thu", "fri"]}},
            "hold_on_holidays": {"type": "boolean"}}},
        "transactional_window": {"type": "object", "additionalProperties": false, "required": ["start", "end"], "properties": {
            "start": {"type": "string", "pattern": "^([01][0-9]|2[0-3]):[0-5][0-9]$"},
            "end": {"type": "string", "pattern": "^([01][0-9]|2[0-3]):[0-5][0-9]$"}}},
        "caps": {"type": "object", "additionalProperties": false, "properties": {
            "sms_promo_day": {"type": "integer", "minimum": 0, "maximum": 50},
            "sms_promo_7d": {"type": "integer", "minimum": 0, "maximum": 50},
            "sms_promo_30d": {"type": "integer", "minimum": 0, "maximum": 50},
            "wa_promo_day": {"type": "integer", "minimum": 0, "maximum": 50},
            "wa_promo_7d": {"type": "integer", "minimum": 0, "maximum": 50},
            "all_day": {"type": "integer", "minimum": 0, "maximum": 50},
            "transactional_day": {"type": "integer", "minimum": 0, "maximum": 50}}},
        "freq_cap_action": {"enum": ["skip", "defer"]},
        "optout_link_in_promo": {"type": "boolean"},
        "optout_alert_pct": {"type": "number", "minimum": 0, "maximum": 100},
        "call_dnc_mode": {"enum": ["warn", "block"]}}}',
     '{"promo_requires_opt_in": {"sms": false, "whatsapp": false, "email": false},
       "optout_blocks_transactional": false,
       "keywords": {"stop": ["stop", "unsubscribe", "বন্ধ", "বাতিল"], "stop_all": ["stop all"], "start": ["start", "চালু"]},
       "confirm_text": {"en": "You will not get messages from {institution} any more. Reply START to receive them again.",
                        "bn": "{institution} থেকে আর মেসেজ পাবেন না। আবার পেতে START লিখে পাঠান।"},
       "promo_window": {"start": "09:00", "end": "20:00", "days": ["sat", "sun", "mon", "tue", "wed", "thu"], "hold_on_holidays": false},
       "transactional_window": {"start": "07:00", "end": "22:00"},
       "caps": {"sms_promo_day": 1, "sms_promo_7d": 3, "sms_promo_30d": 8, "wa_promo_day": 1, "wa_promo_7d": 4, "all_day": 2,
                "transactional_day": 10},
       "freq_cap_action": "skip", "optout_link_in_promo": false, "optout_alert_pct": 3, "call_dnc_mode": "warn"}',
     'Who may get promotional messages, stop words, sending hours and limits per person (§1.25.10).', 'config.messaging');

update public.roles set permissions = permissions || array['consent.view', 'consent.manage', 'consent.reopt_in',
        'consent.declare_import', 'config.messaging']
where key = 'admin' and not ('consent.view' = any (permissions));
update public.roles set permissions = permissions || array['consent.view']
where key = 'team_leader' and not ('consent.view' = any (permissions));

create or replace function private.seed_institution_defaults()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into public.roles (institution_id, key, name_en, name_bn, rank, permissions, is_system, acts_as)
    values
        (new.id, 'owner', 'Owner', 'মালিক', 100, array['*'], true, 'admin'),
        (new.id, 'admin', 'Admin', 'অ্যাডমিন', 90, array[
            'settings.manage', 'users.manage', 'members.invite', 'members.deactivate',
            'leads.view_all', 'leads.edit_all', 'leads.assign', 'leads.delete', 'leads.merge',
            'leads.export', 'import.run', 'reports.view_all', 'payments.manage',
            'discounts.approve', 'audit.view', 'config.branches', 'config.roles',
            'config.terminology', 'config.modules', 'config.branding', 'settings.language',
            'security.view_staff', 'security.reset_2fa', 'security.sign_out_others', 'config.fields', 'config.forms',
            'consent.view', 'consent.manage', 'consent.reopt_in', 'consent.declare_import', 'config.messaging'], true, 'admin'),
        (new.id, 'manager', 'Manager', 'ম্যানেজার', 70, array[
            'leads.view_all', 'leads.edit_all', 'leads.assign', 'leads.merge', 'leads.export',
            'reports.view_all', 'discounts.approve_limited'], false, 'team_lead'),
        (new.id, 'team_leader', 'Team Leader', 'টিম লিডার', 60, array[
            'leads.view_team', 'leads.edit_team', 'leads.assign', 'leads.merge',
            'reports.view_team', 'discounts.approve_limited', 'consent.view'], true, 'team_lead'),
        (new.id, 'counsellor', 'Counsellor', 'কাউন্সেলর', 40, array[
            'leads.view_own', 'leads.edit_own'], true, 'caller'),
        (new.id, 'accounts', 'Accounts', 'হিসাব', 30, array[
            'leads.view_all', 'payments.manage', 'discounts.approve', 'billing.view'], false, 'caller'),
        (new.id, 'viewer', 'Viewer', 'দর্শক', 10, array['leads.view_all'], false, 'caller');
    return new;
end
$$;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

-- Unguessable URL-safe token of n characters (opt-out links, inbound links).
create or replace function private.short_token(p_len integer)
returns text
language sql
volatile
set search_path = ''
as $$
    select left(translate(encode(extensions.gen_random_bytes(p_len), 'base64'), '+/=', 'xyz'), p_len)
$$;

-- A salt per institution for number hashes that outlive the lead (§1.25.11).
-- (keyed by tenant_id: a platform-side secret, never read by members or exported)
-- lint: platform-table institution_salts
create table private.institution_salts (
    tenant_id uuid primary key references public.institutions (id) on delete cascade,
    salt bytea not null default extensions.gen_random_bytes(16)
);
alter table private.institution_salts enable row level security;

create table public.contact_points (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    kind text not null check (kind in ('phone', 'wa', 'email')),
    value_norm text,
    value_hash text not null,
    optout_token text not null default private.short_token(12),
    created_at timestamptz not null default now(),
    unique (institution_id, kind, value_hash)
);
-- lint: global-unique contact_points_optout_token_key
create unique index contact_points_optout_token_key on public.contact_points (optout_token);

create table public.contact_consent (
    contact_point_id uuid not null references public.contact_points (id) on delete cascade,
    channel text not null check (channel in ('sms', 'whatsapp', 'email', 'call')),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    status text not null default 'unknown' check (status in ('unknown', 'opted_in', 'opted_out', 'opted_out_all')),
    last_method text,
    last_event_id bigint,
    updated_at timestamptz not null default now(),
    primary key (contact_point_id, channel)
);
create index contact_consent_optouts_idx on public.contact_consent (institution_id, updated_at desc)
    where status in ('opted_out', 'opted_out_all');

create table public.consent_texts (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    form_key text not null check (form_key in ('public_apply', 'public_refer', 'program_page')),
    version integer not null,
    text_en text not null check (length(text_en) between 1 and 300),
    text_bn text not null check (length(text_bn) between 1 and 300),
    channels text[] not null default array['sms', 'whatsapp'],
    published_at timestamptz not null default now(),
    unique (institution_id, form_key, version)
);

create table public.consent_events (
    id bigint generated always as identity primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    contact_point_id uuid not null references public.contact_points (id) on delete cascade,
    channel text not null check (channel in ('sms', 'whatsapp', 'email', 'call')),
    action text not null check (action in ('opt_in', 'opt_out', 'opt_out_all', 'reopt_in', 'expired')),
    method text not null check (method in ('public_form', 'staff_verbal', 'staff_written', 'import_declared', 'sms_keyword',
        'wa_keyword', 'wa_button', 'optout_page', 'api', 'system')),
    source_ref text check (length(source_ref) <= 200),
    consent_text_version_id uuid references public.consent_texts (id),
    by_user uuid references auth.users (id),
    ip_hash text,
    user_agent_short text check (length(user_agent_short) <= 120),
    note text check (length(note) <= 300),
    applied boolean not null default true,
    created_at timestamptz not null default now()
);
create index consent_events_point_idx on public.consent_events (contact_point_id, created_at desc);
create index consent_events_recent_idx on public.consent_events (institution_id, created_at desc);

-- One row per inbound channel: the token in the provider's forwarding URL (§1.25.5, rotatable).
create table public.inbound_channels (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    channel text not null check (channel in ('sms', 'whatsapp')),
    token text not null default private.short_token(32),
    created_at timestamptz not null default now(),
    last_received_at timestamptz,
    primary key (institution_id, channel)
);
-- lint: global-unique inbound_channels_token_key
create unique index inbound_channels_token_key on public.inbound_channels (token);

create table public.inbound_messages (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    channel text not null check (channel in ('sms', 'whatsapp')),
    from_point_id uuid references public.contact_points (id) on delete set null,
    body text not null check (length(body) <= 1000),
    provider_msg_id text not null check (length(provider_msg_id) <= 200),
    matched_keyword text,
    received_at timestamptz not null default now(),
    lead_id uuid,
    unique (institution_id, channel, provider_msg_id)
);

-- Every queued or sent message to an applicant or guardian, whichever channel: caps count it.
create table public.message_ledger (
    id bigint generated always as identity primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    contact_point_id uuid not null references public.contact_points (id) on delete cascade,
    channel text not null check (channel in ('sms', 'whatsapp', 'email')),
    class text not null check (class in ('transactional', 'promotional', 'optout_confirm')),
    purpose text check (length(purpose) <= 60),
    source text not null check (source in ('sms_batch', 'automation', 'template', 'api', 'system')),
    source_ref text check (length(source_ref) <= 200),
    status text not null default 'queued' check (status in ('queued', 'sent', 'failed', 'cancelled', 'suppressed')),
    send_at timestamptz not null,
    created_at timestamptz not null default now()
);
create index message_ledger_point_idx on public.message_ledger (contact_point_id, channel, send_at);

create table public.send_suppressions (
    id bigint generated always as identity primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    contact_point_id uuid not null references public.contact_points (id) on delete cascade,
    channel text not null check (channel in ('sms', 'whatsapp', 'email')),
    reason text not null check (reason in ('opted_out', 'no_consent', 'freq_cap', 'quiet_window', 'blocked')),
    source text not null check (source in ('sms_batch', 'automation', 'template', 'api', 'system')),
    source_ref text check (length(source_ref) <= 200),
    created_at timestamptz not null default now()
);
create index send_suppressions_recent_idx on public.send_suppressions (institution_id, created_at desc);

alter table public.contact_points enable row level security;
alter table public.contact_consent enable row level security;
alter table public.consent_texts enable row level security;
alter table public.consent_events enable row level security;
alter table public.inbound_channels enable row level security;
alter table public.inbound_messages enable row level security;
alter table public.message_ledger enable row level security;
alter table public.send_suppressions enable row level security;

create policy contact_points_select on public.contact_points for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('consent.view')));
create policy contact_consent_select on public.contact_consent for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('consent.view')));
create policy consent_texts_select on public.consent_texts for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
create policy consent_events_select on public.consent_events for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('consent.view')));
create policy inbound_channels_select on public.inbound_channels for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('config.messaging')));
create policy inbound_messages_select on public.inbound_messages for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('consent.view')));
create policy message_ledger_select on public.message_ledger for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('consent.view')));
create policy send_suppressions_select on public.send_suppressions for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('consent.view')));

revoke all on public.contact_points, public.contact_consent, public.consent_texts, public.consent_events,
    public.inbound_channels, public.inbound_messages, public.message_ledger, public.send_suppressions from anon, authenticated;
grant select on public.contact_points, public.contact_consent, public.consent_texts, public.consent_events,
    public.inbound_channels, public.inbound_messages, public.message_ledger, public.send_suppressions to authenticated;

-- Consent events are append-only, even for owners; only deleting the whole institution removes them.
create or replace function private.consent_events_append_only()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if current_setting('app.tenant_delete', true) = 'on' then
        return old;
    end if;
    raise exception 'Consent history cannot be changed.' using errcode = '42501';
end
$$;
create trigger consent_events_append_only before update or delete on public.consent_events
    for each row execute function private.consent_events_append_only();

-- ---------------------------------------------------------------------------
-- Contact points and consent
-- ---------------------------------------------------------------------------

-- Normalised value: phone and WhatsApp by bd_mobile, email trimmed and lowercased; null = not messageable.
create or replace function private.contact_norm(p_kind text, p_value text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case p_kind
        when 'phone' then public.bd_mobile(p_value)
        when 'wa' then public.bd_mobile(p_value)
        when 'email' then nullif(lower(btrim(p_value)), '')
    end
$$;

create or replace function private.contact_point(p_institution_id uuid, p_kind text, p_value text, p_create boolean default true)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    norm text := private.contact_norm(p_kind, p_value);
    salt bytea;
    hash text;
    v_id uuid;
begin
    if norm is null or (p_kind = 'email' and norm !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$') then
        return null;
    end if;
    insert into private.institution_salts (tenant_id) values (p_institution_id) on conflict do nothing;
    select s.salt into salt from private.institution_salts s where s.tenant_id = p_institution_id;
    hash := encode(extensions.digest(salt || convert_to(p_kind || ':' || norm, 'UTF8'), 'sha256'), 'hex');
    select id into v_id from public.contact_points where institution_id = p_institution_id and kind = p_kind and value_hash = hash;
    if v_id is null and p_create then
        insert into public.contact_points (institution_id, kind, value_norm, value_hash)
        values (p_institution_id, p_kind, norm, hash)
        on conflict (institution_id, kind, value_hash) do update set value_norm = excluded.value_norm
        returning id into v_id;
    elsif v_id is not null then
        -- a number seen again after its lead was anonymised gets its value back
        update public.contact_points set value_norm = norm where id = v_id and value_norm is null;
    end if;
    return v_id;
end
$$;

create or replace function private.consent_status(p_point uuid, p_channel text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((select status from public.contact_consent where contact_point_id = p_point and channel = p_channel), 'unknown')
$$;

-- Applies one consent event (§1.25.4–5). Rules that keep a stop in place (D46):
--  * an opt-in from a public form, an import or the API never lifts an opt-out;
--  * lifting a stop the person sent themselves needs a fresh keyword or a written note by staff.
-- The event is always kept; `applied` says whether the status changed.
create or replace function private.consent_apply(
    p_institution_id uuid, p_point uuid, p_channel text, p_action text, p_method text,
    p_source_ref text default null, p_text_version uuid default null, p_by uuid default null,
    p_ip_hash text default null, p_user_agent text default null, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    cur text := private.consent_status(p_point, p_channel);
    new_status text;
    v_applied boolean := true;
    v_action text := p_action;
    ev bigint;
begin
    if p_action in ('opt_in', 'reopt_in') then
        if cur in ('opted_out', 'opted_out_all') then
            v_action := 'reopt_in';
            v_applied := p_method in ('sms_keyword', 'wa_keyword', 'wa_button', 'staff_written');
        end if;
        new_status := 'opted_in';
    elsif p_action = 'opt_out' then
        -- a plain stop never softens a stop-all
        new_status := case when cur = 'opted_out_all' then 'opted_out_all' else 'opted_out' end;
    elsif p_action = 'opt_out_all' then
        new_status := 'opted_out_all';
    else
        new_status := 'unknown';
    end if;
    insert into public.consent_events (institution_id, contact_point_id, channel, action, method, source_ref,
        consent_text_version_id, by_user, ip_hash, user_agent_short, note, applied)
    values (p_institution_id, p_point, p_channel, v_action, p_method, p_source_ref, p_text_version, p_by, p_ip_hash,
        left(p_user_agent, 120), p_note, v_applied)
    returning id into ev;
    if v_applied then
        insert into public.contact_consent (contact_point_id, channel, institution_id, status, last_method, last_event_id, updated_at)
        values (p_point, p_channel, p_institution_id, new_status, p_method, ev, now())
        on conflict (contact_point_id, channel) do update
            set status = excluded.status, last_method = excluded.last_method, last_event_id = excluded.last_event_id,
                updated_at = now();
    end if;
    return jsonb_build_object('event_id', ev, 'applied', v_applied, 'status', case when v_applied then new_status else cur end);
end
$$;

-- Staff record consent for a number or email (§1.25.4 item 2, §1.25.7). Anyone who can write may
-- record a stop; an opt-in needs consent.manage; lifting a stop needs consent.reopt_in and a written note.
create or replace function public.consent_record(
    p_kind text, p_value text, p_channels text[], p_action text, p_method text, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    pt uuid;
    ch text;
    result jsonb := '{}';
    r jsonb;
begin
    if not public.can_write() then
        raise exception 'You can''t change this now.' using errcode = '42501';
    end if;
    if p_action not in ('opt_in', 'opt_out', 'opt_out_all') then
        raise exception 'Unknown action.' using errcode = '22023';
    end if;
    if p_method not in ('staff_verbal', 'staff_written', 'import_declared') then
        raise exception 'Choose how they told you.' using errcode = '22023';
    end if;
    if p_method = 'import_declared' and not public.has_permission('consent.declare_import') then
        raise exception 'You don''t have permission to declare consent.' using errcode = '42501';
    end if;
    if p_action = 'opt_in' and not public.has_permission('consent.manage') then
        raise exception 'You don''t have permission to record an agreement.' using errcode = '42501';
    end if;
    if coalesce(cardinality(p_channels), 0) = 0 then
        raise exception 'Choose at least one channel.' using errcode = '22023';
    end if;
    pt := private.contact_point(inst, p_kind, p_value);
    if pt is null then
        raise exception 'Not a valid number or email: %', p_value using errcode = '22023';
    end if;
    foreach ch in array p_channels loop
        if ch not in ('sms', 'whatsapp', 'email', 'call') then
            raise exception 'Unknown channel: %', ch using errcode = '22023';
        end if;
        if p_action = 'opt_in' and private.consent_status(pt, ch) in ('opted_out', 'opted_out_all') then
            if not public.has_permission('consent.reopt_in') then
                raise exception 'They stopped messages. Only someone allowed to record a new agreement can change this.'
                    using errcode = '42501';
            end if;
            if p_method <> 'staff_written' or length(btrim(coalesce(p_note, ''))) = 0 then
                raise exception 'They stopped by themselves. Note how they asked to receive messages again.' using errcode = '22023';
            end if;
        end if;
        r := private.consent_apply(inst, pt, ch, p_action, p_method, null, null, auth.uid(), null, null, nullif(btrim(p_note), ''));
        result := result || jsonb_build_object(ch, r -> 'status');
    end loop;
    return jsonb_build_object('contact_point_id', pt, 'status', result);
end
$$;

-- The Consent card: status per channel and the history, newest first (§1.25.7 item 1).
create or replace function public.consent_get(p_kind text, p_value text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    pt uuid;
begin
    if not public.has_permission('consent.view') then
        raise exception 'You don''t have permission to see consent.' using errcode = '42501';
    end if;
    pt := private.contact_point(inst, p_kind, p_value, false);
    return jsonb_build_object(
        'contact_point_id', pt,
        'status', coalesce((select jsonb_object_agg(c.channel, jsonb_build_object('status', c.status, 'method', c.last_method,
                                'at', c.updated_at)) from public.contact_consent c where c.contact_point_id = pt), '{}'),
        'history', coalesce((select jsonb_agg(jsonb_build_object('channel', e.channel, 'action', e.action, 'method', e.method,
                                'applied', e.applied, 'note', e.note, 'by', p.full_name, 'at', e.created_at) order by e.created_at desc, e.id desc)
                             from (select * from public.consent_events where contact_point_id = pt
                                   order by created_at desc, id desc limit 100) e
                             left join public.profiles p on p.id = e.by_user), '[]'));
end
$$;

-- More → Opted out: 50 per page, keyset by date; numbers masked unless consent.manage (§1.25.7 item 3).
create or replace function public.optouts_list(p_channel text default null, p_before timestamptz default null, p_limit integer default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    full_numbers boolean := public.has_permission('consent.manage');
begin
    if not public.has_permission('consent.view') then
        raise exception 'You don''t have permission to see consent.' using errcode = '42501';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object(
            'contact_point_id', x.contact_point_id, 'kind', x.kind, 'channel', x.channel, 'status', x.status,
            'method', x.last_method, 'at', x.updated_at,
            'value', case when full_numbers then x.value_norm
                          else private.mask_target(case x.kind when 'email' then 'email' else 'phone' end, x.value_norm) end)
            order by x.updated_at desc)
        from (select c.*, p.kind, p.value_norm from public.contact_consent c join public.contact_points p on p.id = c.contact_point_id
              where c.institution_id = inst and c.status in ('opted_out', 'opted_out_all')
                and (p_channel is null or c.channel = p_channel) and (p_before is null or c.updated_at < p_before)
              order by c.updated_at desc limit least(greatest(p_limit, 1), 50)) x), '[]');
end
$$;

-- Publishing a changed consent text makes a new frozen version (§1.25.4 item 1).
create or replace function public.publish_consent_text(p_form_key text, p_text_en text, p_text_bn text, p_channels text[])
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    last public.consent_texts;
begin
    if not public.can_write() or not public.has_permission('config.forms') then
        raise exception 'You don''t have permission to change forms.' using errcode = '42501';
    end if;
    if not p_channels <@ array['sms', 'whatsapp', 'email'] or coalesce(cardinality(p_channels), 0) = 0 then
        raise exception 'Choose the channels the agreement covers.' using errcode = '22023';
    end if;
    select * into last from public.consent_texts where institution_id = inst and form_key = p_form_key order by version desc limit 1;
    if last.id is not null and last.text_en = btrim(p_text_en) and last.text_bn = btrim(p_text_bn) and last.channels = p_channels then
        return last.version;
    end if;
    insert into public.consent_texts (institution_id, form_key, version, text_en, text_bn, channels)
    values (inst, p_form_key, coalesce(last.version, 0) + 1, btrim(p_text_en), btrim(p_text_bn), p_channels);
    return coalesce(last.version, 0) + 1;
end
$$;

-- ---------------------------------------------------------------------------
-- The gate: blocked, opted out, no consent, caps, sending hours (§1.25.6)
-- ---------------------------------------------------------------------------

-- Start of the next sending window at or after p_at (institution time zone); null when none in 8 days.
create or replace function private.next_window(p_institution_id uuid, p_class text, p_at timestamptz)
returns timestamptz
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    tz text := (select time_zone from public.institutions where id = p_institution_id);
    pol jsonb := private.setting(p_institution_id, 'messaging_policy');
    win jsonb := case when p_class = 'promotional' then pol -> 'promo_window' else pol -> 'transactional_window' end;
    days jsonb := coalesce(win -> 'days', '["sat", "sun", "mon", "tue", "wed", "thu", "fri"]');
    local_day date := (p_at at time zone tz)::date;
    d date;
    w_start timestamptz;
    w_end timestamptz;
begin
    for i in 0..8 loop
        d := local_day + i;
        if days ? (array['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'])[extract(isodow from d)::int] then
            w_start := (d + (win ->> 'start')::time) at time zone tz;
            w_end := (d + (win ->> 'end')::time) at time zone tz;
            if p_at < w_end then
                return greatest(p_at, w_start);
            end if;
        end if;
    end loop;
    return null;
end
$$;

-- Whether a cap is reached for a message at p_at; promotional caps per channel and all channels,
-- a safety cap for transactional (§1.25.6 item 4). Days are the institution's local days.
create or replace function private.cap_reached(p_institution_id uuid, p_point uuid, p_channel text, p_class text, p_at timestamptz)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    tz text := (select time_zone from public.institutions where id = p_institution_id);
    caps jsonb := private.setting(p_institution_id, 'messaging_policy') -> 'caps';
    day0 date := (p_at at time zone tz)::date;
    n_day integer;
    n_7 integer;
    n_30 integer;
    n_all integer;
    lim integer;
begin
    if p_class = 'optout_confirm' then
        return false;
    end if;
    select count(*) filter (where (l.send_at at time zone tz)::date = day0 and l.channel = p_channel and l.class = p_class),
           count(*) filter (where (l.send_at at time zone tz)::date > day0 - 7 and l.channel = p_channel and l.class = p_class),
           count(*) filter (where l.channel = p_channel and l.class = p_class),
           count(*) filter (where (l.send_at at time zone tz)::date = day0 and l.class = 'promotional')
    into n_day, n_7, n_30, n_all
    from public.message_ledger l
    where l.contact_point_id = p_point and l.status in ('queued', 'sent')
      and (l.send_at at time zone tz)::date > day0 - 30 and (l.send_at at time zone tz)::date <= day0;
    if p_class = 'transactional' then
        lim := (caps ->> 'transactional_day')::int;
        return lim > 0 and n_day >= lim;
    end if;
    -- 0 means no limit
    return (p_channel = 'sms' and ((caps ->> 'sms_promo_day')::int > 0 and n_day >= (caps ->> 'sms_promo_day')::int
                                or (caps ->> 'sms_promo_7d')::int > 0 and n_7 >= (caps ->> 'sms_promo_7d')::int
                                or (caps ->> 'sms_promo_30d')::int > 0 and n_30 >= (caps ->> 'sms_promo_30d')::int))
        or (p_channel = 'whatsapp' and ((caps ->> 'wa_promo_day')::int > 0 and n_day >= (caps ->> 'wa_promo_day')::int
                                     or (caps ->> 'wa_promo_7d')::int > 0 and n_7 >= (caps ->> 'wa_promo_7d')::int))
        or ((caps ->> 'all_day')::int > 0 and n_all >= (caps ->> 'all_day')::int);
end
$$;

-- {allow, reason, not_before}. Volatile, so it sees a contact point made earlier in the same statement. reason: blocked, opted_out, no_consent, freq_cap, quiet_window.
-- quiet_window is not a refusal: allow stays true and not_before says when (it is never dropped).
create or replace function private.can_message(
    p_institution_id uuid, p_point uuid, p_channel text, p_class text, p_at timestamptz default now())
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    pol jsonb := private.setting(p_institution_id, 'messaging_policy');
    pt public.contact_points;
    st text;
    at_ok timestamptz;
    later timestamptz;
begin
    select * into pt from public.contact_points where id = p_point and institution_id = p_institution_id;
    if pt.id is null or pt.value_norm is null then
        return jsonb_build_object('allow', false, 'reason', 'blocked');
    end if;
    -- 1. blocked: practice institutions, the fake demo range (D17), the blocked list (§1.28)
    if (select is_practice from public.institutions where id = p_institution_id)
       or (pt.kind in ('phone', 'wa') and public.is_fake_mobile(pt.value_norm))
       or (to_regclass('public.blocked_numbers') is not null and private.is_blocked(p_institution_id, pt.kind, pt.value_norm)) then
        return jsonb_build_object('allow', false, 'reason', 'blocked');
    end if;
    -- 2. opted out
    st := private.consent_status(p_point, p_channel);
    if p_class <> 'optout_confirm' and (st = 'opted_out_all'
        or (st = 'opted_out' and (p_class = 'promotional' or coalesce((pol ->> 'optout_blocks_transactional')::boolean, false)))) then
        return jsonb_build_object('allow', false, 'reason', 'opted_out');
    end if;
    -- 3. no consent
    if p_class = 'promotional' and st = 'unknown' and coalesce((pol -> 'promo_requires_opt_in' ->> p_channel)::boolean, false) then
        return jsonb_build_object('allow', false, 'reason', 'no_consent');
    end if;
    -- 5. sending hours (checked before the cap so the cap counts the real send day)
    at_ok := case when p_class = 'optout_confirm' then p_at else private.next_window(p_institution_id, p_class, p_at) end;
    if at_ok is null then
        return jsonb_build_object('allow', false, 'reason', 'quiet_window');
    end if;
    -- 4. frequency caps; defer moves to the next day that allows, at most 3 days later
    if private.cap_reached(p_institution_id, p_point, p_channel, p_class, at_ok) then
        if pol ->> 'freq_cap_action' = 'defer' then
            for i in 1..3 loop
                later := private.next_window(p_institution_id, p_class,
                    ((((at_ok at time zone (select time_zone from public.institutions where id = p_institution_id))::date + i)::timestamp)
                     at time zone (select time_zone from public.institutions where id = p_institution_id)));
                if later is not null and later <= at_ok + interval '3 days'
                   and not private.cap_reached(p_institution_id, p_point, p_channel, p_class, later) then
                    return jsonb_build_object('allow', true, 'reason', 'freq_cap', 'not_before', later);
                end if;
            end loop;
        end if;
        return jsonb_build_object('allow', false, 'reason', 'freq_cap');
    end if;
    if at_ok > p_at then
        return jsonb_build_object('allow', true, 'reason', 'quiet_window', 'not_before', at_ok);
    end if;
    return jsonb_build_object('allow', true, 'reason', null, 'not_before', null);
end
$$;

-- Blocked list hook; §1.28 (step 1-I2) replaces it with the real check.
create or replace function private.is_blocked(p_institution_id uuid, p_kind text, p_value text)
returns boolean
language sql
stable
set search_path = ''
as $$
    select false
$$;

-- What screens ask before sending: one number or email, a channel, a class (§1.25.6).
create or replace function public.can_message(p_kind text, p_value text, p_channel text, p_class text, p_at timestamptz default now())
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    pt uuid;
begin
    if not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    if p_channel not in ('sms', 'whatsapp', 'email') or p_class not in ('transactional', 'promotional') then
        raise exception 'Unknown channel or class.' using errcode = '22023';
    end if;
    pt := private.contact_point(inst, p_kind, p_value, false);
    if pt is null then
        if private.contact_norm(p_kind, p_value) is null then
            return jsonb_build_object('allow', false, 'reason', 'blocked');
        end if;
        -- a number never seen has no consent record; check it as unknown
        return private.can_message(inst, private.contact_point(inst, p_kind, p_value, true), p_channel, p_class, p_at);
    end if;
    return private.can_message(inst, pt, p_channel, p_class, p_at);
end
$$;

-- Senders reserve a place before queuing: under an advisory lock per point and channel, check the
-- gate and, when allowed, write the ledger row (§1.25.6 concurrency). A refusal is logged as a
-- suppression. Returns the gate result plus ledger_id.
create or replace function private.message_reserve(
    p_institution_id uuid, p_point uuid, p_channel text, p_class text, p_source text,
    p_source_ref text default null, p_purpose text default null, p_at timestamptz default now())
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    gate jsonb;
    lid bigint;
begin
    perform pg_advisory_xact_lock(hashtextextended(p_institution_id::text || ':' || p_point::text || ':' || p_channel, 0));
    gate := private.can_message(p_institution_id, p_point, p_channel, p_class, p_at);
    if (gate ->> 'allow')::boolean then
        insert into public.message_ledger (institution_id, contact_point_id, channel, class, purpose, source, source_ref, send_at)
        values (p_institution_id, p_point, p_channel, p_class, p_purpose, p_source, p_source_ref,
            coalesce((gate ->> 'not_before')::timestamptz, p_at))
        returning id into lid;
        return gate || jsonb_build_object('ledger_id', lid);
    end if;
    insert into public.send_suppressions (institution_id, contact_point_id, channel, reason, source, source_ref)
    values (p_institution_id, p_point, p_channel, gate ->> 'reason', p_source, p_source_ref);
    return gate;
end
$$;

-- At send time the outbox checks again: a stop that arrived after queuing still stops it.
create or replace function private.message_recheck(p_ledger_id bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.message_ledger;
    st text;
    pol jsonb;
begin
    select * into l from public.message_ledger where id = p_ledger_id for update;
    if l.id is null or l.status <> 'queued' then
        return jsonb_build_object('allow', false, 'reason', 'not_queued');
    end if;
    pol := private.setting(l.institution_id, 'messaging_policy');
    st := private.consent_status(l.contact_point_id, l.channel);
    if l.class <> 'optout_confirm' and (st = 'opted_out_all'
        or (st = 'opted_out' and (l.class = 'promotional' or coalesce((pol ->> 'optout_blocks_transactional')::boolean, false)))) then
        update public.message_ledger set status = 'suppressed' where id = l.id;
        insert into public.send_suppressions (institution_id, contact_point_id, channel, reason, source, source_ref)
        values (l.institution_id, l.contact_point_id, l.channel, 'opted_out', l.source, l.source_ref);
        return jsonb_build_object('allow', false, 'reason', 'opted_out');
    end if;
    return jsonb_build_object('allow', true);
end
$$;

-- ---------------------------------------------------------------------------
-- Incoming SMS / WhatsApp: STOP words (§1.25.5 items 1–2)
-- ---------------------------------------------------------------------------

-- trim, lowercase, Bangla digits to English, punctuation removed, spaces collapsed
create or replace function private.keyword_norm(p_text text)
returns text
language sql
immutable
set search_path = ''
as $$
    select btrim(regexp_replace(regexp_replace(translate(lower(coalesce(p_text, '')), '০১২৩৪৫৬৭৮৯', '0123456789'),
        '[[:punct:]।]+', ' ', 'g'), '\s+', ' ', 'g'))
$$;

-- 'stop_all', 'stop', 'start' or null: the whole message is a keyword, or starts with one and a space.
-- The longest keyword wins, so "stop all" is not read as "stop".
create or replace function private.keyword_match(p_institution_id uuid, p_body text)
returns table (action text, keyword text)
language sql
stable
security definer
set search_path = ''
as $$
    with words as (
        select k.list, private.keyword_norm(w) as word
        from jsonb_each(private.setting(p_institution_id, 'messaging_policy') -> 'keywords') as k(list, arr),
             jsonb_array_elements_text(k.arr) as w
    )
    select list, word from words
    where word <> '' and (private.keyword_norm(p_body) = word or private.keyword_norm(p_body) like word || ' %')
    order by length(word) desc
    limit 1
$$;

-- Called by the Edge Function sms-inbound (and the WhatsApp webhook) with the institution token.
-- Stores the message once per provider id, matches STOP / START words, applies them, and says
-- whether one confirmation SMS should go out (once per number per 24 h).
create or replace function public.inbound_receive(p_token text, p_channel text, p_from text, p_body text, p_provider_msg_id text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    ic public.inbound_channels;
    pt uuid;
    m record;
    msg_id uuid;
    act text;
    res jsonb;
    channels text[];
    ch text;
    confirm jsonb;
    pol jsonb;
    inst_name text;
    lang text;
begin
    select * into ic from public.inbound_channels where token = p_token and channel = p_channel;
    if ic.institution_id is null then
        raise exception 'Unknown link.' using errcode = '42501';
    end if;
    -- 60 messages a minute per link (§1.25.12)
    if (select count(*) from public.inbound_messages where institution_id = ic.institution_id and channel = p_channel
        and received_at > now() - interval '1 minute') >= 60 then
        raise exception 'Too many messages.' using errcode = '54000';
    end if;
    if length(coalesce(p_body, '')) > 1000 or coalesce(p_provider_msg_id, '') = '' then
        raise exception 'Bad message.' using errcode = '22023';
    end if;
    update public.inbound_channels set last_received_at = now() where institution_id = ic.institution_id and channel = p_channel;
    pt := private.contact_point(ic.institution_id, case when p_channel = 'whatsapp' then 'wa' else 'phone' end, p_from);
    select * into m from private.keyword_match(ic.institution_id, p_body);
    insert into public.inbound_messages (institution_id, channel, from_point_id, body, provider_msg_id, matched_keyword)
    values (ic.institution_id, p_channel, pt, coalesce(p_body, ''), p_provider_msg_id, m.keyword)
    on conflict (institution_id, channel, provider_msg_id) do nothing
    returning id into msg_id;
    if msg_id is null then
        return jsonb_build_object('duplicate', true);
    end if;
    if pt is null or m.action is null then
        return jsonb_build_object('stored', msg_id, 'action', null);
    end if;
    act := case m.action when 'stop' then 'opt_out' when 'stop_all' then 'opt_out_all' else 'opt_in' end;
    -- a stop by SMS stops SMS and WhatsApp to that number; STOP ALL also stops email is not knowable here
    channels := case when act = 'opt_in' then array[p_channel] else array['sms', 'whatsapp'] end;
    foreach ch in array channels loop
        if ch = p_channel then
            res := private.consent_apply(ic.institution_id, pt, ch, act,
                case p_channel when 'whatsapp' then 'wa_keyword' else 'sms_keyword' end, 'inbound:' || msg_id);
        else
            -- the same number on the other channel is its own contact point
            perform private.consent_apply(ic.institution_id,
                private.contact_point(ic.institution_id, case when ch = 'whatsapp' then 'wa' else 'phone' end, p_from),
                ch, act, case p_channel when 'whatsapp' then 'wa_keyword' else 'sms_keyword' end, 'inbound:' || msg_id);
        end if;
    end loop;
    -- one confirmation per number per 24 h, never counted in caps
    if act <> 'opt_in' and p_channel = 'sms' and not exists (
        select 1 from public.message_ledger where contact_point_id = pt and class = 'optout_confirm' and created_at > now() - interval '24 hours') then
        pol := private.setting(ic.institution_id, 'messaging_policy');
        select name into inst_name from public.institutions where id = ic.institution_id;
        lang := coalesce(private.setting(ic.institution_id, 'comms_default_language') #>> '{}', 'bn');
        confirm := private.message_reserve(ic.institution_id, pt, 'sms', 'optout_confirm', 'system', 'inbound:' || msg_id, 'optout_confirm');
        confirm := confirm || jsonb_build_object('text', replace(pol -> 'confirm_text' ->> lang, '{institution}', inst_name));
    end if;
    return jsonb_build_object('stored', msg_id, 'action', act, 'status', res -> 'status', 'confirm', confirm);
end
$$;

-- Settings → Messaging rules: the forwarding link; rotating makes the old one stop at once (audited).
create or replace function public.inbound_link(p_channel text, p_rotate boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    ic public.inbound_channels;
begin
    if not public.has_permission('config.messaging') or (p_rotate and not public.can_write()) then
        raise exception 'You don''t have permission to change messaging rules.' using errcode = '42501';
    end if;
    if p_channel not in ('sms', 'whatsapp') then
        raise exception 'Unknown channel.' using errcode = '22023';
    end if;
    insert into public.inbound_channels (institution_id, channel) values (inst, p_channel) on conflict do nothing;
    if p_rotate then
        update public.inbound_channels set token = private.short_token(32), created_at = now()
        where institution_id = inst and channel = p_channel;
        perform private.audit(inst, 'messaging.inbound_link_rotated', 'inbound_channel', p_channel, null, null);
    end if;
    select * into ic from public.inbound_channels where institution_id = inst and channel = p_channel;
    return jsonb_build_object('token', ic.token, 'created_at', ic.created_at, 'last_received_at', ic.last_received_at);
end
$$;

-- ---------------------------------------------------------------------------
-- Opt-out link (§1.25.5 item 3): public page /{inst}/stop/<token>
-- ---------------------------------------------------------------------------

create or replace function public.optout_page(p_token text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    -- only the institution's name is revealed
    select jsonb_build_object('institution', i.name)
    from public.contact_points p join public.institutions i on i.id = p.institution_id
    where p.optout_token = p_token and i.status not in ('deleting', 'deleted')
$$;

create or replace function public.optout_page_submit(p_token text, p_all boolean, p_ip_hash text default null, p_user_agent text default null)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    pt public.contact_points;
    ch text;
begin
    select * into pt from public.contact_points where optout_token = p_token;
    if pt.id is null then
        return false;
    end if;
    -- at most 10 page events per number per hour
    if (select count(*) from public.consent_events where contact_point_id = pt.id and method = 'optout_page'
        and created_at > now() - interval '1 hour') >= 10 then
        raise exception 'Too many tries. Try again later.' using errcode = '54000';
    end if;
    foreach ch in array case when p_all then array['sms', 'whatsapp', 'email'] else array['sms'] end loop
        perform private.consent_apply(pt.institution_id, pt.id, ch, case when p_all then 'opt_out_all' else 'opt_out' end,
            'optout_page', null, null, null, p_ip_hash, p_user_agent);
    end loop;
    return true;
end
$$;

-- Old suppressions and inbound messages go (§1.25.3: 60 and 90 days).
create or replace function private.consent_retention()
returns void
language sql
security definer
set search_path = ''
as $$
    delete from public.send_suppressions where created_at < now() - interval '60 days';
    delete from public.inbound_messages where received_at < now() - interval '90 days';
$$;
do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('consent-retention', '17 3 * * *', 'select private.consent_retention()');
    end if;
end
$$;

revoke execute on function public.consent_record(text, text, text[], text, text, text), public.consent_get(text, text),
    public.optouts_list(text, timestamptz, integer), public.publish_consent_text(text, text, text, text[]),
    public.can_message(text, text, text, text, timestamptz), public.inbound_link(text, boolean),
    public.inbound_receive(text, text, text, text, text), public.optout_page(text),
    public.optout_page_submit(text, boolean, text, text)
    from public, anon, authenticated;
grant execute on function public.consent_record(text, text, text[], text, text, text), public.consent_get(text, text),
    public.optouts_list(text, timestamptz, integer), public.publish_consent_text(text, text, text, text[]),
    public.can_message(text, text, text, text, timestamptz), public.inbound_link(text, boolean)
    to authenticated;
grant execute on function public.inbound_receive(text, text, text, text, text) to service_role;
-- the opt-out page is public; its route handler calls these with the anon key
grant execute on function public.optout_page(text), public.optout_page_submit(text, boolean, text, text) to anon, authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
