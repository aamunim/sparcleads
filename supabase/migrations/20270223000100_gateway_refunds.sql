-- D324: refunds through the gateway, and asking the gateway again about payments whose payer never came back (§8.5.5, §8.5.8).

-- A refund is sent to the gateway once. When its answer is not clear the status is "unknown" and a person looks; it is never sent again by itself.
-- lint: platform-table gateway_refunds
create table private.gateway_refunds (
    id uuid primary key default gen_random_uuid(),
    tenant_id uuid not null references public.institutions (id) on delete cascade,
    payment_id uuid not null references public.billing_payments (id) on delete cascade,
    amount numeric(12, 2) not null check (amount > 0),
    reason text not null,
    status text not null default 'queued' check (status in ('queued', 'working', 'done', 'failed', 'unknown')),
    note text,
    reference text,
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    started_at timestamptz
);
create unique index gateway_refunds_one_open on private.gateway_refunds (payment_id) where status in ('queued', 'working', 'unknown');
alter table private.gateway_refunds enable row level security;
revoke all on private.gateway_refunds from public, anon, authenticated;

-- How often we asked about a pending payment.
-- lint: platform-table gateway_asks
create table private.gateway_asks (
    ref text primary key,
    asked integer not null default 0,
    last_at timestamptz not null default now()
);
alter table private.gateway_asks enable row level security;
revoke all on private.gateway_asks from public, anon, authenticated;

-- Pending payments to ask about: after 10 minutes, then after 40 minutes, 3 hours, 11 hours and 2 days more.
create or replace function private.gateway_pending()
returns table (scope text, ref text, gateway text)
language sql
stable
security definer
set search_path = ''
as $$
    select x.scope, x.ref, x.gateway from (
        select 'bill' as scope, p.gateway_ref as ref, p.gateway, p.created_at from public.billing_payments p
        where p.status = 'pending' and p.gateway in ('bkash', 'nagad', 'sslcommerz') and p.gateway_ref like p.gateway || ':%'
        union all
        select 'fee', a.ref, a.gateway, a.created_at from public.payment_attempts a where a.status = 'pending') x
    left join private.gateway_asks k on k.ref = x.ref
    where x.created_at < now() - interval '10 minutes' and x.created_at > now() - interval '4 days'
      and coalesce(k.asked, 0) < 5 and (k.ref is null or k.last_at < now() - make_interval(mins => 10 * (4 ^ k.asked)::int))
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

do $$
begin
    if to_regnamespace('cron') is not null then
        perform cron.schedule('billing-worker', '*/10 * * * *', 'select private.billing_worker_kick()');
    end if;
end
$$;

