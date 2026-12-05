-- Stage 5-C: SMS Center — sending to leads, and the SMS history (§5.2 8.3–8.5, 8.7).
-- Every lead SMS is promotional and passes the messaging gate (§1.25): it reserves a place in
-- message_ledger, waits for the sending hours when the gate says so, and is checked again just
-- before it leaves. AI SMS (§8.6) is not built (D183).

alter table public.sms_messages add column ledger_id bigint references public.message_ledger (id) on delete set null;
alter table public.sms_messages add column not_before timestamptz;

-- ---------------------------------------------------------------------------
-- Queue: honour the gate's "not before" and re-check consent just before sending
-- ---------------------------------------------------------------------------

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
begin
    select s.id, s.institution_id, s.phone, s.body, s.ledger_id, b.sender_text into m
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
    select api_key into v_key from private.sms_provider_keys where provider_id = prov.id;
    url := replace(replace(replace(replace(prov.send_url,
        '{api_key}', private.url_encode(v_key)),
        '{sender_id}', private.url_encode(m.sender_text)),
        '{number}', private.url_encode(private.sms_number(m.phone, prov.number_format))),
        '{message}', private.url_encode(m.body));
    rid := private.web_request(prov.method, url, 20000);
    if rid is null then
        update public.sms_messages set status = 'failed', tries = tries + 1, done_at = now(),
            error = 'This server can''t make web requests (pg_net is off).'
        where id = m.id;
        return;
    end if;
    update public.sms_messages set status = 'sending', request_id = rid, tries = tries + 1, done_at = now() where id = m.id;
end
$$;

-- The timeline item, and the ledger row follows the message (sent / failed / cancelled).
create or replace function private.sms_messages_on_sent()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.status = 'sent' and old.status is distinct from 'sent' and new.lead_id is not null then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        select new.institution_id, new.lead_id, b.created_by, 'sms_sent',
            jsonb_build_object('body', left(new.body, 500), 'sender', b.sender_text, 'batch_id', b.id, 'name', b.name)
        from public.sms_batches b where b.id = new.batch_id;
    end if;
    if new.ledger_id is not null and new.status is distinct from old.status then
        update public.message_ledger set status = case new.status
                when 'sent' then 'sent' when 'failed' then 'failed' when 'cancelled' then 'cancelled' else 'queued' end
        where id = new.ledger_id and status <> 'suppressed';
    end if;
    return new;
end
$$;

-- ---------------------------------------------------------------------------
-- Who gets it
-- ---------------------------------------------------------------------------

create or replace function private.sms_need_sender()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.sms_can_send() then
        raise exception 'SMS is off, or you are not allowed to send SMS. An admin sets it in Settings → SMS.' using errcode = '42501';
    end if;
    return public.current_institution_id();
end
$$;

-- The gate without writing anything: null when an SMS may go, else blocked / opted_out / no_consent / freq_cap.
create or replace function private.sms_gate_peek(p_institution_id uuid, p_phone text)
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    pt uuid := private.contact_point(p_institution_id, 'phone', p_phone, false);
    g jsonb;
begin
    if pt is null then
        if public.is_fake_mobile(p_phone) or (select is_practice from public.institutions where id = p_institution_id) then
            return 'blocked';
        end if;
        if coalesce((private.setting(p_institution_id, 'messaging_policy') -> 'promo_requires_opt_in' ->> 'sms')::boolean, false) then
            return 'no_consent';
        end if;
        return null;
    end if;
    g := private.can_message(p_institution_id, pt, 'sms', 'promotional', now());
    return case when coalesce((g ->> 'allow')::boolean, false) then null else coalesce(g ->> 'reason', 'blocked') end;
end
$$;

-- The leads one send is about: the chosen ids, or the filter (search, stages, courses, mine) within the group.
-- Every row says whether the caller may see it, whether it is in the group, which number SMS uses, and
-- what the gate says.
create or replace function private.sms_lead_rows(p_institution_id uuid, p jsonb)
returns table (
    lead_id uuid, name text, phone text, alt_used boolean, raw_phone text, alt_phone text, visible boolean,
    in_group boolean, got_before boolean, created_at timestamptz, stopped text,
    course text, stage text, student_ref text, fee_due numeric, owner text, owner_phone text)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    grp text := coalesce(p ->> 'group', 'active');
    ids uuid[];
    lim integer := coalesce((private.sms_cfg(p_institution_id) ->> 'max_per_send')::int, 5000);
    q text := nullif(btrim(p ->> 'q'), '');
    stages uuid[];
    courses uuid[];
    mine boolean := coalesce((p ->> 'mine')::boolean, false);
    excl uuid[];
