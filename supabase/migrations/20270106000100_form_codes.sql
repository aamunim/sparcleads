-- D256: phone codes on the public forms. A code SMS really goes out through the institution's SMS company
-- and default sender (D183 queue), so `sms_provider_ready` is now true when SMS is set up and on. A code
-- that cannot be sent leaves the entry for review. The page can ask for a new code (60 s apart, 3 per entry).

alter table public.form_verifications add column sent_at timestamptz not null default now();

-- SMS is set up: on in Settings → SMS, a working SMS company and an active sender.
create or replace function private.sms_provider_ready(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((private.sms_cfg(p_institution_id) ->> 'enabled')::boolean, false)
        and exists (select 1 from public.sms_senders s
                    where s.institution_id = p_institution_id and s.is_active and s.provider_id = private.sms_ready(p_institution_id))
$$;

-- One code SMS in the institution's language; false when it cannot go out.
create or replace function private.form_code_send(p_institution_id uuid, p_phone text, p_code text, p_ledger bigint)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    prov uuid := private.sms_ready(p_institution_id);
    s public.sms_senders;
    lang text := coalesce(private.setting(p_institution_id, 'comms_default_language') #>> '{}', 'bn');
    who text;
    body text;
    bid uuid;
    mid bigint;
begin
    if not private.sms_provider_ready(p_institution_id) then
        return false;
    end if;
    select * into s from public.sms_senders where institution_id = p_institution_id and provider_id = prov and is_active
    order by is_default desc, created_at limit 1;
    select coalesce(nullif(private.setting(p_institution_id, 'branding') ->> 'short_name', ''),
                    case when lang = 'en' then i.name else coalesce(i.name_bn, i.name) end)
    into who from public.institutions i where i.id = p_institution_id;
    body := case when lang = 'en'
        then who || ': your code is ' || p_code || '. It works for 10 minutes. Do not share it.'
        else who || ': আপনার কোড ' || p_code || '। ১০ মিনিট কাজ করবে। কাউকে বলবেন না।' end;
    insert into public.sms_batches (institution_id, audience, name, message, sender_ref, sender_text, sender_kind, provider_id, total)
    values (p_institution_id, 'otp', 'Form code', left(body, 1000), s.id, s.sender_id, s.kind, prov, 1)
    returning id into bid;
    insert into public.sms_messages (institution_id, batch_id, phone, body, parts, ledger_id)
    values (p_institution_id, bid, p_phone, body, public.sms_parts(body), p_ledger)
    returning id into mid;
    perform private.sms_dispatch(mid);
    return true;
end
$$;

-- ---------------------------------------------------------------------------
-- Submit: sends the code (replaces 1-I2)
-- ---------------------------------------------------------------------------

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
        -- the code goes out by SMS now; if it cannot (blocked number, no sender) the entry waits for review
        if not coalesce((led ->> 'allow')::boolean, false)
           or not private.form_code_send(inst, phone, code, (led ->> 'ledger_id')::bigint) then
            update public.public_form_entries set status = 'held', reasons = array_append(reasons, 'code_not_sent') where id = entry;
            return ok;
        end if;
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


-- ---------------------------------------------------------------------------
-- A new code for the same entry: 60 seconds apart, at most 3 per entry, within the day's limit
-- ---------------------------------------------------------------------------

create or replace function public.public_resend_code(p_verification_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v public.form_verifications;
    e public.public_form_entries;
    prot jsonb;
    code text;
    led jsonb;
    wait integer;
begin
    select * into v from public.form_verifications where id = p_verification_id for update;
    select * into e from public.public_form_entries where id = v.entry_id;
    if v.id is null or e.status <> 'pending_code' or v.tries >= 5 or v.created_at < now() - interval '1 hour' then
        return jsonb_build_object('ok', false, 'error', 'expired');
    end if;
    wait := 60 - extract(epoch from now() - v.sent_at)::int;
    if wait > 0 then
        return jsonb_build_object('ok', false, 'error', 'wait', 'seconds', wait);
    end if;
    prot := private.form_protection(v.institution_id, e.form_key);
    if v.sent_count >= 3 or (select coalesce(sum(sent_count), 0) from public.form_verifications
                             where institution_id = v.institution_id and created_at > now() - interval '1 day')
                            >= (prot ->> 'codes_per_day')::int then
        return jsonb_build_object('ok', false, 'error', 'code_limit');
    end if;
    code := lpad((floor(random() * 1000000))::int::text, 6, '0');
    led := private.message_reserve(v.institution_id, private.contact_point(v.institution_id, 'phone', v.phone_norm), 'sms',
        'transactional', 'system', 'form_code:' || e.id || ':' || (v.sent_count + 1), 'form_code');
    if not coalesce((led ->> 'allow')::boolean, false)
       or not private.form_code_send(v.institution_id, v.phone_norm, code, (led ->> 'ledger_id')::bigint) then
        return jsonb_build_object('ok', false, 'error', 'code_limit');
    end if;
    update public.form_verifications
    set code_hash = private.sha256_hex(e.id::text || ':' || code), expires_at = now() + interval '10 minutes',
        sent_count = sent_count + 1, sent_at = now(), tries = 0, ledger_id = (led ->> 'ledger_id')::bigint
    where id = v.id;
    return jsonb_build_object('ok', true, 'masked', left(v.phone_norm, 3) || '•••••' || right(v.phone_norm, 3));
end
$$;

revoke all on function private.form_code_send(uuid, text, text, bigint) from public, anon, authenticated;
revoke execute on function public.public_resend_code(uuid) from public;
grant execute on function public.public_resend_code(uuid) to anon, authenticated;
