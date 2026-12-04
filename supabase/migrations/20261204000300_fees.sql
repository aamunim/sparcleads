-- 3-D: admission-time money only (Product boundary): fee talk and discounts on a course's fee list
-- (§3.9), the fee lock at admission, payments of the form / admission fee with receipts, voids and
-- refunds (§3.10). No installments, due reminders or collection report (out of scope). D137–D139.

-- ---------------------------------------------------------------------------
-- Settings → Fee & discount (§3.9 7.1, §3.10 8.1)
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('fees',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"},
        "who": {"type": "object"},
        "limits": {"type": "object", "additionalProperties": {"type": "number", "minimum": 0, "maximum": 100}},
        "valid_days": {"type": "integer", "minimum": 0, "maximum": 365},
        "reasons": {"type": "array", "maxItems": 30, "items": {"type": "string", "minLength": 1, "maxLength": 60}},
        "reason_required": {"type": "boolean"},
        "payments": {"type": "object", "additionalProperties": false, "properties": {
            "enabled": {"type": "boolean"},
            "take": {"type": "object"},
            "void": {"type": "object"},
            "methods": {"type": "array", "minItems": 1, "maxItems": 20, "items": {"type": "object", "additionalProperties": false,
                "required": ["name"], "properties": {"name": {"type": "string", "minLength": 1, "maxLength": 30}, "txn": {"type": "boolean"}}}},
            "min_to_admit": {"type": "number", "minimum": 0},
            "backdate_days": {"type": "integer", "minimum": 0, "maximum": 365},
            "college_receipt": {"enum": ["hide", "optional", "required"]},
            "fields": {"type": "array", "items": {"enum": ["institute", "address", "phone", "student_id", "course", "batch",
                "paid_by", "txn", "college_receipt", "received_by", "totals", "note"]}},
            "footer": {"type": "string", "maxLength": 200}}}}}',
     '{"enabled": true, "who": {"mode": "all"}, "limits": {"caller": 0, "team_lead": 10}, "valid_days": 7,
       "reasons": ["Financial problem", "Sibling", "Early bird", "Referral", "Merit", "Other"], "reason_required": true,
       "payments": {"enabled": true, "take": {"mode": "all"}, "void": {"mode": "roles", "roles": ["admin"]},
         "methods": [{"name": "Cash", "txn": false}, {"name": "bKash", "txn": true}, {"name": "Nagad", "txn": true},
                     {"name": "Rocket", "txn": true}, {"name": "Bank", "txn": true}, {"name": "Card", "txn": false}],
         "min_to_admit": 0, "backdate_days": 7, "college_receipt": "optional",
         "fields": ["institute", "address", "phone", "student_id", "course", "batch", "paid_by", "txn", "college_receipt",
                    "received_by", "totals", "note"],
         "footer": "Thank you."}}',
     'Fee talk, discounts and admission-fee payments (§3.9 7.1, §3.10 8.1).', 'settings.manage');

-- ---------------------------------------------------------------------------
-- Tables (§3.9 7.2, §3.10 8.2)
-- ---------------------------------------------------------------------------

create table public.lead_negotiations (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    course_id uuid not null references public.courses (id) on delete cascade,
    status text not null default 'open' check (status in ('open', 'locked')),
    final_total numeric(12, 2) check (final_total >= 0),
    list_total numeric(12, 2) check (list_total >= 0),
    list_items jsonb,
    locked_at timestamptz,
    started_by uuid references auth.users (id) on delete set null,
    started_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);
create unique index lead_negotiations_key on public.lead_negotiations (institution_id, lead_id, course_id);
create index lead_negotiations_lead_idx on public.lead_negotiations (lead_id);
create index lead_negotiations_course_idx on public.lead_negotiations (course_id);

create table public.negotiation_events (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    negotiation_id uuid not null references public.lead_negotiations (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    kind text not null check (kind in ('quoted', 'lead_asked', 'offer', 'note')),
    amount numeric(12, 2) check (amount >= 0),
    note text check (length(note) <= 500),
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    check (amount is not null or note is not null)
);
create index negotiation_events_neg_idx on public.negotiation_events (negotiation_id, created_at);
create index negotiation_events_lead_idx on public.negotiation_events (lead_id);

create table public.fee_discounts (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    negotiation_id uuid not null references public.lead_negotiations (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    course_id uuid not null references public.courses (id) on delete cascade,
    fee_id uuid references public.course_fees (id) on delete set null,
    fee_name text,
    kind text not null check (kind in ('amount', 'percent')),
    value numeric(12, 2) not null check (value > 0),
    amount numeric(12, 2) not null check (amount > 0),
    percent_after numeric(6, 2) not null,
    reason text check (length(reason) <= 60),
    note text check (length(note) <= 500),
    status text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'cancelled')),
    requested_by uuid references auth.users (id) on delete set null,
    requested_at timestamptz not null default now(),
    decided_by uuid references auth.users (id) on delete set null,
    decided_at timestamptz,
    decision_note text check (length(decision_note) <= 500),
    expires_at timestamptz,
    expiry_told boolean not null default false
);
create index fee_discounts_neg_idx on public.fee_discounts (negotiation_id);
create index fee_discounts_lead_idx on public.fee_discounts (lead_id);
create index fee_discounts_pending_idx on public.fee_discounts (institution_id, requested_at) where status = 'pending';
create index fee_discounts_expiry_idx on public.fee_discounts (expires_at) where status = 'approved' and not expiry_told;

create table public.fee_payments (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    course_id uuid references public.courses (id) on delete set null,
    kind text not null default 'payment' check (kind in ('payment', 'refund')),
    receipt_no text not null,
    amount numeric(12, 2) not null check (amount > 0),
    method text not null check (length(method) between 1 and 30),
    txn_id text check (length(txn_id) <= 60),
    college_receipt_no text check (length(college_receipt_no) <= 40),
    paid_at timestamptz not null default now(),
    note text check (length(note) <= 500),
    received_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    voided_at timestamptz,
    voided_by uuid references auth.users (id) on delete set null,
    void_reason text check (length(void_reason) <= 300)
);
create unique index fee_payments_receipt_key on public.fee_payments (institution_id, receipt_no);
create unique index fee_payments_college_key on public.fee_payments (institution_id, lower(btrim(college_receipt_no)))
    where college_receipt_no is not null and voided_at is null;
create index fee_payments_lead_idx on public.fee_payments (lead_id, paid_at);

create table public.receipt_counters (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    kind text not null check (kind in ('payment', 'refund')),
    year integer not null,
    last bigint not null default 0,
    primary key (institution_id, kind, year)
);

alter table public.leads
    add column fee_status text check (fee_status in ('negotiating', 'discount_waiting', 'discount_given', 'final')),
    add column fee_full numeric(12, 2),
    add column fee_discount numeric(12, 2),
    add column fee_final numeric(12, 2),
    add column fee_paid numeric(12, 2) not null default 0,
    add column fee_due numeric(12, 2),
    add column fee_last_paid_at timestamptz,
    add column fee_updated_at timestamptz;
create index leads_fee_status_idx on public.leads (institution_id, fee_status) where fee_status is not null;

