-- SMS Center: the total counts the STOP link (D268). A promotional SMS gets " Stop: <link>" at the end when
-- Messaging rules turn the STOP link on (D233, added by the sms_messages trigger), which can push a message into one
-- more SMS. The preview now counts it, with a sample link of the real length, and says how long it is (`stop_len`);
-- the send adds up the SMS as queued, after the link, so the balance check and the result match what is billed.

-- The STOP link a promotional SMS of this institution would end with (a sample token of the real length), or null
-- when it is off or the web address is not set.
create or replace function private.sms_stop_sample(p_institution_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select ' Stop: https://' || h.value || '/i/' || i.slug || '/stop/' || repeat('x', 12)
    from private.platform_config h, public.institutions i
    where h.key = 'web_host' and i.id = p_institution_id
      and coalesce((private.setting(p_institution_id, 'messaging_policy') ->> 'optout_link_in_promo')::boolean, false)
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
    -- a send larger than the known balance is refused before it queues (mockup review 2)
    select c.balance, c.read_at into bal from public.sms_balance_cache c where c.institution_id = inst;
    if bal.balance is not null and bal.read_at > now() - interval '30 minutes' and parts > bal.balance then
        raise exception 'Not enough SMS balance (needs %, have %).', parts, round(bal.balance) using errcode = '22023';
    end if;
    update public.sms_batches set total = n where id = bid;
    perform private.audit(inst, 'sms.batch', 'sms_batch', bid::text, null,
        jsonb_build_object('group', grp, 'queued', n, 'parts', parts, 'sender', s.sender_id, 'scheduled_at', at));
    return jsonb_build_object('batch_id', bid, 'queued', n, 'parts', parts, 'skipped', skipped, 'scheduled_at', at);
end
$$;

revoke execute on function private.sms_stop_sample(uuid) from public, anon, authenticated;
