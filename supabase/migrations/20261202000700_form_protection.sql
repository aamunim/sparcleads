-- 1-I2: public form spam protection (§1.28): blocked numbers and words, the junk scorer, held
-- entries and the form inbox, rate limits per institution with a platform circuit breaker, phone
-- codes. Leads are created from accepted entries once leads exist (Stage 2). Decisions D49–D52.

-- ---------------------------------------------------------------------------
-- Rights
-- ---------------------------------------------------------------------------

update public.roles set permissions = permissions || array['forms.review', 'forms.block', 'help.manage', 'practice.reset_all', 'training.view']
where key = 'admin' and not ('forms.review' = any (permissions));
update public.roles set permissions = permissions || array['forms.review', 'practice.reset_all', 'training.view']
where key = 'team_leader' and not ('forms.review' = any (permissions));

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
            'consent.view', 'consent.manage', 'consent.reopt_in', 'consent.declare_import', 'config.messaging',
            'forms.review', 'forms.block', 'help.manage', 'practice.reset_all', 'training.view'], true, 'admin'),
        (new.id, 'manager', 'Manager', 'ম্যানেজার', 70, array[
            'leads.view_all', 'leads.edit_all', 'leads.assign', 'leads.merge', 'leads.export',
            'reports.view_all', 'discounts.approve_limited'], false, 'team_lead'),
        (new.id, 'team_leader', 'Team Leader', 'টিম লিডার', 60, array[
            'leads.view_team', 'leads.edit_team', 'leads.assign', 'leads.merge',
            'reports.view_team', 'discounts.approve_limited', 'consent.view',
            'forms.review', 'practice.reset_all', 'training.view'], true, 'team_lead'),
        (new.id, 'counsellor', 'Counsellor', 'কাউন্সেলর', 40, array[
            'leads.view_own', 'leads.edit_own'], true, 'caller'),
        (new.id, 'accounts', 'Accounts', 'হিসাব', 30, array[
            'leads.view_all', 'payments.manage', 'discounts.approve', 'billing.view'], false, 'caller'),
        (new.id, 'viewer', 'Viewer', 'দর্শক', 10, array['leads.view_all'], false, 'caller');
    return new;
end
$$;

-- ---------------------------------------------------------------------------
-- Blocked numbers and words (§1.28.8)
-- ---------------------------------------------------------------------------

create table public.blocked_contacts (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    kind text not null check (kind in ('phone', 'email', 'device_hash')),
    value_norm text not null check (length(value_norm) between 1 and 200),
    reason text check (length(reason) <= 200),
    added_by uuid references auth.users (id),
    expires_at timestamptz,
    created_at timestamptz not null default now(),
    unique (institution_id, kind, value_norm)
);

create table public.blocked_words (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    word text not null check (length(btrim(word)) between 1 and 40),
    match text not null default 'word' check (match in ('word', 'contains')),
    added_by uuid references auth.users (id),
    created_at timestamptz not null default now(),
    unique (institution_id, word)
);

alter table public.blocked_contacts enable row level security;
alter table public.blocked_words enable row level security;
create policy blocked_contacts_select on public.blocked_contacts for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('forms.block')));
create policy blocked_words_select on public.blocked_words for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('forms.block')));

-- The messaging gate's blocked step now reads the list (§1.25.6 step 1).
create or replace function private.is_blocked(p_institution_id uuid, p_kind text, p_value text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from public.blocked_contacts b
                   where b.institution_id = p_institution_id
                     and b.kind = case when p_kind = 'wa' then 'phone' else p_kind end
                     and b.value_norm = p_value and (b.expires_at is null or b.expires_at > now()))
$$;