-- Read through the RPCs; the tables are visible to members for leads they may see.
alter table public.lead_negotiations enable row level security;
create policy lead_negotiations_select on public.lead_negotiations for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)));
create trigger lead_negotiations_touch before update on public.lead_negotiations for each row execute function private.touch_updated_at();
alter table public.negotiation_events enable row level security;
create policy negotiation_events_select on public.negotiation_events for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)));
alter table public.fee_discounts enable row level security;
create policy fee_discounts_select on public.fee_discounts for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)));
alter table public.fee_payments enable row level security;
create policy fee_payments_select on public.fee_payments for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)));
alter table public.receipt_counters enable row level security;

revoke all on public.lead_negotiations, public.negotiation_events, public.fee_discounts, public.fee_payments,
    public.receipt_counters from anon, authenticated;
grant select on public.lead_negotiations, public.negotiation_events, public.fee_discounts, public.fee_payments to authenticated;

-- ---------------------------------------------------------------------------
-- Who may do what (§3.9 7.1, §3.10 8.1)
-- ---------------------------------------------------------------------------

create or replace function private.fee_cfg(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(private.setting(p_institution_id, 'fees'), '{}')
$$;

-- The person's role: key, acts_as and permissions ('*' for the Owner).
create or replace function private.member_role(p_institution_id uuid, p_user uuid)
returns public.roles
language sql
stable
security definer
set search_path = ''
as $$
    select r.* from public.memberships m
    join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
    where m.institution_id = p_institution_id and m.user_id = p_user and m.status = 'active'
$$;

create or replace function private.fee_admin(p_institution_id uuid, p_user uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((select '*' = any (r.permissions) or r.acts_as = 'admin'
                     from private.member_role(p_institution_id, p_user) r where r.id is not null), false)
$$;

create or replace function public.fees_on()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.current_institution_id() is not null and public.module_on('fees')
       and coalesce((private.fee_cfg(public.current_institution_id()) ->> 'enabled')::boolean, true)
$$;

create or replace function public.can_use_fees()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.fees_on() and public.is_active_member()
       and (private.fee_admin(public.current_institution_id(), auth.uid())
            or private.who_rule_allows(public.current_institution_id(), auth.uid(),
                                       coalesce(private.fee_cfg(public.current_institution_id()) -> 'who', '{"mode": "all"}')))
$$;

-- How far a person may discount, as % of the course fee (§3.9 7.1 3): roles with discounts.approve or '*'
-- have no limit; otherwise the role's number, else its base role's, else 0 (10 for team leads).
create or replace function private.discount_limit(p_institution_id uuid, p_user uuid)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((
        select case
            when '*' = any (r.permissions) or 'discounts.approve' = any (r.permissions) then 100
            else least(greatest(coalesce((lim ->> r.key)::numeric, (lim ->> r.acts_as)::numeric,
                                         case r.acts_as when 'admin' then 100 when 'team_lead' then 10 else 0 end), 0), 100)
        end
        from private.member_role(p_institution_id, p_user) r,
             (select coalesce(private.fee_cfg(p_institution_id) -> 'limits', '{}') as lim) x
        where r.id is not null), 0)
$$;

create or replace function public.can_take_payment()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.fees_on() and public.can_write()
       and coalesce((private.fee_cfg(public.current_institution_id()) -> 'payments' ->> 'enabled')::boolean, true)
       and (private.fee_admin(public.current_institution_id(), auth.uid()) or public.has_permission('payments.manage')
            or private.who_rule_allows(public.current_institution_id(), auth.uid(),
                                       coalesce(private.fee_cfg(public.current_institution_id()) -> 'payments' -> 'take', '{"mode": "all"}')))
$$;

-- Voids and refunds: admins and payments.manage always (old payments stay voidable when payments are off).
create or replace function public.can_void_payment()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.current_institution_id() is not null and public.can_write() and public.module_on('fees')
       and (private.fee_admin(public.current_institution_id(), auth.uid()) or public.has_permission('payments.manage')
            or private.who_rule_allows(public.current_institution_id(), auth.uid(),
                   coalesce(private.fee_cfg(public.current_institution_id()) -> 'payments' -> 'void', '{"mode": "roles", "roles": ["admin"]}')))
$$;

-- Changing an admitted student's fee (§3.9 7.6): admins, payments.manage or discounts.approve.
create or replace function private.can_change_final(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.can_write() and (private.fee_admin(p_institution_id, auth.uid()) or public.has_permission('payments.manage')
                                   or public.has_permission('discounts.approve'))
$$;

-- ---------------------------------------------------------------------------
-- Numbers
-- ---------------------------------------------------------------------------

-- The course's current fee list.
create or replace function private.course_fee_list(p_course_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('total', coalesce(sum(f.amount), 0),
        'items', coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'amount', f.amount)
                                    order by f.sort_order, f.name), '[]'))
    from public.course_fees f where f.course_id = p_course_id and f.is_active
$$;

-- An approved discount that still counts.
create or replace function private.discount_active(d public.fee_discounts)
returns boolean
language sql
stable
set search_path = ''
as $$
    select d.status = 'approved' and (d.expires_at is null or d.expires_at > now())
$$;

-- {full, discount, final, items} of one negotiation: a locked one from its snapshot.
create or replace function private.neg_numbers(p_neg uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    n public.lead_negotiations;
    lst jsonb;
    v_full numeric;
    v_disc numeric;
begin
    select * into n from public.lead_negotiations where id = p_neg;
    if n.status = 'locked' then
        return jsonb_build_object('full', n.list_total, 'discount', n.list_total - n.final_total, 'final', n.final_total,
                                  'items', coalesce(n.list_items, '[]'));
    end if;
    lst := private.course_fee_list(n.course_id);
    v_full := (lst ->> 'total')::numeric;
    select coalesce(sum(d.amount), 0) into v_disc from public.fee_discounts d
    where d.negotiation_id = n.id and private.discount_active(d);
    v_disc := least(v_disc, v_full);
    return jsonb_build_object('full', v_full, 'discount', v_disc, 'final', v_full - v_disc, 'items', lst -> 'items');
end
$$;

-- Money paid on a lead (payments − refunds, not void), for one course or all.
create or replace function private.lead_paid(p_lead_id uuid, p_course_id uuid default null)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(sum(case when p.kind = 'payment' then p.amount else -p.amount end), 0)
    from public.fee_payments p
    where p.lead_id = p_lead_id and p.voided_at is null and (p_course_id is null or p.course_id = p_course_id)
$$;

-- The negotiation the lead shows: the locked one, else the latest.
create or replace function private.lead_main_neg(p_lead_id uuid)
returns public.lead_negotiations
language sql
stable
security definer
set search_path = ''
as $$
    select n.* from public.lead_negotiations n where n.lead_id = p_lead_id
    order by (n.status = 'locked') desc, n.updated_at desc limit 1
$$;

-- Keep the fee columns on the lead (lists, filters, templates).
create or replace function private.refresh_lead_fee(p_lead_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    n public.lead_negotiations;
    num jsonb;
    v_status text;
    v_paid numeric := private.lead_paid(p_lead_id);
    v_last timestamptz;
    was text := coalesce(current_setting('app.lead_system_write', true), 'off');
begin
    n := private.lead_main_neg(p_lead_id);
    if n.id is not null then
        num := private.neg_numbers(n.id);
        v_status := case
            when n.status = 'locked' then 'final'
            when exists (select 1 from public.fee_discounts d where d.negotiation_id = n.id and d.status = 'pending') then 'discount_waiting'
            when (num ->> 'discount')::numeric > 0 then 'discount_given'
            else 'negotiating' end;
    end if;
    select max(p.paid_at) into v_last from public.fee_payments p
    where p.lead_id = p_lead_id and p.kind = 'payment' and p.voided_at is null;
    perform set_config('app.lead_system_write', 'on', true);
    update public.leads set fee_status = v_status, fee_full = (num ->> 'full')::numeric,
        fee_discount = (num ->> 'discount')::numeric, fee_final = (num ->> 'final')::numeric, fee_paid = v_paid,
        fee_due = case when n.id is null then null
                       else greatest((num ->> 'final')::numeric - private.lead_paid(p_lead_id, n.course_id), 0) end,
        fee_last_paid_at = v_last, fee_updated_at = now()
    where id = p_lead_id;
    perform set_config('app.lead_system_write', case when was = 'on' then 'on' else 'off' end, true);
end
$$;

-- A lead for fee work: visible, live, locked for the change.
create or replace function private.fee_lead(p_lead_id uuid)
returns public.leads
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    if not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = inst for update;
    if l.id is null or l.deleted_at is not null or l.merged_into is not null
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return l;
end
$$;

create or replace function private.stage_kind(p_stage uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select kind from public.pipeline_stages where id = p_stage
$$;

-- An open negotiation the person may work on (§3.9 7.4: only open leads, open negotiations).
create or replace function private.open_neg(p_neg uuid)
returns public.lead_negotiations
language plpgsql
security definer
set search_path = ''
as $$
declare
    n public.lead_negotiations;
    l public.leads;
begin
    if not public.can_use_fees() or not public.can_write() then
        raise exception 'Fee negotiation is turned off for you. Ask an admin.' using errcode = '42501';
    end if;
    select * into n from public.lead_negotiations where id = p_neg and institution_id = public.current_institution_id();
    if n.id is null then
        raise exception 'Fee talk not found.' using errcode = 'P0002';
    end if;
    l := private.fee_lead(n.lead_id);
    select * into n from public.lead_negotiations where id = p_neg for update;
    if n.status = 'locked' or private.stage_kind(l.stage_id) = 'won' then
        raise exception 'This lead is admitted: the fee is final now.' using errcode = '55000';
    end if;
    if private.stage_kind(l.stage_id) <> 'open' then
        raise exception 'This lead is closed. Reopen it to talk about the fee.' using errcode = '55000';
    end if;
    return n;
end
$$;

-- ---------------------------------------------------------------------------
-- The fee card (§3.9 7.3, §3.10 8.3)
-- ---------------------------------------------------------------------------

create or replace function public.lead_fee(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    cfg jsonb;
    kind text;
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    cfg := private.fee_cfg(inst);
    kind := private.stage_kind(l.stage_id);
    return jsonb_build_object(
        'enabled', public.fees_on(),
        'can_use', public.can_use_fees(),
        'can_edit', public.can_write() and public.can_edit_lead(inst, l.assigned_to),
        'can_take', public.can_take_payment(),
        'can_void', public.can_void_payment(),
        'can_change_final', private.can_change_final(inst),
        'limit', private.discount_limit(inst, auth.uid()),
        'stage_kind', kind,
        'reasons', coalesce(cfg -> 'reasons', '[]'),
        'reason_required', coalesce((cfg ->> 'reason_required')::boolean, true),
        'valid_days', coalesce((cfg ->> 'valid_days')::int, 7),
        'methods', coalesce(cfg -> 'payments' -> 'methods', '[]'),
        'college_receipt', coalesce(cfg -> 'payments' ->> 'college_receipt', 'optional'),
        'backdate_days', case when private.fee_admin(inst, auth.uid()) then 3650
                              else coalesce((cfg -> 'payments' ->> 'backdate_days')::int, 7) end,
        'paid', private.lead_paid(l.id),
        'due', l.fee_due,
        'courses', coalesce((
            select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'name_bn', c.name_bn,
                    'total', (private.course_fee_list(c.id) ->> 'total')::numeric, 'mine', c.id = any (l.course_ids))
                order by (c.id = any (l.course_ids)) desc, c.sort_order, c.name)
            from public.courses c
            where c.institution_id = inst and c.is_active
              and exists (select 1 from public.course_fees f where f.course_id = c.id and f.is_active)), '[]'),
        'negotiations', coalesce((
            select jsonb_agg(jsonb_build_object('id', n.id, 'course_id', n.course_id, 'course', c.name, 'course_bn', c.name_bn,
                    'status', n.status, 'started_at', n.started_at, 'locked_at', n.locked_at,
                    'numbers', private.neg_numbers(n.id),
                    'paid', private.lead_paid(l.id, n.course_id),
                    'list_changed', n.status = 'locked'
                        and (private.course_fee_list(n.course_id) ->> 'total')::numeric is distinct from n.list_total,
                    'discounts', coalesce((
                        select jsonb_agg(jsonb_build_object('id', d.id, 'fee_name', d.fee_name, 'kind', d.kind, 'value', d.value,
                                'amount', d.amount, 'percent_after', d.percent_after, 'reason', d.reason, 'note', d.note,
                                'status', case when d.status = 'approved' and not private.discount_active(d) and n.status = 'open'
                                               then 'expired' else d.status end,
                                'requested_by', rq.full_name, 'requested_at', d.requested_at,
                                'decided_by', dc.full_name, 'decided_at', d.decided_at, 'decision_note', d.decision_note,
                                'expires_at', d.expires_at,
                                'can_cancel', d.status in ('pending', 'approved') and n.status = 'open'
                                    and (d.requested_by = auth.uid() or private.discount_limit(inst, auth.uid()) >= d.percent_after))
                            order by d.requested_at)
                        from public.fee_discounts d
                        left join public.profiles rq on rq.id = d.requested_by
                        left join public.profiles dc on dc.id = d.decided_by
                        where d.negotiation_id = n.id), '[]'),
                    'events', coalesce((
                        select jsonb_agg(jsonb_build_object('id', e.id, 'kind', e.kind, 'amount', e.amount, 'note', e.note,
                                'by', p.full_name, 'at', e.created_at) order by e.created_at)
                        from public.negotiation_events e left join public.profiles p on p.id = e.created_by
                        where e.negotiation_id = n.id), '[]'))
                order by (n.status = 'locked') desc, n.updated_at desc)
            from public.lead_negotiations n join public.courses c on c.id = n.course_id
            where n.lead_id = l.id), '[]'),
        'payments', coalesce((
            select jsonb_agg(jsonb_build_object('id', p.id, 'kind', p.kind, 'receipt_no', p.receipt_no, 'amount', p.amount,
                    'method', p.method, 'txn_id', p.txn_id, 'college_receipt_no', p.college_receipt_no, 'paid_at', p.paid_at,
                    'note', p.note, 'received_by', rb.full_name, 'course', c.name, 'voided_at', p.voided_at,
                    'voided_by', vb.full_name, 'void_reason', p.void_reason)
                order by p.paid_at desc, p.created_at desc)
            from public.fee_payments p
            left join public.profiles rb on rb.id = p.received_by
            left join public.profiles vb on vb.id = p.voided_by
            left join public.courses c on c.id = p.course_id
            where p.lead_id = l.id), '[]'));
end
$$;

-- ---------------------------------------------------------------------------
-- Fee talk (§3.9 7.3–7.4)
-- ---------------------------------------------------------------------------

create or replace function public.start_negotiation(p_lead_id uuid, p_course_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    c public.courses;
    v_id uuid;
    stage_key text;
    interested uuid;
begin
    if not public.can_use_fees() or not public.can_write() then
        raise exception 'Fee negotiation is turned off for you. Ask an admin.' using errcode = '42501';
    end if;
    l := private.fee_lead(p_lead_id);
    if not public.can_edit_lead(inst, l.assigned_to) then
        raise exception 'You can''t change this lead.' using errcode = '42501';
    end if;
    if private.stage_kind(l.stage_id) = 'won' then
        raise exception 'This lead is admitted: the fee is final now.' using errcode = '55000';
    end if;
    if private.stage_kind(l.stage_id) <> 'open' then
        raise exception 'This lead is closed. Reopen it to talk about the fee.' using errcode = '55000';
    end if;
    select * into c from public.courses where id = p_course_id and institution_id = inst and is_active;
    if c.id is null then
        raise exception 'Please choose a course.' using errcode = '22023';
    end if;
    if not exists (select 1 from public.course_fees f where f.course_id = c.id and f.is_active) then
        raise exception 'There is no fee list for %. Add it in Settings → Courses first.', c.name using errcode = '55000';
    end if;
    select id into v_id from public.lead_negotiations where lead_id = l.id and course_id = c.id;
    if v_id is not null then
        return v_id;
    end if;
    insert into public.lead_negotiations (institution_id, lead_id, course_id, started_by)
    values (inst, l.id, c.id, auth.uid()) returning id into v_id;
    -- the course joins the lead; New / Contacted move forward to Interested
    select st.key into stage_key from public.pipeline_stages st where st.id = l.stage_id;
    select st.id into interested from public.pipeline_stages st
    where st.institution_id = inst and st.key = 'interested' and st.is_active and st.kind = 'open';
    perform set_config('app.pipeline_action', 'on', true);
    perform set_config('app.stage_note', 'Fee talk started', true);
    update public.leads set course_ids = case when c.id = any (course_ids) then course_ids else course_ids || c.id end,
        stage_id = case when stage_key in ('new', 'contacted') and interested is not null then interested else stage_id end
    where id = l.id;
    perform set_config('app.stage_note', '', true);
    perform set_config('app.pipeline_action', 'off', true);
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'negotiation_started', jsonb_build_object('course_id', c.id, 'course', c.name));
    perform private.refresh_lead_fee(l.id);
    return v_id;
end
$$;

create or replace function public.add_negotiation_event(p_neg_id uuid, p_kind text, p_amount numeric, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    n public.lead_negotiations := private.open_neg(p_neg_id);
    v_note text := nullif(left(btrim(coalesce(p_note, '')), 500), '');
begin
    if p_kind not in ('quoted', 'lead_asked', 'offer', 'note') then
        raise exception 'Unknown kind.' using errcode = '22023';
    end if;
    if p_amount is not null and p_amount < 0 then
        raise exception 'The amount cannot be negative.' using errcode = '22023';
    end if;
    if p_kind = 'note' and v_note is null or p_kind <> 'note' and p_amount is null then
        raise exception 'Please type the amount or a note.' using errcode = '22023';
    end if;
    insert into public.negotiation_events (institution_id, negotiation_id, lead_id, kind, amount, note, created_by)
    values (n.institution_id, n.id, n.lead_id, p_kind, case when p_kind = 'note' then null else p_amount end, v_note, auth.uid());
    update public.lead_negotiations set updated_at = now() where id = n.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (n.institution_id, n.lead_id, auth.uid(), 'negotiation_event',
        jsonb_build_object('kind', p_kind, 'amount', p_amount, 'note', v_note));
end
$$;

-- p: {fee_id?, kind: amount|percent, value, reason?, note?}
create or replace function public.request_discount(p_neg_id uuid, p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    n public.lead_negotiations := private.open_neg(p_neg_id);
    inst uuid := n.institution_id;
    l public.leads;
    cfg jsonb := private.fee_cfg(inst);
    c public.courses;
    f public.course_fees;
    v_kind text := coalesce(p ->> 'kind', 'amount');
    v_value numeric := (p ->> 'value')::numeric;
    v_reason text := nullif(left(btrim(coalesce(p ->> 'reason', '')), 60), '');
    v_note text := nullif(left(btrim(coalesce(p ->> 'note', '')), 500), '');
    num jsonb := private.neg_numbers(n.id);
    v_full numeric := (num ->> 'full')::numeric;
    v_base numeric;
    v_amount numeric;
    v_active numeric;
    v_after numeric;
    v_limit numeric := private.discount_limit(inst, auth.uid());
    v_status text;
    v_days int := coalesce((cfg ->> 'valid_days')::int, 7);
    v_id uuid;
    by_name text := coalesce((select full_name from public.profiles where id = auth.uid()), '—');
    who uuid;
begin
    select * into l from public.leads where id = n.lead_id;
    select * into c from public.courses where id = n.course_id;
    if v_kind not in ('amount', 'percent') then
        raise exception 'Unknown kind.' using errcode = '22023';
    end if;
    if v_value is null or v_value <= 0 then
        raise exception 'Please type the discount.' using errcode = '22023';
    end if;
    if v_kind = 'percent' and v_value > 100 then
        raise exception 'A discount cannot be more than 100%%.' using errcode = '22023';
    end if;
    if v_reason is null and coalesce((cfg ->> 'reason_required')::boolean, true) then
        raise exception 'Please choose a reason.' using errcode = '22023';
    end if;
    if p ->> 'fee_id' is not null then
        select * into f from public.course_fees where id = (p ->> 'fee_id')::uuid and course_id = n.course_id and is_active;
        if f.id is null then
            raise exception 'This fee is not on the course''s list.' using errcode = '22023';
        end if;
        v_base := f.amount;
    else
        v_base := v_full;
    end if;
    v_amount := round(case when v_kind = 'percent' then v_base * v_value / 100 else v_value end, 0);
    if v_amount <= 0 then
        raise exception 'Please type the discount.' using errcode = '22023';
    end if;
    if v_amount > v_base then
        raise exception 'The discount is more than the fee (৳%).', v_base using errcode = '22023';
    end if;
    select coalesce(sum(d.amount), 0) into v_active from public.fee_discounts d
    where d.negotiation_id = n.id and (private.discount_active(d) or d.status = 'pending');
    if v_active + v_amount > v_full then
        raise exception 'All discounts together would be more than the full fee (৳%).', v_full using errcode = '22023';
    end if;
    v_after := case when v_full > 0 then round((v_active + v_amount) * 100 / v_full, 2) else 100 end;
    v_status := case when v_limit >= v_after then 'approved' else 'pending' end;
    insert into public.fee_discounts (institution_id, negotiation_id, lead_id, course_id, fee_id, fee_name, kind, value, amount,
        percent_after, reason, note, status, requested_by, decided_by, decided_at, expires_at)
    values (inst, n.id, n.lead_id, n.course_id, f.id, f.name, v_kind, v_value, v_amount, v_after, v_reason, v_note, v_status,
        auth.uid(), case when v_status = 'approved' then auth.uid() end, case when v_status = 'approved' then now() end,
        case when v_status = 'approved' and v_days > 0 then now() + make_interval(days => v_days) end)
    returning id into v_id;
    update public.lead_negotiations set updated_at = now() where id = n.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, n.lead_id, auth.uid(), case when v_status = 'approved' then 'discount_approved' else 'discount_requested' end,
        jsonb_build_object('discount_id', v_id, 'amount', v_amount, 'fee', coalesce(f.name, 'whole fee'), 'course', c.name,
                           'percent_after', v_after, 'reason', v_reason, 'note', v_note));
    perform private.refresh_lead_fee(n.lead_id);
    if v_status = 'pending' then
        -- "💰 Discount request" to the owner's Team Lead and everyone whose limit covers it
        for who in
            select distinct m.user_id from public.memberships m
            where m.institution_id = inst and m.status = 'active' and m.user_id <> auth.uid()
              and (m.user_id = (select t.team_lead_id from public.memberships t
                                where t.institution_id = inst and t.user_id = l.assigned_to)
                   or private.discount_limit(inst, m.user_id) >= v_after
                      and (private.fee_admin(inst, m.user_id)
                           or exists (select 1 from private.member_role(inst, m.user_id) r
                                      where 'discounts.approve' = any (r.permissions) or 'discounts.approve_limited' = any (r.permissions))))
        loop
            perform private.notify_i18n(inst, who, 'discount',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '💰 Discount request: ' || l.name,
                        'body', '৳' || v_amount || ' off ' || coalesce(f.name, 'the whole fee') || ' · ' || c.name
                                || coalesce(' · ' || v_reason, '') || ' · by ' || by_name),
                    'bn', jsonb_build_object('title', '💰 ছাড়ের অনুরোধ: ' || l.name,
                        'body', '৳' || v_amount || ' ছাড় · ' || coalesce(f.name, 'পুরো ফি') || ' · ' || c.name
                                || coalesce(' · ' || v_reason, '') || ' · ' || by_name)),
                jsonb_build_object('lead_id', l.id, 'route', '/discounts', 'discount_id', v_id), 'discount:' || v_id, false);
        end loop;
    end if;
    return jsonb_build_object('id', v_id, 'status', v_status, 'amount', v_amount, 'percent_after', v_after, 'limit', v_limit);
end
$$;

create or replace function public.decide_discount(p_id uuid, p_approve boolean, p_note text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    d public.fee_discounts;
    n public.lead_negotiations;
    l public.leads;
    v_limit numeric := private.discount_limit(inst, auth.uid());
    v_days int := coalesce((private.fee_cfg(inst) ->> 'valid_days')::int, 7);
    v_note text := nullif(left(btrim(coalesce(p_note, '')), 500), '');
    by_name text := coalesce((select full_name from public.profiles where id = auth.uid()), '—');
begin
    select * into d from public.fee_discounts where id = p_id and institution_id = inst;
    if d.id is null then
        raise exception 'Discount not found.' using errcode = 'P0002';
    end if;
    n := private.open_neg(d.negotiation_id);
    select * into d from public.fee_discounts where id = p_id for update;
    if d.status <> 'pending' then
        raise exception 'This request was already answered.' using errcode = '55000';
    end if;
    if p_approve and v_limit < d.percent_after then
        raise exception 'You may approve discounts up to %%% of the course fee.', v_limit using errcode = '42501';
    end if;
    if not p_approve and v_limit <= 0 then
        raise exception 'You can''t answer discount requests.' using errcode = '42501';
    end if;
    update public.fee_discounts set status = case when p_approve then 'approved' else 'rejected' end,
        decided_by = auth.uid(), decided_at = now(), decision_note = v_note,
        expires_at = case when p_approve and v_days > 0 then now() + make_interval(days => v_days) end
    where id = d.id;
    update public.lead_negotiations set updated_at = now() where id = n.id;
    select * into l from public.leads where id = d.lead_id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, d.lead_id, auth.uid(), case when p_approve then 'discount_approved' else 'discount_rejected' end,
        jsonb_build_object('discount_id', d.id, 'amount', d.amount, 'fee', coalesce(d.fee_name, 'whole fee'), 'note', v_note));
    perform private.refresh_lead_fee(d.lead_id);
    if d.requested_by is not null and d.requested_by <> auth.uid() then
        perform private.notify_i18n(inst, d.requested_by, 'discount',
            jsonb_build_object(
                'en', jsonb_build_object('title', case when p_approve then '✅ Discount approved: ' else '✕ Discount not approved: ' end || l.name,
                    'body', '৳' || d.amount || ' · by ' || by_name || coalesce(' · ' || v_note, '')),
                'bn', jsonb_build_object('title', case when p_approve then '✅ ছাড় অনুমোদিত: ' else '✕ ছাড় অনুমোদন হয়নি: ' end || l.name,
                    'body', '৳' || d.amount || ' · ' || by_name || coalesce(' · ' || v_note, ''))),
            jsonb_build_object('lead_id', l.id), 'discount-answer:' || d.id, false);
    end if;
end
$$;

create or replace function public.cancel_discount(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    d public.fee_discounts;
    n public.lead_negotiations;
begin
    select * into d from public.fee_discounts where id = p_id and institution_id = inst;
    if d.id is null then
        raise exception 'Discount not found.' using errcode = 'P0002';
    end if;
    n := private.open_neg(d.negotiation_id);
    select * into d from public.fee_discounts where id = p_id for update;
    if d.status not in ('pending', 'approved') then
        raise exception 'This discount is already closed.' using errcode = '55000';
    end if;
    if d.requested_by is distinct from auth.uid() and private.discount_limit(inst, auth.uid()) < d.percent_after then
        raise exception 'Only the person who asked, or someone who may approve it, can take it back.' using errcode = '42501';
    end if;
    update public.fee_discounts set status = 'cancelled', decided_by = auth.uid(), decided_at = now() where id = d.id;
    update public.lead_negotiations set updated_at = now() where id = n.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, d.lead_id, auth.uid(), 'discount_cancelled',
        jsonb_build_object('discount_id', d.id, 'amount', d.amount, 'fee', coalesce(d.fee_name, 'whole fee')));
    perform private.refresh_lead_fee(d.lead_id);
end
$$;

-- The discount requests screen (§3.9 7.5).
create or replace function public.discount_queue()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_limit numeric := private.discount_limit(inst, auth.uid());
begin
    if not public.can_use_fees() then
        raise exception 'Fee negotiation is turned off for you. Ask an admin.' using errcode = '42501';
    end if;
    return jsonb_build_object('limit', v_limit, 'rows', coalesce((
        select jsonb_agg(jsonb_build_object('id', d.id, 'lead_id', l.id, 'lead', l.name, 'fee_name', d.fee_name,
                'amount', d.amount, 'kind', d.kind, 'value', d.value, 'percent_after', d.percent_after,
                'course', c.name, 'course_bn', c.name_bn, 'full', (private.neg_numbers(d.negotiation_id) ->> 'full')::numeric,
                'reason', d.reason, 'note', d.note, 'by', p.full_name, 'at', d.requested_at, 'mine', d.requested_by = auth.uid(),
                'can_approve', v_limit >= d.percent_after and public.can_write(),
                'can_reject', v_limit > 0 and public.can_write())
            order by d.requested_at)
        from public.fee_discounts d
        join public.leads l on l.id = d.lead_id
        join public.courses c on c.id = d.course_id
        left join public.profiles p on p.id = d.requested_by
        where d.institution_id = inst and d.status = 'pending' and l.deleted_at is null and l.merged_into is null
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)), '[]'));
end
$$;

-- The badge: requests the person could answer, not their own.
create or replace function public.discounts_to_answer()
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select case when not public.can_use_fees() then 0 else (
        select count(*)::int from public.fee_discounts d join public.leads l on l.id = d.lead_id
        where d.institution_id = public.current_institution_id() and d.status = 'pending'
          and d.requested_by is distinct from auth.uid()
          and private.discount_limit(d.institution_id, auth.uid()) >= d.percent_after
          and l.deleted_at is null and l.merged_into is null
          and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at))
    end