begin
    if grp not in ('active', 'not_now', 'admitted') then
        raise exception 'Choose Active, Not Now or Admitted.' using errcode = '22023';
    end if;
    if jsonb_typeof(p -> 'ids') = 'array' then
        ids := (select array_agg(distinct (e #>> '{}')::uuid) from jsonb_array_elements(p -> 'ids') e);
        if coalesce(cardinality(ids), 0) = 0 then
            return;
        end if;
    end if;
    if jsonb_typeof(p -> 'stage_ids') = 'array' then
        stages := (select array_agg((e #>> '{}')::uuid) from jsonb_array_elements(p -> 'stage_ids') e);
    end if;
    if jsonb_typeof(p -> 'course_ids') = 'array' then
        courses := (select array_agg((e #>> '{}')::uuid) from jsonb_array_elements(p -> 'course_ids') e);
    end if;
    if jsonb_typeof(p -> 'exclude') = 'array' then
        excl := (select array_agg((e #>> '{}')::uuid) from jsonb_array_elements(p -> 'exclude') e);
    end if;
    return query
    with base as (
        select l.*, st.kind as stage_kind, st.name as stage_name,
            public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) as vis,
            public.bd_mobile(l.phone) as m1, public.bd_mobile(l.alt_phone) as m2
        from public.leads l
        left join public.pipeline_stages st on st.id = l.stage_id
        where l.institution_id = p_institution_id and l.deleted_at is null and l.merged_into is null
          and (ids is null or l.id = any (ids))
          and (excl is null or not (l.id = any (excl)))
          and (ids is not null or (
                (q is null or l.name ilike '%' || q || '%' or l.phone like '%' || q || '%' or l.alt_phone like '%' || q || '%')
            and (stages is null or l.stage_id = any (stages))
            and (courses is null or l.course_ids && courses or l.admitted_course_id = any (courses))
            and (not mine or l.assigned_to = auth.uid())
            and case grp
                when 'admitted' then l.admitted_at is not null and l.cancelled_at is null
                when 'not_now' then st.kind = 'lost'
                else coalesce(st.kind, 'open') = 'open' and l.closed_at is null end))
        order by l.created_at desc
        limit lim + 1
    )
    select b.id, b.name, coalesce(b.m1, b.m2), b.m1 is null and b.m2 is not null, b.phone, b.alt_phone, b.vis,
        case grp
            when 'admitted' then b.admitted_at is not null and b.cancelled_at is null
            when 'not_now' then b.stage_kind = 'lost'
            else coalesce(b.stage_kind, 'open') = 'open' and b.closed_at is null end,
        exists (select 1 from public.sms_messages s where s.lead_id = b.id and s.status = 'sent'),
        b.created_at,
        case when coalesce(b.m1, b.m2) is null then null else private.sms_gate_peek(p_institution_id, coalesce(b.m1, b.m2)) end,
        c.name, b.stage_name, b.student_ref,
        case when b.admitted_at is not null then b.fee_due end,
        o.full_name, coalesce(o.phone, o.whatsapp_number)
    from base b
    left join public.courses c on c.id = coalesce(b.admitted_course_id, b.pipeline_course_id, b.course_ids[1])
    left join public.profiles o on o.id = b.assigned_to;
end
$$;

-- One message filled for one lead.
create or replace function private.sms_fill(p_message text, p_name text, p_course text, p_stage text,
    p_student text, p_fee numeric, p_owner text, p_owner_phone text)
returns text
language sql
immutable
set search_path = ''
as $$
    select btrim(replace(replace(replace(replace(replace(replace(replace(replace(p_message,
        '{first_name}', coalesce(split_part(btrim(p_name), ' ', 1), '')),
        '{name}', coalesce(btrim(p_name), '')),
        '{course}', coalesce(p_course, '')),
        '{stage}', coalesce(p_stage, '')),
        '{student_id}', coalesce(p_student, '')),
        '{fee_due}', coalesce(to_char(p_fee, 'FM999,999,990'), '')),
        '{owner_phone}', coalesce(p_owner_phone, '')),
        '{owner}', coalesce(p_owner, '')))
$$;

-- Counts for the SMS Center (§8.4 lead_sms_preview), the first names, and the first filled message.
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
            (select coalesce(sum(public.sms_parts(private.sms_fill(msg, name, course, stage, student_ref, fee_due, owner, owner_phone))), 0) from pick) end,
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

-- The leads that get no SMS for a number reason (§8.4), up to 200.
create or replace function public.lead_sms_bad_numbers(p jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    inst uuid := private.sms_need_sender();
begin
    return (select coalesce(jsonb_agg(jsonb_build_object('id', lead_id, 'name', name, 'phone', raw_phone, 'alt_phone', alt_phone,
            'why', coalesce(stopped, 'no_number')) order by name), '[]')
        from (select * from private.sms_lead_rows(inst, p) where visible and in_group and (phone is null or stopped is not null)
              limit 200) x);
end
$$;

-- Queue an SMS to leads (§8.4 lead_sms_send). One message per number (the newest lead wins).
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
            nullif(gate ->> 'not_before', '')::timestamptz);
        n := n + 1;
        parts := parts + public.sms_parts(body);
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

-- ---------------------------------------------------------------------------
-- History (§8.7)
-- ---------------------------------------------------------------------------

create or replace function private.sms_can_see_batch(p_batch uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((select b.institution_id = public.current_institution_id()
        and (public.has_permission('settings.manage') or (b.created_by = auth.uid() and public.sms_can_send()))
        from public.sms_batches b where b.id = p_batch), false)
$$;

create or replace function private.sms_batch_json(b public.sms_batches)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'id', b.id, 'audience', b.audience, 'group', b.group_key, 'name', b.name, 'filter_label', b.filter_label,
        'message', b.message, 'sender', b.sender_text, 'sender_kind', b.sender_kind, 'total', b.total, 'status', b.status,
        'scheduled_at', b.scheduled_at, 'created_at', b.created_at, 'done_at', b.done_at,
        'by', private.person_name(b.created_by),
        'sent', count(*) filter (where m.status = 'sent'),
        'failed', count(*) filter (where m.status = 'failed'),
        'waiting', count(*) filter (where m.status in ('queued', 'sending')),
        'cancelled', count(*) filter (where m.status = 'cancelled'),
        'parts_sent', coalesce(sum(m.parts) filter (where m.status = 'sent'), 0))
    from public.sms_messages m where m.batch_id = b.id
$$;

create or replace function public.sms_batches_list(p_limit integer default 100, p_before timestamptz default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    admin boolean := public.has_permission('settings.manage');
begin
    if not public.is_active_member() or not (admin or public.sms_can_send()) then
        raise exception 'SMS is off, or you are not allowed to send SMS.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(private.sms_batch_json(b) order by b.created_at desc), '[]')
        from (select * from public.sms_batches b
              where b.institution_id = inst and (admin or b.created_by = auth.uid())
                and (p_before is null or b.created_at < p_before)
              order by b.created_at desc limit least(greatest(coalesce(p_limit, 100), 1), 200)) b);
end
$$;

create or replace function public.sms_batch_detail(p_batch uuid, p_status text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    b public.sms_batches;
begin
    if not private.sms_can_see_batch(p_batch) then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    select * into b from public.sms_batches where id = p_batch;
    return private.sms_batch_json(b) || jsonb_build_object('rows', (
        select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'lead_id', m.lead_id, 'name', m.name, 'phone', m.phone,
                'status', m.status, 'parts', m.parts, 'error', m.error, 'at', coalesce(m.done_at, m.created_at),
                'not_before', m.not_before) order by m.id), '[]')
        from (select * from public.sms_messages m where m.batch_id = p_batch
              and (p_status is null
                   or (p_status = 'waiting' and m.status in ('queued', 'sending'))
                   or m.status = p_status)
              order by m.id limit 1000) m));
end
$$;

-- Stop the rest: what is still queued is cancelled.
create or replace function public.sms_batch_cancel(p_batch uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    n integer;
begin
    if not private.sms_can_see_batch(p_batch) or not public.institution_writable() then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    update public.sms_messages set status = 'cancelled', done_at = now(), error = 'Stopped.'
    where batch_id = p_batch and status = 'queued';
    get diagnostics n = row_count;
    update public.sms_batches b set status = case when exists (select 1 from public.sms_messages s where s.batch_id = b.id
            and s.status = 'sending') then 'sending' else 'cancelled' end, done_at = now()
    where b.id = p_batch and b.status = 'sending';
    perform private.audit(public.current_institution_id(), 'sms.batch_cancel', 'sms_batch', p_batch::text, null,
        jsonb_build_object('stopped', n));
    return n;
end
$$;

-- Send again: failed and stopped messages go back to the queue (the consent check runs again on sending).
create or replace function public.sms_batch_retry(p_batch uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    n integer;
begin
    if not private.sms_can_see_batch(p_batch) or not public.institution_writable() then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    if not public.sms_can_send() then
        raise exception 'SMS is off, or you are not allowed to send SMS.' using errcode = '42501';
    end if;
    update public.sms_messages set status = 'queued', request_id = null, http_status = null, response = null,
        error = null, done_at = null, not_before = null
    where batch_id = p_batch and status in ('failed', 'cancelled')
      and (ledger_id is null or not exists (select 1 from public.message_ledger g where g.id = ledger_id and g.status = 'suppressed'));
    get diagnostics n = row_count;
    if n > 0 then
        update public.sms_batches set status = 'sending', done_at = null, scheduled_at = null where id = p_batch;
    end if;
    perform private.audit(public.current_institution_id(), 'sms.batch_retry', 'sms_batch', p_batch::text, null,
        jsonb_build_object('queued', n));
    return n;
end
$$;

-- Who got it / who didn't, for the lead list (up to 1000).
create or replace function public.sms_batch_lead_ids(p_batch uuid, p_got boolean)
returns uuid[]
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not private.sms_can_see_batch(p_batch) then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    return (select coalesce(array_agg(lead_id), '{}') from (
        select distinct m.lead_id from public.sms_messages m
        where m.batch_id = p_batch and m.lead_id is not null and (m.status = 'sent') = p_got
        limit 1000) x);
end
$$;

-- The SMS one lead was sent (lead page).
create or replace function public.lead_sms_list(p_lead uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    l public.leads;
begin
    select * into l from public.leads where id = p_lead and institution_id = public.current_institution_id();
    if l.id is null or not public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at,
            l.merged_into, l.banked_at) then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    return (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'batch_id', m.batch_id, 'body', m.body, 'status', m.status,
            'sender', b.sender_text, 'at', coalesce(m.done_at, m.created_at), 'by', private.person_name(b.created_by))
            order by m.id desc), '[]')
        from public.sms_messages m join public.sms_batches b on b.id = m.batch_id
        where m.lead_id = p_lead);
end
$$;

revoke all on function private.sms_need_sender(), private.sms_gate_peek(uuid, text), private.sms_lead_rows(uuid, jsonb),
    private.sms_can_see_batch(uuid), private.sms_batch_json(public.sms_batches) from public, anon, authenticated;
revoke all on function public.lead_sms_preview(jsonb), public.lead_sms_bad_numbers(jsonb), public.lead_sms_send(jsonb),
    public.sms_batches_list(integer, timestamptz), public.sms_batch_detail(uuid, text), public.sms_batch_cancel(uuid),
    public.sms_batch_retry(uuid), public.sms_batch_lead_ids(uuid, boolean), public.lead_sms_list(uuid) from public, anon;
grant execute on function public.lead_sms_preview(jsonb), public.lead_sms_bad_numbers(jsonb), public.lead_sms_send(jsonb),
    public.sms_batches_list(integer, timestamptz), public.sms_batch_detail(uuid, text), public.sms_batch_cancel(uuid),
    public.sms_batch_retry(uuid), public.sms_batch_lead_ids(uuid, boolean), public.lead_sms_list(uuid) to authenticated;