-- Add a number, email or word; days null = for ever. Returns the normalised value.
create or replace function public.block_add(p_kind text, p_value text, p_days integer default null, p_reason text default null)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    norm text;
begin
    if not public.can_write() or not public.has_permission('forms.block') then
        raise exception 'You don''t have permission to block.' using errcode = '42501';
    end if;
    if p_days is not null and p_days not in (7, 30) then
        raise exception 'Block for 7 days, 30 days or for ever.' using errcode = '22023';
    end if;
    if p_kind = 'word' then
        norm := lower(btrim(p_value));
        if length(norm) not between 1 and 40 then
            raise exception 'A word has 1–40 characters.' using errcode = '22023';
        end if;
        insert into public.blocked_words (institution_id, word, added_by) values (inst, norm, auth.uid())
        on conflict (institution_id, word) do nothing;
    else
        norm := private.contact_norm(p_kind, p_value);
        if p_kind not in ('phone', 'email') or norm is null then
            raise exception 'Not a valid number: %', p_value using errcode = '22023';
        end if;
        insert into public.blocked_contacts (institution_id, kind, value_norm, reason, added_by, expires_at)
        values (inst, p_kind, norm, nullif(btrim(p_reason), ''), auth.uid(), now() + make_interval(days => p_days))
        on conflict (institution_id, kind, value_norm) do update
            set expires_at = excluded.expires_at, reason = excluded.reason, added_by = excluded.added_by;
    end if;
    perform private.audit(inst, 'block.added', p_kind, norm, null, jsonb_build_object('days', p_days));
    return norm;
end
$$;

create or replace function public.block_remove(p_kind text, p_value text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    norm text := case when p_kind = 'word' then lower(btrim(p_value)) else private.contact_norm(p_kind, p_value) end;
begin
    if not public.can_write() or not public.has_permission('forms.block') then
        raise exception 'You don''t have permission to block.' using errcode = '42501';
    end if;
    if p_kind = 'word' then
        delete from public.blocked_words where institution_id = inst and word = norm;
    else
        delete from public.blocked_contacts where institution_id = inst and kind = p_kind and value_norm = norm;
    end if;
    perform private.audit(inst, 'block.removed', p_kind, norm, null, null);
end
$$;

-- CSV import of numbers (at most 5,000): {added, invalid: [line numbers]}.
create or replace function public.block_import(p_numbers text[])
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    bad integer[] := '{}';
    n integer := 0;
    norm text;
begin
    if not public.can_write() or not public.has_permission('forms.block') then
        raise exception 'You don''t have permission to block.' using errcode = '42501';
    end if;
    if cardinality(p_numbers) > 5000 then
        raise exception 'At most 5,000 numbers at a time.' using errcode = '54000';
    end if;
    for i in 1..coalesce(cardinality(p_numbers), 0) loop
        norm := public.bd_mobile(p_numbers[i]);
        if norm is null then
            bad := bad || i;
            continue;
        end if;
        insert into public.blocked_contacts (institution_id, kind, value_norm, reason, added_by)
        values (inst, 'phone', norm, 'import', auth.uid()) on conflict do nothing;
        n := n + 1;
    end loop;
    perform private.audit(inst, 'block.imported', 'phone', null, null, jsonb_build_object('added', n, 'invalid', cardinality(bad)));
    return jsonb_build_object('added', n, 'invalid', to_jsonb(bad));
end
$$;

-- ---------------------------------------------------------------------------
-- Entries, codes and limits
-- ---------------------------------------------------------------------------

create table public.public_form_entries (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    form_key text not null check (form_key in ('public_apply', 'public_refer')),
    fields jsonb not null check (jsonb_typeof(fields) = 'object' and pg_column_size(fields) <= 16384),
    phone_norm text,
    score integer not null default 0 check (score between 0 and 100),
    reasons text[] not null default '{}',
    status text not null check (status in ('accepted', 'held', 'dropped', 'pending_code', 'approved', 'rejected')),
    lead_id uuid,
    verified_phone_at timestamptz,
    device_hash text,
    created_at timestamptz not null default now(),
    reviewed_by uuid references auth.users (id),
    reviewed_at timestamptz
);
create index public_form_entries_inbox_idx on public.public_form_entries (institution_id, status, created_at desc);
create index public_form_entries_phone_idx on public.public_form_entries (institution_id, phone_norm, created_at desc);
create index public_form_entries_device_idx on public.public_form_entries (institution_id, device_hash, created_at desc);

create table public.form_verifications (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    entry_id uuid not null references public.public_form_entries (id) on delete cascade,
    phone_norm text not null,
    code_hash text not null,
    expires_at timestamptz not null,
    tries integer not null default 0,
    sent_count integer not null default 1,
    ledger_id bigint,
    created_at timestamptz not null default now()
);
create index form_verifications_phone_idx on public.form_verifications (institution_id, phone_norm, created_at desc);

-- Every submission attempt, even dropped ones, for the per-institution and platform limits.
create table public.public_form_hits (
    id bigint generated always as identity primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    form_key text not null,
    at timestamptz not null default now()
);
create index public_form_hits_recent_idx on public.public_form_hits (institution_id, form_key, at desc);
create index public_form_hits_at_idx on public.public_form_hits (at);

alter table public.public_form_entries enable row level security;
alter table public.form_verifications enable row level security;
alter table public.public_form_hits enable row level security;
create policy public_form_entries_select on public.public_form_entries for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('forms.review')));
-- codes and hits have no policy: only the server reads them

