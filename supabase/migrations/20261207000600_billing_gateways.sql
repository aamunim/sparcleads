-- 8-L: online payment for the platform's own invoices through gateway adapters (spec §8.5.8, D221).
-- The Edge Functions billing-pay and billing-webhook/<gateway> call these as the service role only:
-- begin (the invoice is open and the gateway turned on), started (a pending payment with the
-- gateway's payment id as `<gateway>:<id>`), lookup (the callback finds it), finish (settle it through
-- billing_payment_settle, idempotent by gateway_ref) and note (an error worth keeping).
-- No gateway credentials are stored in the database; they are function secrets.

alter table public.billing_payments add column gateway_txn text check (length(gateway_txn) <= 100);

-- lint: platform-table billing_gateway_events
create table public.billing_gateway_events (
    id bigint generated always as identity primary key,
    gateway text not null,
    ref text not null,
    kind text not null check (kind in ('start', 'finish', 'error')),
    detail jsonb not null default '{}',
    created_at timestamptz not null default now()
);
create index billing_gateway_events_ref_idx on public.billing_gateway_events (ref, created_at);
alter table public.billing_gateway_events enable row level security;
revoke all on public.billing_gateway_events from public, anon, authenticated;

create or replace function private.gateway_method(p_gateway text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case p_gateway when 'bkash' then 'bkash' when 'nagad' then 'nagad' else 'card' end
$$;

create or replace function public.billing_gateway_begin(p_token text, p_gateway text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    i public.invoices;
begin
    select * into i from public.invoices where pay_token = p_token and status = 'open';
    if i.id is null then
        raise exception 'Unknown invoice.' using errcode = 'P0002';
    end if;
    if not coalesce(private.billing_cfg() -> 'gateways', '[]') ? lower(p_gateway) then
        raise exception 'This payment method is turned off.' using errcode = '22023';
    end if;
    if i.total <= 0 then
        raise exception 'Nothing to pay.' using errcode = '22023';
    end if;
    if (select count(*) from public.billing_payments p where p.invoice_id = i.id and p.created_at > now() - interval '1 hour') >= 10 then
        raise exception 'Too many tries for this invoice. Wait an hour or pay by bank transfer.' using errcode = '54000';
    end if;
    return jsonb_build_object('number', i.number, 'total', i.total);
end
$$;

create or replace function public.billing_gateway_started(p_token text, p_gateway text, p_ref text, p_amount numeric)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
begin
    if p_ref is null or split_part(p_ref, ':', 1) <> lower(p_gateway) then
        raise exception 'Bad reference.' using errcode = '22023';
    end if;
    insert into public.billing_gateway_events (gateway, ref, kind, detail)
    values (lower(p_gateway), p_ref, 'start', jsonb_build_object('amount', p_amount));
    return public.billing_payment_settle(p_token, private.gateway_method(lower(p_gateway)), lower(p_gateway), p_ref, 'pending', p_amount, null);
end
$$;

create or replace function public.billing_gateway_lookup(p_ref text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('token', i.pay_token, 'number', i.number, 'total', i.total, 'invoice_status', i.status,
        'payment_status', p.status)
    from public.billing_payments p join public.invoices i on i.id = p.invoice_id
    where p.gateway_ref = p_ref
$$;

create or replace function public.billing_gateway_finish(p_ref text, p_status text, p_amount numeric, p_txn text, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    p public.billing_payments;
    tok text;
    res jsonb;
begin
    select * into p from public.billing_payments where gateway_ref = p_ref;
    if p.id is null then
        raise exception 'Unknown payment.' using errcode = 'P0002';
    end if;
    select pay_token into tok from public.invoices where id = p.invoice_id;
    insert into public.billing_gateway_events (gateway, ref, kind, detail)
    values (p.gateway, p_ref, 'finish', jsonb_strip_nulls(jsonb_build_object('status', p_status, 'amount', p_amount, 'txn', p_txn,
        'reason', left(p_reason, 300))));
    if p.status = 'succeeded' then
        return jsonb_build_object('payment', p.id, 'status', p.status, 'again', true);
    end if;
    if p_txn is not null then
        update public.billing_payments set gateway_txn = left(p_txn, 100) where id = p.id;
    end if;
    res := public.billing_payment_settle(tok, p.method, p.gateway, p_ref, p_status, coalesce(p_amount, p.amount), p_reason);
    if p_status = 'pending' and p_reason is not null then
        perform private.platform_audit_write('billing.gateway_check', p.institution_id, left(p_reason, 300), null,
            jsonb_build_object('ref', p_ref, 'txn', p_txn, 'amount', p_amount));
    end if;
    return res;
end
$$;

create or replace function public.billing_gateway_note(p_ref text, p_kind text, p_detail jsonb)
returns void
language sql
security definer
set search_path = ''
as $$
    insert into public.billing_gateway_events (gateway, ref, kind, detail)
    select split_part(p_ref, ':', 1), p_ref, case when p_kind in ('start', 'finish') then p_kind else 'error' end,
        coalesce(p_detail, '{}')
    where length(p_ref) <= 120
$$;

-- The console's billing page shows the gateway's transaction id next to the payment.
create or replace function public.platform_gateway_events(p_ref text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.billing') then
        raise exception 'You don''t have permission.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(jsonb_build_object('kind', e.kind, 'detail', e.detail, 'at', e.created_at) order by e.created_at), '[]')
            from public.billing_gateway_events e where e.ref = p_ref);
end
$$;

revoke all on function private.gateway_method(text) from public, anon, authenticated;
revoke all on function public.billing_gateway_begin(text, text), public.billing_gateway_started(text, text, text, numeric),
    public.billing_gateway_lookup(text), public.billing_gateway_finish(text, text, numeric, text, text),
    public.billing_gateway_note(text, text, jsonb), public.platform_gateway_events(text) from public, anon, authenticated;
grant execute on function public.billing_gateway_begin(text, text), public.billing_gateway_started(text, text, text, numeric),
    public.billing_gateway_lookup(text), public.billing_gateway_finish(text, text, numeric, text, text),
    public.billing_gateway_note(text, text, jsonb) to service_role;
grant execute on function public.platform_gateway_events(text) to authenticated;
