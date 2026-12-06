-- 8-H: billing adjustments (§8.5.9): coupon redemptions with a per-institution limit, a one-off discount on an open
-- invoice, write-offs and refunds as credit notes, deposit slips uploaded on the billing page and shown to billing
-- staff, and an invoice page link for paid invoices too (print or save as PDF). D217.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

alter table public.coupons add column max_per_institution integer check (max_per_institution > 0);
alter table public.invoices add column slips jsonb not null default '[]';

create table public.coupon_redemptions (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    coupon_id uuid not null references public.coupons (id) on delete cascade,
    invoice_id uuid not null references public.invoices (id) on delete cascade,
    amount numeric(12, 2) not null default 0,
    created_at timestamptz not null default now(),
    unique (institution_id, invoice_id)
);
create index coupon_redemptions_coupon_idx on public.coupon_redemptions (coupon_id, institution_id);

create table public.credit_notes (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    number text not null unique,
    invoice_id uuid references public.invoices (id) on delete set null,
    payment_id uuid references public.billing_payments (id) on delete set null,
    kind text not null check (kind in ('write_off', 'refund')),
    amount numeric(12, 2) not null check (amount >= 0),
    reason text not null check (length(reason) between 3 and 300),
    -- refunds: gateway (through the gateway) or manual (paid back by hand)
    via text check (via in ('gateway', 'manual')),
    reference text check (length(reference) <= 100),
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now()
);
create index credit_notes_inst_idx on public.credit_notes (institution_id, created_at desc);

-- lint: platform-table credit_note_counters
create table private.credit_note_counters (
    year integer primary key,
    n integer not null default 0
);
alter table private.credit_note_counters enable row level security;
revoke all on private.credit_note_counters from public, anon, authenticated;

alter table public.coupon_redemptions enable row level security;
alter table public.credit_notes enable row level security;
revoke all on public.coupon_redemptions, public.credit_notes from anon, authenticated;
create policy coupon_redemptions_select on public.coupon_redemptions for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('billing.view')));
create policy credit_notes_select on public.credit_notes for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.has_permission('billing.view')));
grant select on public.coupon_redemptions, public.credit_notes to authenticated;

-- Redemptions are written when an invoice with a coupon is paid.
insert into public.coupon_redemptions (institution_id, coupon_id, invoice_id, amount)
select institution_id, coupon_id, id, discount from public.invoices where coupon_id is not null and status = 'paid'
on conflict do nothing;

create or replace function private.coupon_redeem_trigger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.status = 'paid' and old.status is distinct from 'paid' and new.coupon_id is not null then
        insert into public.coupon_redemptions (institution_id, coupon_id, invoice_id, amount)
        values (new.institution_id, new.coupon_id, new.id, new.discount)
        on conflict do nothing;
    end if;
    return new;
end
$$;

create trigger invoices_coupon_redeem after update of status on public.invoices
    for each row execute function private.coupon_redeem_trigger();

-- A coupon for this plan and institution, or an exception with the reason. Counts redemptions, not invoices.
create or replace function private.coupon_for(p_code text, p_plan text, p_institution uuid)
returns public.coupons
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    c public.coupons;
    used integer;
begin
    select * into c from public.coupons where code = upper(btrim(p_code));
    if c.id is null or not c.active or (c.valid_from is not null and c.valid_from > now()) or (c.valid_to is not null and c.valid_to < now()) then
        raise exception 'This code is not valid.' using errcode = '22023';
    end if;
    if c.plans is not null and cardinality(c.plans) > 0 and not (p_plan = any (c.plans)) then
        raise exception 'This code is not valid for this plan.' using errcode = '22023';
    end if;
    select count(*) into used from public.coupon_redemptions where coupon_id = c.id and institution_id = p_institution;
    if used = 0 and c.max_total is not null
       and (select count(distinct institution_id) from public.coupon_redemptions where coupon_id = c.id) >= c.max_total then
        raise exception 'This code has been used up.' using errcode = '22023';
    end if;
    if (c.months is not null and used >= c.months) or (c.max_per_institution is not null and used >= c.max_per_institution) then
        raise exception 'This code has already been used.' using errcode = '22023';
    end if;
    if c.new_only and used = 0 and exists (select 1 from public.invoices where institution_id = p_institution and status = 'paid') then
        raise exception 'This code is for new customers.' using errcode = '22023';
    end if;
    return c;
end
$$;

create or replace function private.credit_note_number()
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    y integer := extract(year from now() at time zone 'Asia/Dhaka')::int;
    n integer;
begin
    insert into private.credit_note_counters (year, n) values (y, 1)
    on conflict (year) do update set n = private.credit_note_counters.n + 1
    returning private.credit_note_counters.n into n;
    return format('CN-%s-%s', y, lpad(n::text, 5, '0'));
end
$$;

