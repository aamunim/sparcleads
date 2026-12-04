-- 3-F5c: payment links ready for a gateway (§3.18) and the Collection report of admission-time money
-- (§3.10 8.7, limited by the Product boundary). Due reminders, the fee-payments cron and overdue lists
-- stay out of scope (D137). D160–D161.

-- ---------------------------------------------------------------------------
-- Setting: fees.payments.gateway (no keys here: merchant keys are server secrets)
-- ---------------------------------------------------------------------------

update public.setting_definitions
set schema = jsonb_set(schema, '{properties,payments,properties,gateway}',
    '{"type": "object", "additionalProperties": false, "required": ["provider"], "properties": {
        "provider": {"enum": ["bkash", "nagad", "sslcommerz", "shurjopay", "aamarpay"]},
        "label": {"type": "string", "minLength": 1, "maxLength": 30},
        "link_hours": {"type": "integer", "minimum": 1, "maximum": 168}}}')
where key = 'fees';

insert into public.notification_kinds (key, group_key, switchable, sort, title_en, title_bn, module_key) values
    ('payment_link', 'admission', true, 129, 'Online payments', 'অনলাইন পেমেন্ট', 'fees');

-- ---------------------------------------------------------------------------
-- Payment links
-- ---------------------------------------------------------------------------

create table public.payment_links (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    course_id uuid references public.courses (id) on delete set null,
    -- what it is for, as shown on the page (e.g. "Admission fee")
    head text not null check (length(btrim(head)) between 1 and 60),
    amount numeric(12, 2) not null check (amount > 0),
    token text not null unique,
    status text not null default 'open' check (status in ('open', 'paid', 'expired', 'cancelled', 'review')),
    expires_at timestamptz not null,
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    gateway text,
    gateway_txn text check (length(gateway_txn) <= 80),
    paid_amount numeric(12, 2),
    paid_at timestamptz,
    payment_id uuid references public.fee_payments (id) on delete set null,
    cancelled_at timestamptz,
    cancelled_by uuid references auth.users (id) on delete set null
);
create index payment_links_lead_idx on public.payment_links (lead_id, created_at);
create index payment_links_open_idx on public.payment_links (expires_at) where status = 'open';
create unique index payment_links_txn_key on public.payment_links (institution_id, gateway, gateway_txn) where gateway_txn is not null;

alter table public.payment_links enable row level security;
create policy payment_links_select on public.payment_links for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)));

create or replace function private.gateway_cfg(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select private.fee_cfg(p_institution_id) -> 'payments' -> 'gateway'
$$;

create or replace function private.gateway_label(g jsonb)
returns text
language sql
immutable
set search_path = ''
as $$
    select coalesce(nullif(btrim(g ->> 'label'), ''), case g ->> 'provider'
        when 'bkash' then 'bKash' when 'nagad' then 'Nagad' when 'sslcommerz' then 'SSLCommerz'
        when 'shurjopay' then 'shurjoPay' when 'aamarpay' then 'aamarPay' else 'Online' end)
$$;

create or replace function private.payment_link_row(k public.payment_links)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', k.id, 'head', k.head, 'amount', k.amount, 'token', k.token,
        'status', case when k.status = 'open' and k.expires_at <= now() then 'expired' else k.status end,
        'expires_at', k.expires_at, 'created_at', k.created_at, 'created_by', (select full_name from public.profiles where id = k.created_by),
        'paid_amount', k.paid_amount, 'paid_at', k.paid_at, 'gateway', k.gateway, 'gateway_txn', k.gateway_txn,
        'receipt_no', (select receipt_no from public.fee_payments where id = k.payment_id))
$$;