$$;

-- ---------------------------------------------------------------------------
-- The fee lock at admission (§3.9 7.4) and the least payment to admit (§3.10 8.1)
-- ---------------------------------------------------------------------------

create or replace function private.leads_fee_min_to_admit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_min numeric;
begin
    if old.admitted_at is null and new.admitted_at is not null and private.module_enabled(new.institution_id, 'fees') then
        v_min := coalesce((private.fee_cfg(new.institution_id) -> 'payments' ->> 'min_to_admit')::numeric, 0);
        if v_min > 0 and private.lead_paid(new.id) < v_min then
            raise exception 'At least ৳% must be paid before admission (paid ৳%).', v_min, private.lead_paid(new.id)
                using errcode = '55000';
        end if;
    end if;
    return new;
end
$$;
create trigger leads_3_fee_min_to_admit before update of admitted_at on public.leads
    for each row execute function private.leads_fee_min_to_admit();

create or replace function private.leads_fee_on_admission()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    n public.lead_negotiations;
    lst jsonb;
    v_disc numeric;
begin
    if new.admitted_at is not null and new.admitted_course_id is not null then
        -- other negotiations of this lead stay as they were; the admitted course's one is locked
        update public.lead_negotiations set status = 'open', final_total = null, list_total = null, list_items = null,
            locked_at = null
        where lead_id = new.id and status = 'locked' and course_id <> new.admitted_course_id;
        select * into n from public.lead_negotiations where lead_id = new.id and course_id = new.admitted_course_id;
        lst := private.course_fee_list(new.admitted_course_id);
        if n.id is null then
            insert into public.lead_negotiations (institution_id, lead_id, course_id, started_by)
            values (new.institution_id, new.id, new.admitted_course_id, auth.uid()) returning * into n;
        end if;
        update public.fee_discounts set status = 'cancelled', decided_at = now(), decision_note = 'Admitted before an answer'
        where negotiation_id = n.id and status = 'pending';
        update public.fee_discounts set status = 'cancelled', decided_at = now(), decision_note = 'Ran out before admission'
        where negotiation_id = n.id and status = 'approved' and expires_at is not null and expires_at <= now();
        update public.fee_discounts set expires_at = null where negotiation_id = n.id and status = 'approved';
        select coalesce(sum(amount), 0) into v_disc from public.fee_discounts where negotiation_id = n.id and status = 'approved';
        update public.lead_negotiations set status = 'locked', locked_at = now(), list_items = lst -> 'items',
            list_total = (lst ->> 'total')::numeric,
            final_total = greatest((lst ->> 'total')::numeric - v_disc, 0)
        where id = n.id;
    else
        -- cancelled / undone admission: back to open, snapshot dropped
        update public.lead_negotiations set status = 'open', final_total = null, list_total = null, list_items = null,
            locked_at = null
        where lead_id = new.id and status = 'locked';
    end if;
    perform private.refresh_lead_fee(new.id);
    return null;