revoke all on public.blocked_contacts, public.blocked_words, public.public_form_entries, public.form_verifications,
    public.public_form_hits from anon, authenticated;
grant select on public.blocked_contacts, public.blocked_words, public.public_form_entries to authenticated;

-- A platform list of throwaway email domains (+20 in the score).
-- lint: platform-table disposable_email_domains
create table public.disposable_email_domains (
    domain text primary key check (domain ~ '^[a-z0-9.-]+\.[a-z]{2,}$')
);
alter table public.disposable_email_domains enable row level security;
insert into public.disposable_email_domains (domain) values
    ('mailinator.com'), ('guerrillamail.com'), ('10minutemail.com'), ('tempmail.com'), ('temp-mail.org'),
    ('yopmail.com'), ('trashmail.com'), ('getnada.com'), ('sharklasers.com'), ('dispostable.com');

-- Secret for signing form tokens; made once per database, never leaves it.
-- lint: platform-table form_token_secret
create table private.form_token_secret (
    id boolean primary key default true check (id),
    secret bytea not null default extensions.gen_random_bytes(32)
);
alter table private.form_token_secret enable row level security;
insert into private.form_token_secret default values;

-- Protection settings of a form (§1.28.3): the layout's `protection`, over the defaults.
create or replace function private.form_protection(p_institution_id uuid, p_form_key text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'sms_code', 'off', 'captcha', 'off', 'min_fill_seconds', 3, 'per_number_hour', 3, 'per_device_hour', 10,
        'per_form_10min', 60, 'codes_per_day', 200, 'doubtful_from', 30, 'junk_from', 70,
        'doubtful_action', 'hold', 'junk_action', 'drop',
        'points', jsonb_build_object('bad_name', 40, 'blocked_word', 50, 'link_in_note', 30, 'busy_device', 25,
            'number_other_name', 20, 'disposable_email', 20, 'too_fast', 15, 'captcha_low', 20, 'captcha_unavailable', 20))
        || coalesce((select l.layout -> 'protection' from public.form_layouts l
                     where l.institution_id = p_institution_id and l.form_key = p_form_key and l.status = 'published'
                     order by l.level_id nulls first limit 1), '{}')
$$;

-- Letters counted the Bangla-aware way (§1.28 additions): Unicode letters plus the Bengali block
-- (vowel signs and other combining marks included), after NFC normalisation.
create or replace function private.letter_count(p_text text)
returns integer
language sql
immutable
set search_path = ''
as $$
    select regexp_count(normalize(coalesce(p_text, ''), NFC), '[[:alpha:]ঀ-৿]')
$$;