-- The links of a lead, and whether online payment is set up.
create or replace function public.lead_payment_links(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    l public.leads := private.fee_lead(p_lead_id);
    g jsonb := private.gateway_cfg(l.institution_id);
begin
    return jsonb_build_object('online', g is not null, 'gateway', case when g is null then null else private.gateway_label(g) end,
        'can_create', g is not null and public.can_take_payment() and public.can_write(),
        'rows', coalesce((select jsonb_agg(private.payment_link_row(k) order by k.created_at desc)
            from public.payment_links k where k.lead_id = l.id), '[]'));
end
$$;

-- A link for the money due (or part of it): the token goes in the message; the page sends the person on to the gateway.
create or replace function public.payment_link_create(p_lead_id uuid, p_amount numeric default null, p_head text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.fee_lead(p_lead_id);
    g jsonb := private.gateway_cfg(l.institution_id);
    v_course uuid;
    v_due numeric;
    v_amount numeric;
    v_open numeric;
    k public.payment_links;
begin
    if not (public.can_take_payment() and public.can_write()) then
        raise exception 'You can''t take payments.' using errcode = '42501';
    end if;
    if g is null then
        raise exception 'Online payment is not set up for this institution yet.' using errcode = '55000';
    end if;
    if private.stage_kind(l.stage_id) not in ('open', 'won') then
        raise exception 'This lead is closed. Payments are taken from open leads and admitted students.' using errcode = '55000';
    end if;
    v_course := coalesce(l.admitted_course_id, (private.lead_main_neg(l.id)).course_id);
    if v_course is null then
        raise exception 'Start the fee talk for a course first.' using errcode = '55000';
    end if;
    v_due := (private.neg_numbers((select id from public.lead_negotiations where lead_id = l.id and course_id = v_course)) ->> 'final')::numeric
        - private.lead_paid(l.id, v_course);
    select coalesce(sum(amount), 0) into v_open from public.payment_links
    where lead_id = l.id and course_id = v_course and status = 'open' and expires_at > now();
    v_amount := coalesce(p_amount, v_due - v_open);
    if v_amount is null or v_amount <= 0 then
        raise exception 'Nothing is due.' using errcode = '22023';
    end if;
    if v_amount + v_open > v_due then
        raise exception 'That is more than the amount due (৳%), counting open links.', greatest(v_due - v_open, 0) using errcode = '22023';
    end if;
    insert into public.payment_links (institution_id, lead_id, course_id, head, amount, token, expires_at, created_by)
    values (l.institution_id, l.id, v_course,
        coalesce(nullif(left(btrim(p_head), 60), ''), case when l.admitted_at is null then 'Form fee' else 'Admission fee' end),
        v_amount, private.random_token(), now() + make_interval(hours => coalesce((g ->> 'link_hours')::int, 72)), auth.uid())
    returning * into k;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (l.institution_id, l.id, auth.uid(), 'payment_link_sent', jsonb_build_object('link_id', k.id, 'amount', k.amount, 'head', k.head));
    return private.payment_link_row(k);
end
$$;

create or replace function public.payment_link_cancel(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    k public.payment_links;
begin
    select * into k from public.payment_links where id = p_id and institution_id = public.current_institution_id() for update;
    if k.id is null then
        raise exception 'Payment link not found.' using errcode = 'P0002';
    end if;
    perform private.fee_lead(k.lead_id);
    if not (public.can_take_payment() and public.can_write()) then
        raise exception 'You can''t take payments.' using errcode = '42501';
    end if;
    if k.status <> 'open' then
        raise exception 'This link is no longer open.' using errcode = '55000';
    end if;
    update public.payment_links set status = 'cancelled', cancelled_at = now(), cancelled_by = auth.uid() where id = k.id;
end
$$;

-- The public page /pay/<token>: institution, the name's first letter, what for, amount and state. Nothing else.
create or replace function public.payment_link_public(p_token text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('institution', i.name, 'initial', upper(left(btrim(l.name), 1)), 'head', k.head, 'amount', k.amount,
        'status', case when k.status = 'open' and k.expires_at <= now() then 'expired' else k.status end,
        'expires_at', k.expires_at, 'gateway', private.gateway_label(private.gateway_cfg(k.institution_id)),
        'gateway_ready', private.gateway_cfg(k.institution_id) is not null)
    from public.payment_links k
    join public.institutions i on i.id = k.institution_id
    join public.leads l on l.id = k.lead_id
    where k.token = p_token and length(p_token) between 20 and 64
$$;

-- What the gateway webhook calls once the signature is checked (service role only). Idempotent on the
-- gateway's transaction ID; a wrong amount goes to review with no receipt; otherwise the payment is recorded
-- with an automatic receipt. Returns {status, payment_id, receipt_no}.
create or replace function private.payment_link_settle(p_token text, p_gateway text, p_txn text, p_amount numeric)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    k public.payment_links;
    l public.leads;
    v_no text;
    v_id uuid;
    who uuid;
    v_due numeric;
begin
    if coalesce(btrim(p_txn), '') = '' or p_amount is null then
        raise exception 'A transaction ID and amount are needed.' using errcode = '22023';
    end if;
    select * into k from public.payment_links where token = p_token for update;
    if k.id is null then
        raise exception 'Payment link not found.' using errcode = 'P0002';
    end if;
    -- the same transaction again: answer as before
    if k.gateway_txn = btrim(p_txn) and k.gateway = p_gateway then
        return jsonb_build_object('status', k.status, 'payment_id', k.payment_id,
            'receipt_no', (select receipt_no from public.fee_payments where id = k.payment_id));
    end if;
    if k.status in ('paid', 'review') then
        raise exception 'This link was already used.' using errcode = '55000';
    end if;
    select * into l from public.leads where id = k.lead_id;
    v_due := (private.neg_numbers((select id from public.lead_negotiations where lead_id = l.id and course_id = k.course_id)) ->> 'final')::numeric
        - private.lead_paid(l.id, k.course_id);
    if p_amount <> k.amount or p_amount > coalesce(v_due, 0) then
        update public.payment_links set status = 'review', gateway = p_gateway, gateway_txn = btrim(p_txn), paid_amount = p_amount,
            paid_at = now() where id = k.id;
        for who in
            select m.user_id from public.memberships m join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
            where m.institution_id = k.institution_id and m.status = 'active' and r.acts_as = 'admin'
        loop
            perform private.notify_i18n(k.institution_id, who, 'payment_link',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '⚠ Check an online payment: ' || l.name,
                        'body', '৳' || p_amount || ' came in for a ৳' || k.amount || ' link (' || p_gateway || ' ' || btrim(p_txn) || '). No receipt was made.'),
                    'bn', jsonb_build_object('title', '⚠ অনলাইন পেমেন্ট দেখুন: ' || l.name,
                        'body', '৳' || k.amount || ' লিংকে ৳' || p_amount || ' এসেছে (' || p_gateway || ' ' || btrim(p_txn) || ')। রসিদ হয়নি।')),
                jsonb_build_object('lead_id', l.id), 'paylink-review:' || k.id, true);
        end loop;
        return jsonb_build_object('status', 'review');
    end if;
    v_no := private.next_receipt(k.institution_id, 'payment', now());
    insert into public.fee_payments (institution_id, lead_id, course_id, kind, receipt_no, amount, method, txn_id, paid_at, note)
    values (k.institution_id, l.id, k.course_id, 'payment', v_no, p_amount, left(p_gateway, 30), left(btrim(p_txn), 60), now(),
        'Online payment link')
    returning id into v_id;
    update public.payment_links set status = 'paid', gateway = p_gateway, gateway_txn = btrim(p_txn), paid_amount = p_amount,
        paid_at = now(), payment_id = v_id where id = k.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (k.institution_id, l.id, null, 'payment_received', jsonb_build_object('payment_id', v_id, 'receipt_no', v_no,
        'amount', p_amount, 'method', p_gateway, 'txn_id', btrim(p_txn), 'link_id', k.id));
    perform private.refresh_lead_fee(l.id);
    for who in select distinct u from unnest(array[l.assigned_to, k.created_by]) u where u is not null loop
        perform private.notify_i18n(k.institution_id, who, 'payment_link',
            jsonb_build_object(
                'en', jsonb_build_object('title', '💵 Paid online: ' || l.name, 'body', '৳' || p_amount || ' · ' || k.head || ' · receipt ' || v_no),
                'bn', jsonb_build_object('title', '💵 অনলাইনে পরিশোধ: ' || l.name, 'body', '৳' || p_amount || ' · ' || k.head || ' · রসিদ ' || v_no)),
            jsonb_build_object('lead_id', l.id), 'paylink-paid:' || k.id, false);
    end loop;
    return jsonb_build_object('status', 'paid', 'payment_id', v_id, 'receipt_no', v_no);
end
$$;

-- Open links past their time become expired (hourly).
create or replace function private.payment_links_tick()
returns integer
language sql
security definer
set search_path = ''
as $$
    with x as (update public.payment_links set status = 'expired' where status = 'open' and expires_at <= now() returning 1)
    select count(*)::int from x
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('payment-links', '17 * * * *', 'select private.payment_links_tick()');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Collection report (§3.10 8.7): money taken at admission time, by day, method, person and course
-- ---------------------------------------------------------------------------

create or replace function public.collection_report(p_from date, p_to date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if not (private.fee_admin(inst, auth.uid()) or public.has_permission('payments.manage')) then
        raise exception 'Only admins and people who manage payments can see the collection.' using errcode = '42501';
    end if;
    if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 366 then
        raise exception 'Choose dates up to a year apart.' using errcode = '22023';
    end if;
    tz := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    return (
        with p as (
            select f.*, (f.paid_at at time zone tz)::date as day, case when f.kind = 'refund' then -f.amount else f.amount end as signed
            from public.fee_payments f
            where f.institution_id = inst and (f.paid_at at time zone tz)::date between p_from and p_to
        ), live as (select * from p where voided_at is null)
        select jsonb_build_object(
            'from', p_from, 'to', p_to,
            'received', coalesce((select sum(amount) from live where kind = 'payment'), 0),
            'refunded', coalesce((select sum(amount) from live where kind = 'refund'), 0),
            'net', coalesce((select sum(signed) from live), 0),
            'payments', (select count(*) from live where kind = 'payment'),
            'refunds', (select count(*) from live where kind = 'refund'),
            'voided', (select count(*) from p where voided_at is not null),
            'voided_amount', coalesce((select sum(amount) from p where voided_at is not null), 0),
            'by_day', coalesce((select jsonb_agg(jsonb_build_object('day', day, 'net', net, 'count', n) order by day)
                from (select day, sum(signed) as net, count(*) as n from live group by day) d), '[]'),
            'by_method', coalesce((select jsonb_agg(jsonb_build_object('method', method, 'net', net, 'count', n) order by net desc)
                from (select method, sum(signed) as net, count(*) as n from live group by method) d), '[]'),
            'by_person', coalesce((select jsonb_agg(jsonb_build_object('name', coalesce(pr.full_name, 'Online'), 'net', net, 'count', n)
                    order by net desc)
                from (select received_by, sum(signed) as net, count(*) as n from live group by received_by) d
                left join public.profiles pr on pr.id = d.received_by), '[]'),
            'by_course', coalesce((select jsonb_agg(jsonb_build_object('name', coalesce(c.name, '—'), 'name_bn', c.name_bn, 'net', net,
                    'count', n) order by net desc)
                from (select course_id, sum(signed) as net, count(*) as n from live group by course_id) d
                left join public.courses c on c.id = d.course_id), '[]'),
            'latest', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'lead_id', x.lead_id, 'lead', l.name, 'kind', x.kind,
                    'receipt_no', x.receipt_no, 'amount', x.amount, 'method', x.method, 'paid_at', x.paid_at,
                    'voided', x.voided_at is not null) order by x.paid_at desc)
                from (select * from p order by paid_at desc limit 100) x join public.leads l on l.id = x.lead_id), '[]'))
    );
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.lead_payment_links(uuid), public.payment_link_create(uuid, numeric, text),
    public.payment_link_cancel(uuid), public.collection_report(date, date), public.payment_link_public(text) from public, anon;
grant execute on function public.lead_payment_links(uuid), public.payment_link_create(uuid, numeric, text),
    public.payment_link_cancel(uuid), public.collection_report(date, date) to authenticated;
grant execute on function public.payment_link_public(text) to anon, authenticated;
revoke execute on function private.payment_link_settle(text, text, text, numeric) from public, anon, authenticated;
grant execute on function private.payment_link_settle(text, text, text, numeric) to service_role;