end
$$;
create trigger leads_9_fee_on_admission after update of admitted_at, admitted_course_id on public.leads
    for each row when (old.admitted_at is distinct from new.admitted_at or old.admitted_course_id is distinct from new.admitted_course_id)
    execute function private.leads_fee_on_admission();

-- Course fee list changes refresh the open fee talks of that course.
create or replace function private.course_fees_refresh()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_lead uuid;
begin
    for v_lead in
        select distinct n.lead_id from public.lead_negotiations n
        where n.course_id = coalesce(new.course_id, old.course_id) and n.status = 'open'
    loop
        perform private.refresh_lead_fee(v_lead);
    end loop;
    return null;
end
$$;
create trigger course_fees_refresh after insert or update or delete on public.course_fees
    for each row execute function private.course_fees_refresh();

-- §3.9 7.6: change an admitted student's fee.
create or replace function public.set_final_fee(p_lead_id uuid, p_final numeric, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    n public.lead_negotiations;
    v_reason text := nullif(left(btrim(coalesce(p_reason, '')), 300), '');
    v_paid numeric;
begin
    if not public.module_on('fees') or not private.can_change_final(inst) then
        raise exception 'You can''t change the fee.' using errcode = '42501';
    end if;
    l := private.fee_lead(p_lead_id);
    select * into n from public.lead_negotiations where lead_id = l.id and status = 'locked' for update;
    if l.admitted_at is null or n.id is null then
        raise exception 'Only an admitted student''s fee can be changed.' using errcode = '55000';
    end if;
    if v_reason is null then
        raise exception 'Please write why.' using errcode = '22023';
    end if;
    if p_final is null or p_final < 0 or p_final > n.list_total then
        raise exception 'The final fee must be between ৳0 and ৳%.', n.list_total using errcode = '22023';
    end if;
    v_paid := private.lead_paid(l.id, n.course_id);
    if p_final < v_paid then
        raise exception 'More than that is already paid (৳%). Refund first.', v_paid using errcode = '55000';
    end if;
    update public.lead_negotiations set final_total = p_final where id = n.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'final_fee_changed', jsonb_build_object('from', n.final_total, 'to', p_final,
        'discount_from', n.list_total - n.final_total, 'discount_to', n.list_total - p_final, 'reason', v_reason));
    perform private.refresh_lead_fee(l.id);
    return jsonb_build_object('final', p_final, 'paid', v_paid, 'due', p_final - v_paid);