-- Console → Billing → Refund through the gateway.
create or replace function public.platform_gateway_refund(p_payment uuid, p_amount numeric, p_reason text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    p public.billing_payments;
    refunded numeric;
    rid uuid;
begin
    if not public.has_platform_permission('platform.billing') then
        raise exception 'You don''t have permission to refund.' using errcode = '42501';
    end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then
        raise exception 'Write a reason.' using errcode = '22023';
    end if;
    select * into p from public.billing_payments where id = p_payment for update;
    if p.id is null or p.status <> 'succeeded' then
        raise exception 'Only a received payment can be refunded.' using errcode = '22023';
    end if;
    if p.gateway not in ('bkash', 'sslcommerz') or p.gateway_txn is null then
        raise exception 'This payment can''t be refunded through its gateway. Pay it back by hand and record it.' using errcode = '22023';
    end if;
    if exists (select 1 from private.gateway_refunds where payment_id = p.id and status in ('queued', 'working', 'unknown')) then
        raise exception 'A refund through the gateway is still open for this payment.' using errcode = '22023';
    end if;
    select coalesce(sum(amount), 0) into refunded from public.credit_notes where payment_id = p.id and kind = 'refund';
    if coalesce(p_amount, 0) <= 0 or p_amount > p.amount - refunded then
        raise exception 'At most ৳% can be refunded.', p.amount - refunded using errcode = '22023';
    end if;
    insert into private.gateway_refunds (tenant_id, payment_id, amount, reason, created_by)
    values (p.institution_id, p.id, p_amount, left(btrim(p_reason), 300), auth.uid()) returning id into rid;
    perform private.platform_audit_write('billing.gateway_refund', p.institution_id, left(btrim(p_reason), 300), null,
        jsonb_build_object('payment', p.id, 'amount', p_amount, 'gateway', p.gateway));
    perform private.billing_worker_kick(true);
    return rid;
end
$$;

-- The end of a refund: a credit note when the money went back.
create or replace function private.gateway_refund_close(p_id uuid, p_status text, p_reference text, p_note text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    g private.gateway_refunds;
    p public.billing_payments;
    cn text;
begin
    select * into g from private.gateway_refunds where id = p_id for update;
    if g.id is null or g.status not in ('working', 'unknown') or p_status not in ('done', 'failed', 'unknown') then
        raise exception 'This refund is not open.' using errcode = '22023';
    end if;
    update private.gateway_refunds set status = p_status, reference = left(p_reference, 100), note = left(p_note, 300) where id = g.id;
    if p_status <> 'done' then
        return null;
    end if;
    select * into p from public.billing_payments where id = g.payment_id for update;
    insert into public.credit_notes (institution_id, number, invoice_id, payment_id, kind, amount, reason, via, reference, created_by)
    values (p.institution_id, private.credit_note_number(), p.invoice_id, p.id, 'refund', g.amount, g.reason, 'gateway', left(p_reference, 100), g.created_by)
    returning number into cn;
    if (select sum(amount) from public.credit_notes where payment_id = p.id and kind = 'refund') >= p.amount then
        update public.billing_payments set status = 'refunded' where id = p.id;
    end if;
    return cn;
end
$$;

-- "The gateway did not answer clearly": staff looked in the gateway's own panel and say what happened.
create or replace function public.platform_gateway_refund_resolve(p_id uuid, p_went boolean, p_reference text, p_reason text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    cn text;
begin
    if not public.has_platform_permission('platform.billing') then
        raise exception 'You don''t have permission to refund.' using errcode = '42501';
    end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then
        raise exception 'Write a reason.' using errcode = '22023';
    end if;
    if not exists (select 1 from private.gateway_refunds where id = p_id and status = 'unknown') then
        raise exception 'This refund is not waiting for a check.' using errcode = '22023';
    end if;
    cn := private.gateway_refund_close(p_id, case when p_went then 'done' else 'failed' end, nullif(btrim(p_reference), ''), btrim(p_reason));
    perform private.platform_audit_write('billing.gateway_refund_checked', (select tenant_id from private.gateway_refunds where id = p_id),
        left(btrim(p_reason), 300), null, jsonb_build_object('refund', p_id, 'went', p_went, 'credit_note', cn));
    return cn;
end
$$;

-- For the billing-worker function: refunds to send, each handed out once.
create or replace function public.gateway_refund_claim(p_limit integer default 5)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    out_ jsonb;
begin
    -- handed out and never answered: it may have gone
    update private.gateway_refunds set status = 'unknown', note = 'The refund was sent, but no answer came. Look in the gateway''s panel.'
    where status = 'working' and started_at < now() - interval '10 minutes';
    with c as (
        update private.gateway_refunds set status = 'working', started_at = now()
        where id in (select id from private.gateway_refunds where status = 'queued' order by created_at
                     limit least(greatest(coalesce(p_limit, 5), 1), 20) for update skip locked)
        returning *)
    select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'gateway', p.gateway, 'payment_id', substr(p.gateway_ref, length(p.gateway) + 2),
        'txn', p.gateway_txn, 'amount', c.amount, 'reason', c.reason, 'number', i.number)), '[]') into out_
    from c join public.billing_payments p on p.id = c.payment_id join public.invoices i on i.id = p.invoice_id;
    return out_;
end
$$;

create or replace function public.gateway_refund_done(p_id uuid, p_status text, p_reference text default null, p_note text default null)
returns void
language sql
security definer
set search_path = ''
as $$
    select private.gateway_refund_close(p_id, p_status, p_reference, p_note)
$$;

create or replace function public.gateway_pending_claim(p_limit integer default 10)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    r record;
    out_ jsonb := '[]';
begin
    for r in select * from private.gateway_pending() limit least(greatest(coalesce(p_limit, 10), 1), 50) loop
        insert into private.gateway_asks (ref, asked) values (r.ref, 1)
        on conflict (ref) do update set asked = private.gateway_asks.asked + 1, last_at = now();
        out_ := out_ || jsonb_build_array(jsonb_build_object('scope', r.scope, 'ref', r.ref, 'gateway', r.gateway));
    end loop;
    delete from private.gateway_asks where last_at < now() - interval '30 days';
    return out_;