-- The invoice as the app and console see it: the page link works for open and paid invoices (view, print, pay).
create or replace function private.invoice_json(i public.invoices)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', i.id, 'number', i.number, 'kind', i.kind, 'period', i.period, 'period_start', i.period_start,
        'period_end', i.period_end, 'lines', i.lines, 'subtotal', i.subtotal, 'discount', i.discount, 'vat_rate', i.vat_rate,
        'vat_amount', i.vat_amount, 'total', i.total, 'status', i.status, 'due_at', i.due_at, 'paid_at', i.paid_at,
        'created_at', i.created_at,
        'plan', (select p.name_en from public.plan_versions v join public.plans p on p.id = v.plan_id where v.id = i.plan_version_id),
        'pay_path', case when i.status = 'open' then '/billing/' || i.pay_token end,
        'page_path', case when i.status in ('open', 'paid') then '/billing/' || i.pay_token end,
        'slip_sent', jsonb_array_length(i.slips) > 0,
        'credits', (select coalesce(jsonb_agg(jsonb_build_object('number', c.number, 'kind', c.kind, 'amount', c.amount)
                        order by c.created_at), '[]') from public.credit_notes c where c.invoice_id = i.id))
$$;

-- ---------------------------------------------------------------------------
-- Adjustments (platform.billing, reason required, audited)
-- ---------------------------------------------------------------------------

-- A one-off discount on an open invoice: a line, and VAT and the total recalculated.
create or replace function public.platform_invoice_discount(p_invoice uuid, p_amount numeric, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    i public.invoices;
    net numeric;
begin
    if not public.has_platform_permission('platform.billing') then
        raise exception 'You don''t have permission to adjust billing.' using errcode = '42501';
    end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then
        raise exception 'Write a reason.' using errcode = '22023';
    end if;
    select * into i from public.invoices where id = p_invoice for update;
    if i.id is null or i.status <> 'open' then
        raise exception 'Only an open invoice can get a discount.' using errcode = '22023';
    end if;
    if coalesce(p_amount, 0) <= 0 or round(p_amount) > i.subtotal - i.discount then
        raise exception 'The discount must be more than 0 and at most ৳%.', i.subtotal - i.discount using errcode = '22023';
    end if;
    net := i.subtotal - i.discount - round(p_amount);
    update public.invoices set
        lines = lines || jsonb_build_array(jsonb_build_object('text', 'Discount', 'amount', -round(p_amount))),
        discount = discount + round(p_amount),
        vat_amount = round(net * vat_rate / 100),
        total = net + round(net * vat_rate / 100)
    where id = i.id returning * into i;
    perform private.platform_audit_write('billing.discount', i.institution_id, btrim(p_reason), null,
        jsonb_build_object('invoice', i.number, 'discount', round(p_amount), 'total', i.total));
    return private.invoice_json(i);
end
$$;

-- Write off an open invoice: it becomes uncollectible and a credit note records it.
create or replace function public.platform_invoice_write_off(p_invoice uuid, p_reason text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    i public.invoices;
    cn text;
begin
    if not public.has_platform_permission('platform.billing') then
        raise exception 'You don''t have permission to adjust billing.' using errcode = '42501';
    end if;
    if length(btrim(coalesce(p_reason, ''))) < 3 then
        raise exception 'Write a reason.' using errcode = '22023';
    end if;
    update public.invoices set status = 'uncollectible' where id = p_invoice and status = 'open' returning * into i;
    if i.id is null then
        raise exception 'Only an open invoice can be written off.' using errcode = '22023';
    end if;
    insert into public.credit_notes (institution_id, number, invoice_id, kind, amount, reason, created_by)
    values (i.institution_id, private.credit_note_number(), i.id, 'write_off', i.total, left(btrim(p_reason), 300), auth.uid())
    returning number into cn;
    perform private.platform_audit_write('billing.write_off', i.institution_id, btrim(p_reason), null,
        jsonb_build_object('invoice', i.number, 'credit_note', cn, 'amount', i.total));
    return cn;
end
$$;

-- Refund a succeeded payment (all or part), recorded as a credit note. Through the gateway where an adapter supports
-- it (via = gateway, filled in by the adapter), otherwise paid back by hand (via = manual). The paid period is not
-- changed: shorten it with an adjustment if the refund ends the service.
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

-- ---------------------------------------------------------------------------
-- Deposit slips (§8.5.4 Bank transfer): uploaded on the billing page to billing-slips/<pay token>/<file>, at most 5,
-- image or PDF up to 5 MB; billing staff see them in the console when marking the transfer paid.
-- ---------------------------------------------------------------------------

create or replace function public.billing_slip_folder_ok(p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from public.invoices i
                   where i.pay_token = split_part(p_name, '/', 1) and i.status = 'open' and jsonb_array_length(i.slips) < 5)
       and p_name ~ '^[A-Za-z0-9_-]{32,64}/[A-Za-z0-9._-]{1,80}\.(png|jpg|jpeg|webp|pdf)$'
$$;

create or replace function public.billing_slip_add(p_token text, p_path text, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    i public.invoices;
begin
    select * into i from public.invoices where pay_token = p_token and status = 'open' for update;
    if i.id is null then
        raise exception 'This invoice can''t take a slip.' using errcode = '22023';
    end if;
    if split_part(p_path, '/', 1) <> p_token or not public.billing_slip_folder_ok(p_path) then
        raise exception 'Upload the slip first.' using errcode = '22023';
    end if;
    update public.invoices set slips = slips || jsonb_build_array(jsonb_build_object('path', p_path, 'at', now(),
        'note', left(nullif(btrim(p_note), ''), 300)))
    where id = i.id returning * into i;
    perform private.platform_audit_write('billing.slip', i.institution_id, null, null, jsonb_build_object('invoice', i.number));
    return jsonb_build_object('slips', jsonb_array_length(i.slips));
end
$$;

do $$
begin
    if to_regclass('storage.buckets') is not null then
        insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
        values ('billing-slips', 'billing-slips', false, 5242880, array['image/png', 'image/jpeg', 'image/webp', 'application/pdf'])
        on conflict (id) do nothing;
        execute $p$
            create policy billing_slips_write on storage.objects for insert to anon, authenticated
            with check (bucket_id = 'billing-slips' and (select public.billing_slip_folder_ok(name)))
        $p$;
        execute $p$
            create policy billing_slips_read on storage.objects for select to authenticated
            using (bucket_id = 'billing-slips' and (select public.has_platform_permission('platform.billing')))
        $p$;
    end if;
end
$$;

-- The public page also says whether a slip is waiting for confirmation.
create or replace function public.billing_page(p_token text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    i public.invoices;
    cfg jsonb := private.billing_cfg();
begin
    select * into i from public.invoices where pay_token = p_token and status in ('open', 'paid');
    if i.id is null then
        return null;
    end if;
    return private.invoice_json(i) - 'pay_path' - 'page_path' || jsonb_build_object(
        'institution', (select name from public.institutions where id = i.institution_id),
        'seller', i.seller, 'buyer', i.buyer - 'phone' - 'email',
        'gateways', coalesce(cfg -> 'gateways', '[]'), 'bank', cfg ->> 'bank', 'vat_text', cfg ->> 'vat_text',
        'slips', jsonb_array_length(i.slips),
        'pending', exists (select 1 from public.billing_payments p where p.invoice_id = i.id and p.status = 'pending'));
end
$$;

-- The console list with payments (and their ids for refunds), slips, credit notes and the page link.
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
                    'refunded', (select coalesce(sum(c.amount), 0) from public.credit_notes c where c.payment_id = p.id))
                    order by p.created_at), '[]') from public.billing_payments p where p.invoice_id = i.id))
                order by i.created_at desc), '[]')
            from (select * from public.invoices where (p_status is null or status = p_status)
                    and (p_institution is null or institution_id = p_institution) order by created_at desc limit 200) i);