end
$$;

-- §3.9 7.7: put an admitted student on the course's current fee list, keeping the discount amount.
create or replace function public.fee_apply_course_list(p_lead_id uuid, p_reason text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    n public.lead_negotiations;
    lst jsonb;
    v_final numeric;
    v_paid numeric;
    v_reason text := coalesce(nullif(left(btrim(coalesce(p_reason, '')), 300), ''), 'the course''s new fee list');
begin
    if not public.module_on('fees') or not private.can_change_final(inst) then
        raise exception 'You can''t change the fee.' using errcode = '42501';
    end if;
    l := private.fee_lead(p_lead_id);
    select * into n from public.lead_negotiations where lead_id = l.id and status = 'locked' for update;
    if l.admitted_at is null or n.id is null then
        raise exception 'Only an admitted student''s fee can be changed.' using errcode = '55000';
    end if;
    lst := private.course_fee_list(n.course_id);
    v_final := greatest((lst ->> 'total')::numeric - (n.list_total - n.final_total), 0);
    v_paid := private.lead_paid(l.id, n.course_id);
    if v_final < v_paid then
        raise exception 'More than the new fee is already paid (৳%). Refund first.', v_paid using errcode = '55000';
    end if;
    update public.lead_negotiations set list_items = lst -> 'items', list_total = (lst ->> 'total')::numeric,
        final_total = v_final where id = n.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'final_fee_changed', jsonb_build_object('from', n.final_total, 'to', v_final,
        'list_from', n.list_total, 'list_to', (lst ->> 'total')::numeric, 'reason', v_reason));
    perform private.refresh_lead_fee(l.id);
    return jsonb_build_object('full', (lst ->> 'total')::numeric, 'final', v_final, 'paid', v_paid);