end
$$;

create or replace function public.platform_payment_refund(p_payment uuid, p_amount numeric, p_reason text, p_reference text default null)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    p public.billing_payments;
    refunded numeric;
    cn text;
begin
    if not public.has_platform_permission('platform.billing') then
        raise exception 'You don''t have permission to refund.' using errcode = '42501';
    end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then
        raise exception 'Write a reason.' using errcode = '22023';
    end if;
    select * into p from public.billing_payments where id = p_payment for update;
    if p.id is null or p.status not in ('succeeded', 'refunded') then
        raise exception 'Only a received payment can be refunded.' using errcode = '22023';
    end if;
    if exists (select 1 from private.gateway_refunds g where g.payment_id = p.id and g.status in ('queued', 'working', 'unknown')) then
        raise exception 'A refund through the gateway is still open for this payment.' using errcode = '22023';
    end if;
    select coalesce(sum(amount), 0) into refunded from public.credit_notes where payment_id = p.id and kind = 'refund';
    if coalesce(p_amount, 0) <= 0 or p_amount > p.amount - refunded then
        raise exception 'At most ৳% can be refunded.', p.amount - refunded using errcode = '22023';
    end if;
    insert into public.credit_notes (institution_id, number, invoice_id, payment_id, kind, amount, reason, via, reference, created_by)
    values (p.institution_id, private.credit_note_number(), p.invoice_id, p.id, 'refund', p_amount, left(btrim(p_reason), 300),
            'manual', left(nullif(btrim(p_reference), ''), 100), auth.uid())
    returning number into cn;
    if refunded + p_amount >= p.amount then
        update public.billing_payments set status = 'refunded' where id = p.id;
    end if;
    perform private.platform_audit_write('billing.refund', p.institution_id, btrim(p_reason), null,
        jsonb_build_object('payment', p.id, 'credit_note', cn, 'amount', p_amount, 'reference', p_reference));
    return cn;
end
$$;

create or replace function public.platform_invoices(p_status text default null, p_institution uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.billing') then
        raise exception 'You don''t have permission to see billing.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(private.invoice_json(i) || jsonb_build_object('institution_id', i.institution_id,
                'institution', (select name from public.institutions where id = i.institution_id),
                'page_path', '/billing/' || i.pay_token,
                'slips', i.slips,
                'payments', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'method', p.method, 'amount', p.amount, 'status', p.status,
                    'reference', p.gateway_ref, 'duplicate', p.duplicate,
                    'refunded', (select coalesce(sum(c.amount), 0) from public.credit_notes c where c.payment_id = p.id),
                    'can_gateway', p.gateway in ('bkash', 'sslcommerz') and p.gateway_txn is not null,
                    'gateway_refund', (select jsonb_build_object('id', g.id, 'amount', g.amount, 'status', g.status, 'note', g.note)
                        from private.gateway_refunds g where g.payment_id = p.id order by g.status in ('queued', 'working', 'unknown') desc, g.created_at desc limit 1))
                    order by p.created_at), '[]') from public.billing_payments p where p.invoice_id = i.id))
                order by i.created_at desc), '[]')
            from (select * from public.invoices where (p_status is null or status = p_status)
                    and (p_institution is null or institution_id = p_institution) order by created_at desc limit 200) i);
end
$$;

revoke execute on function private.gateway_pending(), private.billing_worker_kick(boolean), private.gateway_refund_close(uuid, text, text, text)
    from public, anon, authenticated;
revoke execute on function public.platform_gateway_refund(uuid, numeric, text), public.platform_gateway_refund_resolve(uuid, boolean, text, text)
    from public, anon;
grant execute on function public.platform_gateway_refund(uuid, numeric, text), public.platform_gateway_refund_resolve(uuid, boolean, text, text)
    to authenticated;
revoke execute on function public.gateway_refund_claim(integer), public.gateway_refund_done(uuid, text, text, text), public.gateway_pending_claim(integer)
    from public, anon, authenticated;
grant execute on function public.gateway_refund_claim(integer), public.gateway_refund_done(uuid, text, text, text), public.gateway_pending_claim(integer)
    to service_role;