end
$$;

-- Coupons with the per-institution limit and redemption counts.
create or replace function public.platform_coupons()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.billing') then
        raise exception 'You don''t have permission to see coupons.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(to_jsonb(c) - 'created_by' || jsonb_build_object(
                'used', (select count(*) from public.coupon_redemptions r where r.coupon_id = c.id),
                'institutions', (select count(distinct r.institution_id) from public.coupon_redemptions r where r.coupon_id = c.id))
                order by c.created_at desc), '[]')
            from public.coupons c);
end
$$;

create or replace function public.platform_coupon_save(p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    c public.coupons;
begin
    if not public.has_platform_permission('platform.billing') then
        raise exception 'You don''t have permission to change coupons.' using errcode = '42501';
    end if;
    insert into public.coupons (code, kind, value, months, plans, valid_from, valid_to, max_total, max_per_institution, new_only,
        active, created_by)
    values (upper(btrim(p ->> 'code')), p ->> 'kind', (p ->> 'value')::numeric, (p ->> 'months')::int,
        case when jsonb_typeof(p -> 'plans') = 'array' and jsonb_array_length(p -> 'plans') > 0
             then array(select jsonb_array_elements_text(p -> 'plans')) end,
        (p ->> 'valid_from')::timestamptz, (p ->> 'valid_to')::timestamptz, (p ->> 'max_total')::int,
        (p ->> 'max_per_institution')::int, coalesce((p ->> 'new_only')::boolean, false), coalesce((p ->> 'active')::boolean, true),
        auth.uid())
    on conflict (code) do update set active = excluded.active, valid_to = excluded.valid_to, max_total = excluded.max_total,
        max_per_institution = excluded.max_per_institution
    returning * into c;
    perform private.platform_audit_write('coupon.save', null, null, null, to_jsonb(c) - 'created_by');
    return c.id;
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke all on function private.coupon_redeem_trigger(), private.credit_note_number() from public, anon, authenticated;
revoke all on function public.billing_slip_folder_ok(text) from public;
grant execute on function public.billing_slip_folder_ok(text) to anon, authenticated;
revoke all on function public.platform_invoice_discount(uuid, numeric, text), public.platform_invoice_write_off(uuid, text),
    public.platform_payment_refund(uuid, numeric, text, text), public.billing_slip_add(text, text, text) from public, anon, authenticated;
grant execute on function public.platform_invoice_discount(uuid, numeric, text), public.platform_invoice_write_off(uuid, text),
    public.platform_payment_refund(uuid, numeric, text, text) to authenticated;
grant execute on function public.billing_slip_add(text, text, text) to anon, authenticated;