end
$$;

-- ---------------------------------------------------------------------------
-- Payments, receipts, voids, refunds (§3.10 8.2–8.4)
-- ---------------------------------------------------------------------------

-- RCP-2026-00001 / RFD-2026-00001: one series per kind and local year.
create or replace function private.next_receipt(p_institution_id uuid, p_kind text, p_at timestamptz)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    tz text := coalesce((select time_zone from public.institutions where id = p_institution_id), 'Asia/Dhaka');
    y integer := extract(year from p_at at time zone tz)::int;
    v bigint;
    v_prefix text := case when p_kind = 'refund' then 'RFD'
                          else coalesce(nullif(btrim(private.setting(p_institution_id, 'receipt_prefix') #>> '{}'), ''), 'RCP') end;
begin
    insert into public.receipt_counters as rc (institution_id, kind, year, last) values (p_institution_id, p_kind, y, 1)
    on conflict (institution_id, kind, year) do update set last = rc.last + 1
    returning last into v;
    return v_prefix || '-' || y || '-' || lpad(v::text, 5, '0');
end
$$;

create or replace function private.method_needs_txn(p_institution_id uuid, p_method text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select (m ->> 'txn')::boolean from jsonb_array_elements(coalesce(private.fee_cfg(p_institution_id) -> 'payments' -> 'methods', '[]')) m
    where lower(m ->> 'name') = lower(btrim(p_method)) limit 1
$$;

-- p: {amount, method, txn_id?, paid_at?, note?, college_receipt_no?, course_id?}
create or replace function public.record_payment(p_lead_id uuid, p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    cfg jsonb := private.fee_cfg(inst);
    l public.leads;
    kind text;
    v_course uuid;
    n public.lead_negotiations;
    v_amount numeric := (p ->> 'amount')::numeric;
    v_method text := nullif(btrim(coalesce(p ->> 'method', '')), '');
    v_txn text := nullif(left(btrim(coalesce(p ->> 'txn_id', '')), 60), '');
    v_college text := nullif(left(btrim(coalesce(p ->> 'college_receipt_no', '')), 40), '');
    v_note text := nullif(left(btrim(coalesce(p ->> 'note', '')), 500), '');
    v_at timestamptz := coalesce((p ->> 'paid_at')::timestamptz, now());
    v_mode text := coalesce(cfg -> 'payments' ->> 'college_receipt', 'optional');
    v_back int := coalesce((cfg -> 'payments' ->> 'backdate_days')::int, 7);
    v_txn_needed boolean;
    v_due numeric;
    v_other text;
    v_no text;
    v_id uuid;
    tz text;
begin
    if not public.can_take_payment() then
        raise exception 'You can''t take payments.' using errcode = '42501';
    end if;
    l := private.fee_lead(p_lead_id);
    kind := private.stage_kind(l.stage_id);
    if kind not in ('open', 'won') then
        raise exception 'This lead is closed. Payments are taken from open leads and admitted students.' using errcode = '55000';
    end if;
    -- the course: the admitted one, else the one asked for, else the lead's latest fee talk
    v_course := coalesce(l.admitted_course_id, (p ->> 'course_id')::uuid, (private.lead_main_neg(l.id)).course_id);
    if v_course is null then
        raise exception 'Start the fee talk for a course first.' using errcode = '55000';
    end if;
    if not exists (select 1 from public.course_fees f where f.course_id = v_course and f.is_active)
       and not exists (select 1 from public.lead_negotiations x where x.lead_id = l.id and x.course_id = v_course and x.status = 'locked') then
        raise exception 'This course has no fee list. Add it in Settings → Courses first.' using errcode = '55000';
    end if;
    select * into n from public.lead_negotiations where lead_id = l.id and course_id = v_course;
    if n.id is null then
        insert into public.lead_negotiations (institution_id, lead_id, course_id, started_by)
        values (inst, l.id, v_course, auth.uid()) returning * into n;
    end if;
    if v_amount is null or v_amount <= 0 then
        raise exception 'Please type the amount.' using errcode = '22023';
    end if;
    if v_method is null then
        raise exception 'Please choose how it was paid.' using errcode = '22023';
    end if;
    v_txn_needed := private.method_needs_txn(inst, v_method);
    if v_txn_needed is null then
        raise exception 'Unknown payment method: %.', v_method using errcode = '22023';
    end if;
    if v_txn_needed and v_txn is null then
        raise exception 'Please type the transaction ID for %.', v_method using errcode = '22023';
    end if;
    if v_mode = 'required' and v_college is null then
        raise exception 'Please type the college receipt no.' using errcode = '22023';
    end if;
    if v_mode = 'hide' then
        v_college := null;
    end if;
    if v_college is not null then
        select receipt_no into v_other from public.fee_payments
        where institution_id = inst and voided_at is null and lower(btrim(college_receipt_no)) = lower(v_college);
        if v_other is not null then
            raise exception 'College receipt no. % is already on %.', v_college, v_other using errcode = '23505';
        end if;
    end if;
    if v_at > now() + interval '5 minutes' then
        raise exception 'The payment date cannot be in the future.' using errcode = '22023';
    end if;
    tz := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    if (v_at at time zone tz)::date < (now() at time zone tz)::date - v_back and not private.fee_admin(inst, auth.uid()) then
        raise exception 'Only admins can enter a payment older than % days.', v_back using errcode = '42501';
    end if;
    v_due := (private.neg_numbers(n.id) ->> 'final')::numeric - private.lead_paid(l.id, v_course);
    if v_amount > v_due then
        raise exception 'That is more than the amount due (৳%).', greatest(v_due, 0) using errcode = '22023';
    end if;
    v_no := private.next_receipt(inst, 'payment', v_at);
    insert into public.fee_payments (institution_id, lead_id, course_id, kind, receipt_no, amount, method, txn_id,
        college_receipt_no, paid_at, note, received_by)
    values (inst, l.id, v_course, 'payment', v_no, v_amount, v_method, v_txn, v_college, v_at, v_note, auth.uid())
    returning id into v_id;
    update public.lead_negotiations set updated_at = now() where id = n.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'payment_received', jsonb_build_object('payment_id', v_id, 'receipt_no', v_no,
        'amount', v_amount, 'method', v_method, 'txn_id', v_txn, 'college_receipt_no', v_college));
    perform private.refresh_lead_fee(l.id);
    return jsonb_build_object('id', v_id, 'receipt_no', v_no, 'due', v_due - v_amount);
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

create or replace function public.set_college_receipt(p_id uuid, p_no text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    pay public.fee_payments;
    v_no text := nullif(left(btrim(coalesce(p_no, '')), 40), '');
    v_other text;
begin
    if not (public.can_take_payment() or public.can_void_payment()) then
        raise exception 'You can''t change payments.' using errcode = '42501';
    end if;
    select * into pay from public.fee_payments where id = p_id and institution_id = inst;
    if pay.id is null then
        raise exception 'Payment not found.' using errcode = 'P0002';
    end if;
    perform private.fee_lead(pay.lead_id);
    if pay.voided_at is not null then
        raise exception 'This payment is void.' using errcode = '55000';
    end if;
    if v_no is not null then
        select receipt_no into v_other from public.fee_payments
        where institution_id = inst and voided_at is null and id <> pay.id and lower(btrim(college_receipt_no)) = lower(v_no);
        if v_other is not null then
            raise exception 'College receipt no. % is already on %.', v_no, v_other using errcode = '23505';
        end if;
    end if;
    update public.fee_payments set college_receipt_no = v_no where id = pay.id;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, pay.lead_id, auth.uid(), 'college_receipt_set', jsonb_build_object('payment_id', pay.id,
        'receipt_no', pay.receipt_no, 'from', pay.college_receipt_no, 'to', v_no));
end
$$;

-- p: {amount, method, reason, txn_id?}. Money goes back only when the lead is no longer admitted.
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
begin
    if not public.can_void_payment() then
        raise exception 'You can''t give refunds.' using errcode = '42501';
    end if;
    l := private.fee_lead(p_lead_id);
    if private.stage_kind(l.stage_id) = 'won' then
        raise exception 'The student is still admitted. Cancel the admission first, or void a wrong payment.' using errcode = '55000';
    end if;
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
    if v_method is null then
        raise exception 'Please choose how it was returned.' using errcode = '22023';
    end if;
    if v_reason is null then
        raise exception 'Please write why.' using errcode = '22023';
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

-- The text receipt (§3.10 8.5): what the share sheet and the print page show.
create or replace function public.payment_receipt(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    pay public.fee_payments;
    l public.leads;
    cfg jsonb := private.fee_cfg(inst);
    brand jsonb := coalesce(private.setting(inst, 'message_templates') -> 'institute', '{}');
    n public.lead_negotiations;
    v_paid numeric;
begin
    select * into pay from public.fee_payments where id = p_id and institution_id = inst;
    if pay.id is null then
        raise exception 'Payment not found.' using errcode = 'P0002';
    end if;
    select * into l from public.leads where id = pay.lead_id;
    if not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Payment not found.' using errcode = 'P0002';
    end if;
    select * into n from public.lead_negotiations where lead_id = l.id and course_id = pay.course_id;
    -- as of this receipt: this and earlier live payments
    select coalesce(sum(case when x.kind = 'payment' then x.amount else -x.amount end), 0) into v_paid
    from public.fee_payments x
    where x.lead_id = l.id and x.voided_at is null and (x.paid_at, x.created_at) <= (pay.paid_at, pay.created_at);
    return jsonb_build_object(
        'fields', coalesce(cfg -> 'payments' -> 'fields', '[]'),
        'footer', coalesce(cfg -> 'payments' ->> 'footer', 'Thank you.'),
        'institute', coalesce(nullif(brand ->> 'name', ''), (select name from public.institutions where id = inst)),
        'address', brand ->> 'address', 'phone', brand ->> 'phone',
        'kind', pay.kind, 'receipt_no', pay.receipt_no, 'void', pay.voided_at is not null, 'void_reason', pay.void_reason,
        'paid_at', pay.paid_at, 'student', l.name, 'student_ref', l.student_ref,
        'course', (select name from public.courses where id = pay.course_id),
        'batch', (select name from public.batches where id = l.admitted_batch_id),
        'amount', pay.amount, 'method', pay.method, 'txn_id', pay.txn_id, 'college_receipt_no', pay.college_receipt_no,
        'note', pay.note, 'received_by', (select full_name from public.profiles where id = pay.received_by),
        'total', case when n.id is not null then (private.neg_numbers(n.id) ->> 'final')::numeric end,
        'paid_so_far', v_paid,
        'due', case when n.id is not null then greatest((private.neg_numbers(n.id) ->> 'final')::numeric - v_paid, 0) end);
end
$$;

-- ---------------------------------------------------------------------------
-- Cron: approved discounts that ran out (§3.9 7.4)
-- ---------------------------------------------------------------------------

create or replace function private.fee_discounts_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    d record;
    k integer := 0;
begin
    for d in
        select x.*, l.name as lead_name, c.name as course_name from public.fee_discounts x
        join public.lead_negotiations n on n.id = x.negotiation_id and n.status = 'open'
        join public.leads l on l.id = x.lead_id
        join public.courses c on c.id = x.course_id
        where x.status = 'approved' and not x.expiry_told and x.expires_at <= now() and x.expires_at > now() - interval '1 day'
        for update of x skip locked
    loop
        update public.fee_discounts set expiry_told = true where id = d.id;
        perform private.refresh_lead_fee(d.lead_id);
        if d.requested_by is not null then
            perform private.notify_i18n(d.institution_id, d.requested_by, 'discount',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '⌛ Discount ran out: ' || d.lead_name,
                        'body', '৳' || d.amount || ' off ' || coalesce(d.fee_name, 'the whole fee') || ' is no longer valid. Ask again if needed.'),
                    'bn', jsonb_build_object('title', '⌛ ছাড়ের মেয়াদ শেষ: ' || d.lead_name,
                        'body', '৳' || d.amount || ' ছাড় (' || coalesce(d.fee_name, 'পুরো ফি') || ') আর নেই। দরকার হলে আবার চান।')),
                jsonb_build_object('lead_id', d.lead_id), 'discount-expired:' || d.id, false);
        end if;
        k := k + 1;
    end loop;
    -- older ones are only marked
    update public.fee_discounts set expiry_told = true
    where status = 'approved' and not expiry_told and expires_at <= now() - interval '1 day';
    return k;
end
$$;

do $$
begin
    if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
        create extension if not exists pg_cron;
        perform cron.schedule('fee-discounts', '*/15 * * * *', 'select private.fee_discounts_tick()');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.fees_on(), public.can_use_fees(), public.can_take_payment(), public.can_void_payment(),
    public.lead_fee(uuid), public.start_negotiation(uuid, uuid), public.add_negotiation_event(uuid, text, numeric, text),
    public.request_discount(uuid, jsonb), public.decide_discount(uuid, boolean, text), public.cancel_discount(uuid),
    public.discount_queue(), public.discounts_to_answer(), public.set_final_fee(uuid, numeric, text),
    public.fee_apply_course_list(uuid, text), public.record_payment(uuid, jsonb), public.void_payment(uuid, text),
    public.set_college_receipt(uuid, text), public.record_refund(uuid, jsonb), public.payment_receipt(uuid)
    from public, anon;
grant execute on function public.fees_on(), public.can_use_fees(), public.can_take_payment(), public.can_void_payment(),
    public.lead_fee(uuid), public.start_negotiation(uuid, uuid), public.add_negotiation_event(uuid, text, numeric, text),
    public.request_discount(uuid, jsonb), public.decide_discount(uuid, boolean, text), public.cancel_discount(uuid),
    public.discount_queue(), public.discounts_to_answer(), public.set_final_fee(uuid, numeric, text),
    public.fee_apply_course_list(uuid, text), public.record_payment(uuid, jsonb), public.void_payment(uuid, text),
    public.set_college_receipt(uuid, text), public.record_refund(uuid, jsonb), public.payment_receipt(uuid)
    to authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