-- The junk score (§1.28.5): {score 0–100, reasons[]}. Pure apart from the lookups of recent entries.
create or replace function private.form_score(
    p_institution_id uuid, p_form_key text, p_fields jsonb, p_device_hash text, p_fill_seconds numeric, p_protection jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    pts jsonb := p_protection -> 'points';
    name text := normalize(btrim(coalesce(p_fields ->> 'name', '')), NFC);
    note text := coalesce(p_fields ->> 'note', '');
    email text := lower(btrim(coalesce(p_fields ->> 'email', '')));
    phone text := public.bd_mobile(p_fields ->> 'phone');
    score integer := 0;
    reasons text[] := '{}';
    w record;
    text_all text := lower(name || ' ' || note);
begin
    if name ~ '[0-9০-৯]' or name ~* '(https?://|www\.)' or name ~ '(.)\1{3,}' or private.letter_count(name) < 2 then
        score := score + coalesce((pts ->> 'bad_name')::int, 0); reasons := array_append(reasons, 'bad_name');
    end if;
    for w in select word, match from public.blocked_words where institution_id = p_institution_id loop
        if (w.match = 'contains' and position(w.word in text_all) > 0)
           or (w.match = 'word' and text_all ~ ('(^|[^[:alnum:]ঀ-৿])' || regexp_replace(w.word, '([.*+?^${}()|\[\]\\])', '\\\1', 'g')
                                                || '($|[^[:alnum:]ঀ-৿])')) then
            score := score + coalesce((pts ->> 'blocked_word')::int, 0); reasons := array_append(reasons, 'blocked_word');
            exit;
        end if;
    end loop;
    if note ~* '(https?://|www\.|[a-z0-9-]+\.(com|net|org|xyz|top|info|bd)\b)' then
        score := score + coalesce((pts ->> 'link_in_note')::int, 0); reasons := array_append(reasons, 'link_in_note');
    end if;
    if p_device_hash is not null and (select count(*) from public.public_form_entries e
            where e.institution_id = p_institution_id and e.device_hash = p_device_hash and e.created_at > now() - interval '1 hour') >= 3 then
        score := score + coalesce((pts ->> 'busy_device')::int, 0); reasons := array_append(reasons, 'busy_device');
    end if;
    if phone is not null and exists (select 1 from public.public_form_entries e
            where e.institution_id = p_institution_id and e.phone_norm = phone and e.created_at > now() - interval '24 hours'
              and lower(btrim(e.fields ->> 'name')) <> lower(name)) then
        score := score + coalesce((pts ->> 'number_other_name')::int, 0); reasons := array_append(reasons, 'number_other_name');
    end if;
    if email <> '' and exists (select 1 from public.disposable_email_domains d where d.domain = split_part(email, '@', 2)) then
        score := score + coalesce((pts ->> 'disposable_email')::int, 0); reasons := array_append(reasons, 'disposable_email');
    end if;
    if p_fill_seconds is not null and p_fill_seconds < 2 * coalesce((p_protection ->> 'min_fill_seconds')::numeric, 3) then
        score := score + coalesce((pts ->> 'too_fast')::int, 0); reasons := array_append(reasons, 'too_fast');
    end if;
    return jsonb_build_object('score', least(score, 100), 'reasons', to_jsonb(reasons));
end
$$;

create or replace function private.form_token_sign(p_payload text)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select p_payload || '.' || rtrim(translate(encode(extensions.hmac(convert_to(p_payload, 'UTF8'),
        (select secret from private.form_token_secret), 'sha256'), 'base64'), '+/', '-_'), '=')
$$;

-- The public page loads the form and a signed token: institution, form, issued time, nonce (2 h).
create or replace function public.public_form_info(p_slug text, p_form_key text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst public.institutions;
    prot jsonb;
    payload text;
begin
    select * into inst from public.institutions where slug = lower(p_slug);
    if inst.id is null or p_form_key not in ('public_apply', 'public_refer')
       or inst.status not in ('trial', 'active', 'past_due', 'grace') then
        return jsonb_build_object('open', false);
    end if;
    prot := private.form_protection(inst.id, p_form_key);
    payload := inst.id::text || ':' || p_form_key || ':' || extract(epoch from now())::bigint || ':' || private.short_token(12);
    return jsonb_build_object(
        'open', true,
        'institution', inst.name,
        'layout', (select l.layout - 'protection' from public.form_layouts l
                   where l.institution_id = inst.id and l.form_key = p_form_key and l.status = 'published'
                   order by l.level_id nulls first limit 1),
        'consent', (select jsonb_build_object('version_id', t.id, 'text_en', t.text_en, 'text_bn', t.text_bn, 'channels', t.channels)
                    from public.consent_texts t where t.institution_id = inst.id and t.form_key = p_form_key
                    order by t.version desc limit 1),
        'captcha', prot ->> 'captcha',
        'form_token', private.form_token_sign(payload));
end
$$;

-- Whether this institution can send code SMS. The SMS adapter (§5.5) replaces it; until then false.
create or replace function private.sms_provider_ready(p_institution_id uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
    select false
$$;

-- What happens to an accepted entry. Stage 2 replaces it to create the lead through create_lead.
create or replace function private.form_entry_accepted(p_entry_id uuid)
returns uuid
language sql
set search_path = ''
as $$
    select null::uuid
$$;

-- Submit (§1.28.4). Order: form open → limits → honeypot / fill time → blocked lists → score →
-- decision. A dropped or held entry gets the same answer as an accepted one. Never returns ids,
-- scores or reasons except the verification id when a code is needed.
create or replace function public.public_submit(
    p_form_token text, p_fields jsonb, p_honeypot text default null, p_device_hash text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    parts text[];
    sig_ok boolean;
    inst uuid;
    v_form text;
    issued timestamptz;
    prot jsonb;
    phone text;
    email text;
    scored jsonb;
    v_score integer;
    v_status text;
    entry uuid;
    fill numeric;
    ok constant jsonb := jsonb_build_object('ok', true);
    code text;
    pt uuid;
    ver uuid;
    led jsonb;
begin
    parts := string_to_array(split_part(p_form_token, '.', 1), ':');
    sig_ok := cardinality(parts) = 4 and private.form_token_sign(split_part(p_form_token, '.', 1)) = p_form_token;
    if not sig_ok then
        return jsonb_build_object('ok', false, 'error', 'expired');
    end if;
    inst := parts[1]::uuid;
    v_form := parts[2];
    issued := to_timestamp(parts[3]::bigint);
    if issued < now() - interval '2 hours' then
        return jsonb_build_object('ok', false, 'error', 'expired');
    end if;
    if not exists (select 1 from public.institutions where id = inst and status in ('trial', 'active', 'past_due', 'grace')) then
        return jsonb_build_object('ok', false, 'error', 'closed');
    end if;
    if jsonb_typeof(p_fields) <> 'object' or pg_column_size(p_fields) > 16384 then
        return jsonb_build_object('ok', false, 'error', 'invalid');
    end if;
    prot := private.form_protection(inst, v_form);
    phone := public.bd_mobile(p_fields ->> 'phone');
    email := nullif(lower(btrim(coalesce(p_fields ->> 'email', ''))), '');
    if phone is null or length(btrim(coalesce(p_fields ->> 'name', ''))) = 0 then
        return jsonb_build_object('ok', false, 'error', 'invalid');
    end if;

    -- limits: platform circuit breaker, this form, this number, this device
    if (select count(*) from public.public_form_hits where at > now() - interval '10 minutes') >= 5000 then
        return jsonb_build_object('ok', false, 'error', 'busy');
    end if;
    if (select count(*) from public.public_form_hits where institution_id = inst and form_key = v_form
        and at > now() - interval '10 minutes') >= (prot ->> 'per_form_10min')::int then
        return jsonb_build_object('ok', false, 'error', 'busy');
    end if;
    insert into public.public_form_hits (institution_id, form_key) values (inst, v_form);
    if (select count(*) from public.public_form_entries where institution_id = inst and phone_norm = phone
        and created_at > now() - interval '1 hour') >= (prot ->> 'per_number_hour')::int then
        return jsonb_build_object('ok', false, 'error', 'too_many');
    end if;
    -- above the device limit the entry still counts as doubtful (shared networks), it is not refused
    fill := extract(epoch from now() - issued);

    -- bots learn nothing: the same answer as success
    if coalesce(p_honeypot, '') <> '' or fill < (prot ->> 'min_fill_seconds')::numeric then
        insert into public.public_form_entries (institution_id, form_key, fields, phone_norm, score, reasons, status, device_hash)
        values (inst, v_form, p_fields, phone, 100, array[case when coalesce(p_honeypot, '') <> '' then 'trap' else 'too_fast' end],
            'dropped', p_device_hash);
        return ok;
    end if;
    if private.is_blocked(inst, 'phone', phone) or (email is not null and private.is_blocked(inst, 'email', email))
       or (p_device_hash is not null and private.is_blocked(inst, 'device_hash', p_device_hash)) then
        insert into public.public_form_entries (institution_id, form_key, fields, phone_norm, score, reasons, status, device_hash)
        values (inst, v_form, p_fields, phone, 100, array['blocked'], 'dropped', p_device_hash);
        return ok;
    end if;

    scored := private.form_score(inst, v_form, p_fields, p_device_hash, fill, prot);
    v_score := (scored ->> 'score')::int;
    if (select count(*) from public.public_form_entries where institution_id = inst and device_hash = p_device_hash
        and created_at > now() - interval '1 hour') >= (prot ->> 'per_device_hour')::int then
        v_score := greatest(v_score, (prot ->> 'doubtful_from')::int);
        scored := jsonb_set(scored, '{reasons}', (scored -> 'reasons') || '"device_limit"');
    end if;
    v_status := case
        when v_score >= (prot ->> 'junk_from')::int then case prot ->> 'junk_action' when 'hold' then 'held' else 'dropped' end
        when v_score >= (prot ->> 'doubtful_from')::int then case prot ->> 'doubtful_action'
            when 'accept' then 'accepted' when 'code' then 'pending_code' else 'held' end
        when prot ->> 'sms_code' = 'always' then 'pending_code'
        else 'accepted' end;
    -- codes need an SMS company and stay under the daily limit; otherwise the entry waits for review
    if v_status = 'pending_code' and (not private.sms_provider_ready(inst)
        or (select coalesce(sum(sent_count), 0) from public.form_verifications where institution_id = inst
            and created_at > now() - interval '1 day') >= (prot ->> 'codes_per_day')::int) then
        v_status := 'held';
    end if;
    insert into public.public_form_entries (institution_id, form_key, fields, phone_norm, score, reasons, status, device_hash)
    values (inst, v_form, p_fields, phone, v_score, array(select jsonb_array_elements_text(scored -> 'reasons')), v_status, p_device_hash)
    returning id into entry;

    -- the person ticked the consent box on an apply form (a referred friend's number gets none)
    if v_form = 'public_apply' and coalesce((p_fields ->> 'consent')::boolean, false) then
        pt := private.contact_point(inst, 'phone', phone);
        perform private.consent_apply(inst, pt, ch, 'opt_in', 'public_form', 'form_entry:' || entry,
            nullif(p_fields ->> 'consent_version_id', '')::uuid, null, p_device_hash)
        from unnest(coalesce((select t.channels from public.consent_texts t where t.institution_id = inst and t.form_key = v_form
                              order by t.version desc limit 1), array['sms', 'whatsapp'])) as ch;
    end if;

    if v_status = 'pending_code' then
        code := lpad((floor(random() * 1000000))::int::text, 6, '0');
        pt := private.contact_point(inst, 'phone', phone);
        led := private.message_reserve(inst, pt, 'sms', 'transactional', 'system', 'form_code:' || entry, 'form_code');
        insert into public.form_verifications (institution_id, entry_id, phone_norm, code_hash, expires_at, ledger_id)
        values (inst, entry, phone, private.sha256_hex(entry::text || ':' || code), now() + interval '10 minutes',
            (led ->> 'ledger_id')::bigint)
        returning id into ver;
        return jsonb_build_object('ok', true, 'need_code', true, 'verification_id', ver,
            'masked', left(phone, 3) || '•••••' || right(phone, 3));
    end if;
    if v_status = 'accepted' then
        update public.public_form_entries set lead_id = private.form_entry_accepted(entry) where id = entry;
    end if;
    return ok;
end
$$;

-- The 6-digit code (5 tries, 10 minutes) completes the entry.
create or replace function public.public_verify_code(p_verification_id uuid, p_code text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v public.form_verifications;
begin
    select * into v from public.form_verifications where id = p_verification_id for update;
    if v.id is null or v.expires_at < now() or v.tries >= 5 then
        return jsonb_build_object('ok', false, 'error', 'expired');
    end if;
    if private.sha256_hex(v.entry_id::text || ':' || btrim(translate(coalesce(p_code, ''), '০১২৩৪৫৬৭৮৯', '0123456789'))) <> v.code_hash then
        update public.form_verifications set tries = tries + 1 where id = v.id;
        return jsonb_build_object('ok', false, 'error', 'wrong_code', 'tries_left', 4 - v.tries);
    end if;
    update public.form_verifications set tries = 5 where id = v.id;
    update public.public_form_entries set status = 'accepted', verified_phone_at = now()
    where id = v.entry_id and status = 'pending_code';
    update public.public_form_entries set lead_id = private.form_entry_accepted(v.entry_id) where id = v.entry_id;
    return jsonb_build_object('ok', true);
end
$$;

-- ---------------------------------------------------------------------------
-- Form inbox (§1.28.7)
-- ---------------------------------------------------------------------------

create or replace function public.form_entries(p_tab text default 'held', p_before timestamptz default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    keep integer := 30;
begin
    if not public.has_permission('forms.review') then
        raise exception 'You don''t have permission to review form entries.' using errcode = '42501';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object(
            'id', e.id, 'form_key', e.form_key, 'name', e.fields ->> 'name', 'note', left(e.fields ->> 'note', 200),
            'phone', e.phone_norm, 'score', e.score, 'reasons', to_jsonb(e.reasons), 'created_at', e.created_at,
            'deleted_in_days', greatest(0, keep - extract(day from now() - e.created_at)::int),
            'reviewed_at', e.reviewed_at) order by e.created_at desc)
        from (select * from public.public_form_entries
              where institution_id = inst and status = case p_tab when 'dropped' then 'dropped' when 'approved' then 'approved' else 'held' end
                and (p_before is null or created_at < p_before)
              order by created_at desc limit 50) e), '[]');
end
$$;

-- Approve / reject / reject and block (one or many). A second reviewer is told who was first.
create or replace function public.form_entries_review(p_ids uuid[], p_action text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    e public.public_form_entries;
    done integer := 0;
    already jsonb := '[]';
begin
    if not public.can_write() or not public.has_permission('forms.review') then
        raise exception 'You don''t have permission to review form entries.' using errcode = '42501';
    end if;
    if p_action not in ('approve', 'reject', 'reject_block') then
        raise exception 'Unknown action.' using errcode = '22023';
    end if;
    if p_action = 'reject_block' and not public.has_permission('forms.block') then
        raise exception 'You don''t have permission to block.' using errcode = '42501';
    end if;
    for e in select * from public.public_form_entries where institution_id = inst and id = any (p_ids) order by id for update loop
        if e.status not in ('held', 'dropped') then
            already := already || jsonb_build_object('id', e.id, 'status', e.status,
                'by', (select full_name from public.profiles where id = e.reviewed_by), 'at', e.reviewed_at);
            continue;
        end if;
        update public.public_form_entries
        set status = case when p_action = 'approve' then 'approved' else 'rejected' end, reviewed_by = auth.uid(), reviewed_at = now()
        where id = e.id;
        if p_action = 'approve' then
            update public.public_form_entries set lead_id = private.form_entry_accepted(e.id) where id = e.id;
        elsif p_action = 'reject_block' and e.phone_norm is not null then
            insert into public.blocked_contacts (institution_id, kind, value_norm, reason, added_by)
            values (inst, 'phone', e.phone_norm, 'form entry rejected', auth.uid()) on conflict do nothing;
            perform private.audit(inst, 'block.added', 'phone', e.phone_norm, null, jsonb_build_object('from_entry', e.id));
        end if;
        done := done + 1;
    end loop;
    return jsonb_build_object('done', done, 'already', already);
end
$$;

-- Every 2 hours: reviewers hear about waiting entries (one notice per 2-hour slot, quiet hours respected).
create or replace function private.form_held_digest()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    r record;
    sent integer := 0;
    slot text := to_char(date_trunc('hour', now()) - make_interval(hours => extract(hour from now())::int % 2), 'YYYYMMDDHH24');
begin
    for r in
        select e.institution_id, count(*) as n
        from public.public_form_entries e
        where e.status = 'held' and e.created_at > now() - interval '2 hours'
        group by e.institution_id
    loop
        perform private.notify_i18n(r.institution_id, m.user_id, 'form_held',
            jsonb_build_object('en', jsonb_build_object('title', '🛡 ' || r.n || ' form entries are waiting for review'),
                               'bn', jsonb_build_object('title', '🛡 ' || r.n || 'টি ফর্ম এন্ট্রি দেখার অপেক্ষায়')),
            jsonb_build_object('route', '/forms/held'), 'form_held:' || slot, false)
        from public.memberships m
        join public.roles ro on ro.institution_id = m.institution_id and ro.key = m.role_key
        where m.institution_id = r.institution_id and m.status = 'active'
          and ('*' = any (ro.permissions) or 'forms.review' = any (ro.permissions));
        sent := sent + 1;
    end loop;
    return sent;
end
$$;

-- Retention: held and dropped 30 days, accepted 7, device hashes 2 days, hits 1 day (§1.28.6).
create or replace function private.form_retention()
returns void
language sql
security definer
set search_path = ''
as $$
    delete from public.public_form_entries where status in ('held', 'dropped', 'rejected') and created_at < now() - interval '30 days';
    delete from public.public_form_entries where status in ('accepted', 'approved', 'pending_code') and created_at < now() - interval '7 days';
    update public.public_form_entries set device_hash = null where device_hash is not null and created_at < now() - interval '2 days';
    delete from public.public_form_hits where at < now() - interval '1 day';
    delete from public.blocked_contacts where expires_at < now();
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('form-held-digest', '7 */2 * * *', 'select private.form_held_digest()');
        perform cron.schedule('form-retention', '27 3 * * *', 'select private.form_retention()');
    end if;
end
$$;

revoke execute on function public.block_add(text, text, integer, text), public.block_remove(text, text), public.block_import(text[]),
    public.public_form_info(text, text), public.public_submit(text, jsonb, text, text), public.public_verify_code(uuid, text),
    public.form_entries(text, timestamptz), public.form_entries_review(uuid[], text)
    from public, anon, authenticated;
grant execute on function public.block_add(text, text, integer, text), public.block_remove(text, text), public.block_import(text[]),
    public.form_entries(text, timestamptz), public.form_entries_review(uuid[], text)
    to authenticated;
grant execute on function public.public_form_info(text, text), public.public_submit(text, jsonb, text, text),
    public.public_verify_code(uuid, text) to anon, authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
