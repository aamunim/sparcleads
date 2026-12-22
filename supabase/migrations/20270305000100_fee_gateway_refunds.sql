-- D335: an applicant's online payment goes back the way it came (§3.18, §8.5.5; continues D318, D323 and D324), with the
-- institution's own bKash or SSLCommerz account. Nagad publishes no refund call, so its refunds stay by hand.

-- Sent to the gateway once. Without a clear answer it is "unknown" and a person looks; it is never sent again by itself.
-- lint: platform-table fee_gateway_refunds
create table private.fee_gateway_refunds (
    id uuid primary key default gen_random_uuid(),
    tenant_id uuid not null references public.institutions (id) on delete cascade,
    attempt_id uuid not null references public.payment_attempts (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    -- the receipt the money came in on; null when it never got one (paid twice, or another amount)
    payment_id uuid references public.fee_payments (id) on delete set null,
    refund_id uuid references public.fee_payments (id) on delete set null,
    amount numeric(12, 2) not null check (amount > 0),
    reason text not null,
    status text not null default 'queued' check (status in ('queued', 'working', 'done', 'failed', 'unknown')),
    note text,
    reference text,
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    started_at timestamptz
);
create unique index fee_gateway_refunds_one_open on private.fee_gateway_refunds (lead_id) where status in ('queued', 'working', 'unknown');
create index fee_gateway_refunds_attempt_idx on private.fee_gateway_refunds (attempt_id);
create index fee_gateway_refunds_refund_idx on private.fee_gateway_refunds (refund_id) where refund_id is not null;
alter table private.fee_gateway_refunds enable row level security;
revoke all on private.fee_gateway_refunds from public, anon, authenticated;

-- While money is on its way back nothing else is returned or voided for this lead.
create function private.fee_refund_free(p_lead uuid)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if exists (select 1 from private.fee_gateway_refunds where lead_id = p_lead and status in ('queued', 'working', 'unknown')) then
        raise exception 'A refund through the gateway is still open for this lead.' using errcode = '55000';
    end if;
end
$$;

-- What can still go back of one online payment, or null when it cannot go this way.
create function private.fee_refund_left(p_payment uuid)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
    select f.amount - coalesce((select sum(g.amount) from private.fee_gateway_refunds g where g.attempt_id = a.id and g.status = 'done'), 0)
    from public.fee_payments f
    join public.payment_links k on k.payment_id = f.id
    join public.payment_attempts a on a.link_id = k.id and a.txn = k.gateway_txn and a.live and a.status = 'succeeded'
    where f.id = p_payment and f.kind = 'payment' and f.voided_at is null and a.gateway in ('bkash', 'sslcommerz')
      and exists (select 1 from private.fee_gateway_keys x where x.tenant_id = a.institution_id and x.gateway = a.gateway)
$$;

create function private.fee_refund_check(p_institution_id uuid, p_lead uuid, p_payment uuid, p_amount numeric)
returns public.payment_attempts
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    a public.payment_attempts;
    v_left numeric := private.fee_refund_left(p_payment);
begin
    if v_left is null or not exists (select 1 from public.fee_payments f where f.id = p_payment and f.lead_id = p_lead
                                     and f.institution_id = p_institution_id) then
        raise exception 'This payment can''t be returned online. Give the money back by hand and record it.' using errcode = '55000';
    end if;
    if p_amount > v_left then
        raise exception 'At most ৳% of this payment can be returned online.', v_left using errcode = '22023';
    end if;
    select t.* into a from public.payment_attempts t join public.payment_links k on k.id = t.link_id and k.gateway_txn = t.txn
    where k.payment_id = p_payment and t.live and t.status = 'succeeded';
    return a;
end
$$;

create function private.fee_refund_send(a public.payment_attempts, p_lead uuid, p_payment uuid, p_amount numeric, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_id uuid;
begin
    insert into private.fee_gateway_refunds (tenant_id, attempt_id, lead_id, payment_id, amount, reason, created_by)
    values (a.institution_id, a.id, p_lead, p_payment, p_amount, p_reason, auth.uid()) returning id into v_id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (a.institution_id, p_lead, auth.uid(), 'refund_sent', jsonb_build_object('amount', p_amount,
        'method', private.gateway_label(jsonb_build_object('provider', a.gateway)), 'reason', p_reason));
    perform private.billing_worker_kick(true);
    return jsonb_build_object('id', v_id, 'status', 'sending');
end
$$;

-- Money that came in and has no receipt: the link was already paid, or the amount was another one.
create function private.fee_attempt_loose(p_attempt uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select a.live and a.status = 'succeeded' and a.txn is not null and a.gateway in ('bkash', 'sslcommerz')
       and (k.status = 'review' or k.gateway_txn is distinct from a.txn)
       and exists (select 1 from private.fee_gateway_keys x where x.tenant_id = a.institution_id and x.gateway = a.gateway)
       and not exists (select 1 from private.fee_gateway_refunds g where g.attempt_id = a.id and g.status <> 'failed')
    from public.payment_attempts a join public.payment_links k on k.id = a.link_id where a.id = p_attempt
$$;

create function private.fee_refund_json(g private.fee_gateway_refunds)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', g.id, 'amount', g.amount, 'status', g.status, 'note', g.note, 'at', g.created_at,
        'gateway', (select private.gateway_label(jsonb_build_object('provider', a.gateway)) from public.payment_attempts a where a.id = g.attempt_id))
$$;

create function private.fee_refund_of(p_attempt uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select private.fee_refund_json(g) from private.fee_gateway_refunds g where g.attempt_id = p_attempt order by g.created_at desc limit 1
$$;

-- Settings → Online payment: give back money that never got a receipt.
create function public.fee_attempt_refund(p_attempt uuid, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.fee_gateway_admin();
    a public.payment_attempts;
    k public.payment_links;
    v_reason text := nullif(left(btrim(coalesce(p_reason, '')), 300), '');
begin
    if not public.can_void_payment() then
        raise exception 'You can''t give refunds.' using errcode = '42501';
    end if;
    select * into a from public.payment_attempts where id = p_attempt and institution_id = inst for update;
    if a.id is null or not private.fee_attempt_loose(a.id) then
        raise exception 'This payment can''t be returned online. Give the money back by hand and record it.' using errcode = '55000';
    end if;
    if v_reason is null then
        raise exception 'Please write why.' using errcode = '22023';
    end if;
    select * into k from public.payment_links where id = a.link_id;
    perform private.fee_refund_free(k.lead_id);
    return private.fee_refund_send(a, k.lead_id, null, case when k.gateway_txn = a.txn then coalesce(k.paid_amount, a.amount) else a.amount end, v_reason);
end
$$;

-- The end of a refund: when the money went back it gets its own receipt, unless it never had one.
create function private.fee_refund_close(p_id uuid, p_status text, p_reference text, p_note text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    g private.fee_gateway_refunds;
    pay public.fee_payments;
    v_label text;
    v_no text;
    v_id uuid;
    v_name text;
begin
    select * into g from private.fee_gateway_refunds where id = p_id for update;
    if g.id is null or g.status not in ('working', 'unknown') or p_status not in ('done', 'failed', 'unknown') then
        raise exception 'This refund is not open.' using errcode = '22023';
    end if;
    select private.gateway_label(jsonb_build_object('provider', a.gateway)) into v_label from public.payment_attempts a where a.id = g.attempt_id;
    select name into v_name from public.leads where id = g.lead_id;
    if p_status = 'done' and g.payment_id is not null then
        select * into pay from public.fee_payments where id = g.payment_id;
        v_no := private.next_receipt(g.tenant_id, 'refund', now());
        insert into public.fee_payments (institution_id, lead_id, course_id, kind, receipt_no, amount, method, txn_id, note, received_by)
        values (g.tenant_id, g.lead_id, pay.course_id, 'refund', v_no, g.amount, left(v_label, 30), left(p_reference, 60), g.reason, g.created_by)
        returning id into v_id;
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (g.tenant_id, g.lead_id, g.created_by, 'payment_refunded', jsonb_build_object('payment_id', v_id, 'receipt_no', v_no,
            'amount', g.amount, 'method', v_label, 'reason', g.reason));
        perform private.refresh_lead_fee(g.lead_id);
    end if;
    update private.fee_gateway_refunds set status = p_status, reference = left(p_reference, 100), note = left(p_note, 300), refund_id = v_id
    where id = g.id;
    perform private.notify_i18n(g.tenant_id, g.created_by, 'payment_link', case p_status
        when 'done' then jsonb_build_object(
            'en', jsonb_build_object('title', '↩ Money returned: ' || v_name, 'body', '৳' || g.amount || ' · ' || v_label || coalesce(' · receipt ' || v_no, '')),
            'bn', jsonb_build_object('title', '↩ টাকা ফেরত গেছে: ' || v_name, 'body', '৳' || g.amount || ' · ' || v_label || coalesce(' · রসিদ ' || v_no, '')))
        when 'failed' then jsonb_build_object(
            'en', jsonb_build_object('title', '⚠ Money not returned: ' || v_name, 'body', v_label || ' said no: ' || coalesce(p_note, '—')),
            'bn', jsonb_build_object('title', '⚠ টাকা ফেরত যায়নি: ' || v_name, 'body', v_label || ' ফেরত দেয়নি: ' || coalesce(p_note, '—')))
        else jsonb_build_object(
            'en', jsonb_build_object('title', '⚠ Check a refund: ' || v_name, 'body', 'No clear answer from ' || v_label || '. Look in its merchant panel, then say on the lead whether ৳' || g.amount || ' went.'),
            'bn', jsonb_build_object('title', '⚠ ফেরতটি যাচাই করুন: ' || v_name, 'body', v_label || ' পরিষ্কার উত্তর দেয়নি। তাদের মার্চেন্ট প্যানেলে দেখে লিডের পাতায় জানান ৳' || g.amount || ' গেছে কি না।'))
        end, jsonb_build_object('lead_id', g.lead_id), 'fee-refund:' || g.id || ':' || p_status, p_status <> 'done');
    return v_no;
end
$$;

-- The gateway did not answer clearly: staff looked in its panel and say what happened.
create function public.fee_refund_resolve(p_id uuid, p_went boolean, p_reference text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    g private.fee_gateway_refunds;
begin
    if not public.can_void_payment() then
        raise exception 'You can''t give refunds.' using errcode = '42501';
    end if;
    select * into g from private.fee_gateway_refunds where id = p_id and tenant_id = public.current_institution_id();
    if g.id is null or g.status <> 'unknown' or p_went is null then
        raise exception 'This refund is not waiting for a check.' using errcode = '22023';
    end if;
    perform private.fee_lead(g.lead_id);
    perform private.fee_refund_close(g.id, case when p_went then 'done' else 'failed' end, nullif(btrim(coalesce(p_reference, '')), ''),
        'Checked by ' || coalesce(private.person_name(auth.uid()), '—'));
end
$$;

-- The lead page: online payments that can go back, and the last refund that was sent this way.
create function public.fee_refund_info(p_lead_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.fee_lead(p_lead_id);
begin
    if not public.can_void_payment() then
        return '{"online": [], "last": null}';
    end if;
    return jsonb_build_object(
        'online', (select coalesce(jsonb_agg(jsonb_build_object('payment_id', f.id, 'receipt_no', f.receipt_no, 'left', x.v,
                'gateway', private.gateway_label(jsonb_build_object('provider', k.gateway))) order by f.paid_at desc), '[]')
            from public.fee_payments f join public.payment_links k on k.payment_id = f.id
            cross join lateral (select private.fee_refund_left(f.id) as v) x where f.lead_id = l.id and x.v > 0),
        'last', (select private.fee_refund_json(g) from private.fee_gateway_refunds g where g.lead_id = l.id
            order by g.status in ('queued', 'working', 'unknown') desc, g.created_at desc limit 1));
end
$$;

-- For the billing-worker function, each handed out once. Apart from gateway_refund_claim, so that an older worker, which
-- would use the platform's keys, never sees these.
create function public.fee_refund_claim(p_limit integer default 5)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    x record;
    out_ jsonb;
begin
    for x in select id from private.fee_gateway_refunds where status = 'working' and started_at < now() - interval '10 minutes' loop
        perform private.fee_refund_close(x.id, 'unknown', null, 'The refund was sent, but no answer came.');
    end loop;
    with c as (
        update private.fee_gateway_refunds set status = 'working', started_at = now()
        where id in (select id from private.fee_gateway_refunds where status = 'queued' order by created_at
                     limit least(greatest(coalesce(p_limit, 5), 1), 20) for update skip locked)
        returning *)
    select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'gateway', a.gateway, 'payment_id', substr(a.ref, length(a.gateway) + 2),
        'txn', a.txn, 'amount', c.amount, 'reason', c.reason, 'number', private.fee_pay_number(a.link_id), 'live', a.live, 'keys', k.keys)), '[]')
    into out_
    from c join public.payment_attempts a on a.id = c.attempt_id
    left join private.fee_gateway_keys k on k.tenant_id = a.institution_id and k.gateway = a.gateway;
    return out_;
end
$$;

create function public.fee_refund_done(p_id uuid, p_status text, p_reference text default null, p_note text default null)
returns void
language sql
security definer
set search_path = ''
as $$
    select private.fee_refund_close(p_id, p_status, p_reference, p_note)
$$;

create or replace function public.record_refund(p_lead_id uuid, p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    v_amount numeric := (p ->> 'amount')::numeric;
    v_method text := nullif(btrim(coalesce(p ->> 'method', '')), '');
    v_reason text := nullif(left(btrim(coalesce(p ->> 'reason', '')), 300), '');
    v_txn text := nullif(left(btrim(coalesce(p ->> 'txn_id', '')), 60), '');
    v_paid numeric;
    v_course uuid;
    v_no text;
    v_id uuid;
    v_flow public.approval_flows;
    -- the payment whose money goes back the way it came (D335)
    v_online uuid := nullif(p ->> 'online_payment', '')::uuid;
    v_att public.payment_attempts;
begin
    if not public.can_void_payment() and not private.approval_replaying() then
        raise exception 'You can''t give refunds.' using errcode = '42501';
    end if;
    l := private.fee_lead(p_lead_id);
    if private.stage_kind(l.stage_id) = 'won' then
        raise exception 'The student is still admitted. Cancel the admission first, or void a wrong payment.' using errcode = '55000';
    end if;
    perform private.fee_refund_free(l.id);
    v_paid := private.lead_paid(l.id);
    if v_paid <= 0 then
        raise exception 'Nothing left to return.' using errcode = '55000';
    end if;
    if v_amount is null or v_amount <= 0 then
        raise exception 'Please type the amount.' using errcode = '22023';
    end if;
    if v_amount > v_paid then
        raise exception 'That is more than was paid (৳%).', v_paid using errcode = '22023';
    end if;
    if v_online is not null then
        v_att := private.fee_refund_check(inst, l.id, v_online, v_amount);
        v_method := private.gateway_label(jsonb_build_object('provider', v_att.gateway));
    end if;
    if v_method is null then
        raise exception 'Please choose how it was returned.' using errcode = '22023';
    end if;
    if v_reason is null then
        raise exception 'Please write why.' using errcode = '22023';
    end if;
    v_flow := private.approval_flow_for(inst, 'refund', v_amount, null);
    if v_flow.id is not null then
        return private.approval_open(v_flow, 'refund', null, l.id, p, 'Refund ৳' || v_amount || ' · ' || l.name, v_amount, null);
    end if;
    if v_online is not null then
        return private.fee_refund_send(v_att, l.id, v_online, v_amount, v_reason);
    end if;
    select p2.course_id into v_course from public.fee_payments p2
    where p2.lead_id = l.id and p2.kind = 'payment' and p2.voided_at is null order by p2.paid_at desc limit 1;
    v_no := private.next_receipt(inst, 'refund', now());
    insert into public.fee_payments (institution_id, lead_id, course_id, kind, receipt_no, amount, method, txn_id, note, received_by)
    values (inst, l.id, v_course, 'refund', v_no, v_amount, v_method, v_txn, v_reason, auth.uid())
    returning id into v_id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'payment_refunded', jsonb_build_object('payment_id', v_id, 'receipt_no', v_no,
        'amount', v_amount, 'method', v_method, 'reason', v_reason));
    perform private.refresh_lead_fee(l.id);
    return jsonb_build_object('id', v_id, 'receipt_no', v_no, 'paid', v_paid - v_amount);
end
$$;

create or replace function public.void_payment(p_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    pay public.fee_payments;
    v_reason text := nullif(left(btrim(coalesce(p_reason, '')), 300), '');
begin
    if not public.can_void_payment() then
        raise exception 'You can''t void payments.' using errcode = '42501';
    end if;
    select * into pay from public.fee_payments where id = p_id and institution_id = inst;
    if pay.id is null then
        raise exception 'Payment not found.' using errcode = 'P0002';
    end if;
    perform private.fee_lead(pay.lead_id);
    select * into pay from public.fee_payments where id = p_id for update;
    if pay.voided_at is not null then
        raise exception 'This payment is already void.' using errcode = '55000';
    end if;
    perform private.fee_refund_free(pay.lead_id);
    if exists (select 1 from private.fee_gateway_refunds g where g.refund_id = pay.id) then
        raise exception 'This money went back through the gateway, so the refund stays.' using errcode = '55000';
    end if;
    if v_reason is null then
        raise exception 'Please write why.' using errcode = '22023';
    end if;
    if pay.kind = 'payment' and private.lead_paid(pay.lead_id) - pay.amount < 0 then
        raise exception 'Part of this money was already returned. Void the refund first.' using errcode = '55000';
    end if;
    update public.fee_payments set voided_at = now(), voided_by = auth.uid(), void_reason = v_reason where id = pay.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, pay.lead_id, auth.uid(), 'payment_voided', jsonb_build_object('payment_id', pay.id,
        'receipt_no', pay.receipt_no, 'amount', pay.amount, 'reason', v_reason));
    perform private.refresh_lead_fee(pay.lead_id);
end
$$;

create or replace function private.billing_worker_kick(p_force boolean default false)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    url text;
    secret text;
begin
    if not p_force and not exists (select 1 from private.gateway_refunds where status in ('queued', 'working'))
        and not exists (select 1 from private.fee_gateway_refunds where status in ('queued', 'working'))
        and not exists (select 1 from private.gateway_pending()) then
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
                 headers := jsonb_build_object(''content-type'', ''application/json'', ''x-worker-secret'', $2),
                 timeout_milliseconds := 5000)'
        using rtrim(url, '/') || '/functions/v1/billing-worker', secret;
    return 'kicked';
end
$$;

create or replace function public.fee_gateway_get()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.fee_gateway_admin();
    g jsonb := private.gateway_cfg(inst);
begin
    return jsonb_build_object(
        'provider', g ->> 'provider', 'label', g ->> 'label', 'live', coalesce((g ->> 'live')::boolean, false),
        'link_hours', coalesce((g ->> 'link_hours')::int, 72), 'ready', private.fee_gateway_ready(inst),
        'can_edit', public.can_write(), 'module_on', private.module_enabled(inst, 'online_payment'),
        'gateways', (select jsonb_agg(jsonb_build_object('key', p, 'name', private.gateway_label(jsonb_build_object('provider', p)),
                'fields', to_jsonb(private.gateway_keys(p)),
                'hint', (select x.hint from private.fee_gateway_keys x where x.tenant_id = inst and x.gateway = p)) order by o)
            from unnest(array['bkash', 'nagad', 'sslcommerz']) with ordinality u(p, o) where private.gateway_keys(p) is not null),
        'recent', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'loose', private.fee_attempt_loose(a.id),
                'refund', private.fee_refund_of(a.id), 'at', a.created_at, 'lead_id', a.lead_id, 'lead', a.lead, 'amount', a.amount,
                'status', a.status, 'reason', a.reason, 'live', a.live) order by a.created_at desc)
            from (select x.*, l.id as lead_id, l.name as lead from public.payment_attempts x join public.payment_links k on k.id = x.link_id
                  join public.leads l on l.id = k.lead_id where x.institution_id = inst order by x.created_at desc limit 20) a), '[]'));
end
$$;

revoke all on function private.fee_refund_free(uuid), private.fee_refund_left(uuid), private.fee_refund_check(uuid, uuid, uuid, numeric),
    private.fee_refund_send(public.payment_attempts, uuid, uuid, numeric, text), private.fee_attempt_loose(uuid),
    private.fee_refund_json(private.fee_gateway_refunds), private.fee_refund_of(uuid), private.fee_refund_close(uuid, text, text, text)
    from public, anon, authenticated;
revoke all on function public.fee_attempt_refund(uuid, text), public.fee_refund_resolve(uuid, boolean, text), public.fee_refund_info(uuid)
    from public, anon;
grant execute on function public.fee_attempt_refund(uuid, text), public.fee_refund_resolve(uuid, boolean, text), public.fee_refund_info(uuid)
    to authenticated;
revoke all on function public.fee_refund_claim(integer), public.fee_refund_done(uuid, text, text, text) from public, anon, authenticated;
grant execute on function public.fee_refund_claim(integer), public.fee_refund_done(uuid, text, text, text) to service_role;
