-- Rollback of 20261207000200_billing_adjustments.sql: credit notes, coupon redemptions and slip records go (export them
-- first if any are real); the slip files stay in storage until the bucket is emptied by hand.
do $$
begin
    if to_regclass('storage.buckets') is not null then
        execute 'drop policy if exists billing_slips_write on storage.objects';
        execute 'drop policy if exists billing_slips_read on storage.objects';
    end if;
end
$$;
drop function if exists public.billing_slip_add(text, text, text);
drop function if exists public.billing_slip_folder_ok(text);
drop function if exists public.platform_payment_refund(uuid, numeric, text, text);
drop function if exists public.platform_invoice_write_off(uuid, text);
drop function if exists public.platform_invoice_discount(uuid, numeric, text);
drop function if exists private.credit_note_number();
drop trigger if exists invoices_coupon_redeem on public.invoices;
drop function if exists private.coupon_redeem_trigger();
drop table if exists private.credit_note_counters;
drop table if exists public.credit_notes;
drop table if exists public.coupon_redemptions;

-- The 8-F versions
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
    if c.max_total is not null and (select count(distinct institution_id) from public.invoices where coupon_id = c.id and status = 'paid') >= c.max_total then
        raise exception 'This code has been used up.' using errcode = '22023';
    end if;
    select count(*) into used from public.invoices where coupon_id = c.id and institution_id = p_institution and status = 'paid';
    if c.months is not null and used >= c.months then
        raise exception 'This code has already been used.' using errcode = '22023';
    end if;
    if c.new_only and used = 0 and exists (select 1 from public.invoices where institution_id = p_institution and status = 'paid') then
        raise exception 'This code is for new customers.' using errcode = '22023';
    end if;
    return c;
end
$$;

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
        'pay_path', case when i.status = 'open' then '/billing/' || i.pay_token end)
$$;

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
    return private.invoice_json(i) - 'pay_path' || jsonb_build_object(
        'institution', (select name from public.institutions where id = i.institution_id),
        'seller', i.seller, 'buyer', i.buyer - 'phone' - 'email',
        'gateways', coalesce(cfg -> 'gateways', '[]'), 'bank', cfg ->> 'bank',
        'pending', exists (select 1 from public.billing_payments p where p.invoice_id = i.id and p.status = 'pending'));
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
                'payments', (select coalesce(jsonb_agg(jsonb_build_object('method', p.method, 'amount', p.amount, 'status', p.status,
                    'reference', p.gateway_ref, 'duplicate', p.duplicate)), '[]') from public.billing_payments p where p.invoice_id = i.id))
                order by i.created_at desc), '[]')
            from (select * from public.invoices where (p_status is null or status = p_status)
                    and (p_institution is null or institution_id = p_institution) order by created_at desc limit 200) i);
end
$$;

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
                'used', (select count(*) from public.invoices i where i.coupon_id = c.id and i.status = 'paid')) order by c.created_at desc), '[]')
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
    insert into public.coupons (code, kind, value, months, plans, valid_from, valid_to, max_total, new_only, active, created_by)
    values (upper(btrim(p ->> 'code')), p ->> 'kind', (p ->> 'value')::numeric, (p ->> 'months')::int,
        case when jsonb_typeof(p -> 'plans') = 'array' and jsonb_array_length(p -> 'plans') > 0
             then array(select jsonb_array_elements_text(p -> 'plans')) end,
        (p ->> 'valid_from')::timestamptz, (p ->> 'valid_to')::timestamptz, (p ->> 'max_total')::int,
        coalesce((p ->> 'new_only')::boolean, false), coalesce((p ->> 'active')::boolean, true), auth.uid())
    on conflict (code) do update set active = excluded.active, valid_to = excluded.valid_to, max_total = excluded.max_total
    returning * into c;
    perform private.platform_audit_write('coupon.save', null, null, null, to_jsonb(c) - 'created_by');
    return c.id;
end
$$;

alter table public.invoices drop column if exists slips;
alter table public.coupons drop column if exists max_per_institution;
