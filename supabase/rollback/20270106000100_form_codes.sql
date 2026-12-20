-- Rollback for 20270106000100_form_codes.sql: codes are reserved but not sent, as in 1-I2.

drop function if exists public.public_resend_code(uuid);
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

create or replace function private.sms_provider_ready(p_institution_id uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
    select false
$$;

drop function if exists private.form_code_send(uuid, text, text, bigint);
alter table public.form_verifications drop column if exists sent_at;
