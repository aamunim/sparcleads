-- 3-F5b: concession types defined by the institution (§3.17, mockup #100), including the sibling
-- concession. A concession is given as a discount on the lead's fee talk, so limits and approval
-- flows (§3.14) apply as for any discount. D158–D159.

create table public.concession_types (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    key text not null check (key ~ '^[a-z0-9_]{1,30}$'),
    label_en text not null check (length(btrim(label_en)) between 1 and 60),
    label_bn text check (length(label_bn) <= 60),
    -- percent of the fee, or a fixed amount
    basis text not null check (basis in ('percent', 'fixed')),
    value numeric(12, 2) not null check (value > 0),
    max_amount numeric(12, 2) check (max_amount > 0),
    -- on one fee of the course's list by its name (e.g. "Admission fee"); null: the whole fee
    fee_name text check (length(fee_name) <= 60),
    -- the courses it is for; empty: all
    course_ids uuid[] not null default '{}',
    eligibility_note text check (length(eligibility_note) <= 200),
    -- a paper the lead must have given first (Required papers, §3.7)
    paper_id uuid references public.admission_papers (id) on delete set null,
    -- best_only: never with another concession; additive: with others, all together up to cap_percent
    stacking text not null default 'additive' check (stacking in ('best_only', 'additive')),
    cap_percent numeric(5, 2) check (cap_percent > 0 and cap_percent <= 100),
    -- offered first when it fits: sibling = the lead has an admitted brother or sister
    suggest text check (suggest in ('sibling')),
    valid_from date,
    valid_to date check (valid_to >= valid_from),
    active boolean not null default false,
    sort_order integer not null default 0,
    updated_at timestamptz not null default now(),
    check (basis <> 'percent' or value <= 100),
    unique (institution_id, key)
);

alter table public.concession_types enable row level security;
create policy concession_types_select on public.concession_types for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
revoke all on public.concession_types from anon, authenticated;
grant select on public.concession_types to authenticated;

alter table public.fee_discounts add column concession_type_id uuid references public.concession_types (id) on delete set null;
create index fee_discounts_concession_idx on public.fee_discounts (institution_id, concession_type_id);

-- The pack's types, switched off for the admin to edit or turn on (§3.17 additions).
create or replace function private.seed_concession_types(p_institution_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
    insert into public.concession_types (institution_id, key, label_en, label_bn, basis, value, max_amount, stacking,
        cap_percent, suggest, eligibility_note, sort_order)
    select p_institution_id, v.k, v.en, v.bn, v.basis, v.val, v.mx::numeric, v.st, v.cap, v.sg, v.note, v.n
    from (values ('merit', 'Merit', 'মেধা', 'percent', 25, null::numeric, 'additive', 60, null::text, 'For example GPA 5.00', 10),
                 ('sibling', 'Sibling', 'ভাই-বোন', 'percent', 50, null, 'additive', 60, 'sibling', 'A brother or sister studies here', 20),
                 ('freedom_fighter', 'Freedom-fighter quota', 'মুক্তিযোদ্ধা কোটা', 'percent', 50, null, 'best_only', null, null,
                  'With the certificate', 30),
                 ('staff_child', 'Staff child', 'কর্মীর সন্তান', 'percent', 50, null, 'best_only', null, null, null, 40),
                 ('early_bird', 'Early bird', 'আগাম ভর্তি', 'fixed', 1000, null, 'additive', 60, null, null, 50),
                 ('special', 'Special', 'বিশেষ', 'fixed', 500, null, 'additive', 60, null, null, 60))
         v (k, en, bn, basis, val, mx, st, cap, sg, note, n)
    where not exists (select 1 from public.concession_types where institution_id = p_institution_id)
$$;

create or replace function private.institutions_seed_concessions()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform private.seed_concession_types(new.id);
    return new;
end
$$;
create trigger institutions_seed_concessions after insert on public.institutions
    for each row execute function private.institutions_seed_concessions();
select private.seed_concession_types(id) from public.institutions;

-- Has the lead an admitted brother or sister (a lead sharing a phone with the lead or its guardians)?
create or replace function private.has_admitted_sibling(p_lead_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    with me as (select l.id, l.institution_id,
                       array_remove(array[l.phone] || array(select g.phone from public.lead_guardians g where g.lead_id = l.id), null) as phones
                from public.leads l where l.id = p_lead_id)
    select exists (
        select 1 from me, public.leads o
        where o.institution_id = me.institution_id and o.id <> me.id and o.deleted_at is null and o.merged_into is null
          and o.admitted_at is not null and cardinality(me.phones) > 0
          and (o.phone = any (me.phones)
               or exists (select 1 from public.lead_guardians x where x.lead_id = o.id and x.phone = any (me.phones))))
$$;

-- What a type would give on a fee talk now, or why it cannot be used: {amount, base, problem}.
create or replace function private.concession_check(n public.lead_negotiations, ct public.concession_types)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    tz text := coalesce((select time_zone from public.institutions where id = n.institution_id), 'Asia/Dhaka');
    today date := (now() at time zone tz)::date;
    num jsonb := private.neg_numbers(n.id);
    v_full numeric := (num ->> 'full')::numeric;
    f public.course_fees;
    v_base numeric;
    v_amount numeric;
    v_typed numeric;
    v_cap numeric;
    other record;
begin
    if not ct.active then
        return jsonb_build_object('problem', 'This concession is turned off.');
    end if;
    if ct.valid_from is not null and today < ct.valid_from or ct.valid_to is not null and today > ct.valid_to then
        return jsonb_build_object('problem', 'This concession is not valid today.');
    end if;
    if cardinality(ct.course_ids) > 0 and not n.course_id = any (ct.course_ids) then
        return jsonb_build_object('problem', 'This concession is not for this course.');
    end if;
    if ct.paper_id is not null and not exists (select 1 from public.lead_papers p where p.lead_id = n.lead_id
                                                   and p.paper_id = ct.paper_id and p.status = 'received') then
        return jsonb_build_object('problem', 'Needs the paper: ' || coalesce((select name from public.admission_papers where id = ct.paper_id), '?') || '.');
    end if;
    if ct.fee_name is not null then
        select * into f from public.course_fees where course_id = n.course_id and is_active and lower(btrim(name)) = lower(btrim(ct.fee_name))
        limit 1;
        if f.id is null then
            return jsonb_build_object('problem', 'This course has no fee named ' || ct.fee_name || '.');
        end if;
        v_base := f.amount;
    else
        v_base := v_full;
    end if;
    -- percent first, then fixed; whole taka, rounded down; never below 0
    v_amount := floor(case when ct.basis = 'percent' then v_base * ct.value / 100 else ct.value end);
    v_amount := least(v_amount, coalesce(ct.max_amount, v_amount), v_base);
    -- the concessions already on this fee talk
    for other in select d.amount, t.key, t.label_en, t.stacking, t.cap_percent
                 from public.fee_discounts d join public.concession_types t on t.id = d.concession_type_id
                 where d.negotiation_id = n.id and (private.discount_active(d) or d.status = 'pending') loop
        if other.key = ct.key then
            return jsonb_build_object('problem', 'This concession is already given.');
        end if;
        if other.stacking = 'best_only' or ct.stacking = 'best_only' then
            return jsonb_build_object('problem', 'It cannot be used with ' || other.label_en || '.');
        end if;
    end loop;
    select coalesce(sum(d.amount), 0), min(t.cap_percent) into v_typed, v_cap
    from public.fee_discounts d join public.concession_types t on t.id = d.concession_type_id
    where d.negotiation_id = n.id and (private.discount_active(d) or d.status = 'pending');
    v_cap := least(coalesce(v_cap, ct.cap_percent), coalesce(ct.cap_percent, v_cap));
    if v_cap is not null and v_full > 0 then
        v_amount := least(v_amount, floor(v_full * v_cap / 100 - v_typed));
        if v_amount <= 0 then
            return jsonb_build_object('problem', 'The concessions together already reach ' || v_cap || '%.');
        end if;
    end if;
    if v_amount <= 0 then
        return jsonb_build_object('problem', 'Nothing to give on this fee.');
    end if;
    return jsonb_build_object('amount', v_amount, 'base', v_base, 'fee_id', f.id, 'cap', v_cap);
end
$$;

-- Settings → Concession rules.
create or replace function public.concession_types_list()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return jsonb_build_object('can_edit', public.has_permission('settings.manage') and public.can_write(),
        'rows', coalesce((select jsonb_agg(to_jsonb(t) - 'institution_id' || jsonb_build_object('used',
                (select count(*) from public.fee_discounts d where d.concession_type_id = t.id and d.status = 'approved'))
                order by t.sort_order, t.label_en)
            from public.concession_types t where t.institution_id = inst), '[]'),
        'papers', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'name_bn', p.name_bn) order by p.sort_order)
            from public.admission_papers p where p.institution_id = inst), '[]'),
        'courses', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'name_bn', c.name_bn) order by c.sort_order, c.name)
            from public.courses c where c.institution_id = inst and c.is_active), '[]'),
        'fee_names', coalesce((select jsonb_agg(distinct f.name) from public.course_fees f where f.institution_id = inst), '[]'));
end
$$;

-- Add (p_id null) or change a type.
create or replace function public.concession_type_save(p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_id uuid;
    v_key text;
begin
    if not (public.has_permission('settings.manage') and public.can_write()) then
        raise exception 'Only an admin can change concession rules.' using errcode = '42501';
    end if;
    if coalesce(p ->> 'basis', '') not in ('percent', 'fixed') or coalesce((p ->> 'value')::numeric, 0) <= 0
       or p ->> 'basis' = 'percent' and (p ->> 'value')::numeric > 100 then
        raise exception 'Check the amount or percent.' using errcode = '22023';
    end if;
    if length(btrim(coalesce(p ->> 'label_en', ''))) not between 1 and 60 then
        raise exception 'Please type a name.' using errcode = '22023';
    end if;
    if (p ->> 'valid_from') is not null and (p ->> 'valid_to') is not null and (p ->> 'valid_to')::date < (p ->> 'valid_from')::date then
        raise exception 'The end date is before the start date.' using errcode = '22023';
    end if;
    if p_id is null then
        v_key := left(trim(both '_' from regexp_replace(lower(p ->> 'label_en'), '[^a-z0-9]+', '_', 'g')), 24);
        if v_key = '' or exists (select 1 from public.concession_types where institution_id = inst and key = v_key) then
            v_key := left(coalesce(nullif(v_key, ''), 'type'), 20) || '_' || substr(md5(random()::text), 1, 6);
        end if;
        insert into public.concession_types (institution_id, key, label_en, label_bn, basis, value, max_amount, fee_name,
            course_ids, eligibility_note, paper_id, stacking, cap_percent, suggest, valid_from, valid_to, active, sort_order)
        values (inst, v_key, btrim(p ->> 'label_en'), nullif(btrim(p ->> 'label_bn'), ''), p ->> 'basis', (p ->> 'value')::numeric,
            (p ->> 'max_amount')::numeric, nullif(btrim(p ->> 'fee_name'), ''),
            coalesce(array(select x::uuid from jsonb_array_elements_text(p -> 'course_ids') x), '{}'),
            nullif(btrim(p ->> 'eligibility_note'), ''), (p ->> 'paper_id')::uuid, coalesce(p ->> 'stacking', 'additive'),
            (p ->> 'cap_percent')::numeric, p ->> 'suggest', (p ->> 'valid_from')::date, (p ->> 'valid_to')::date,
            coalesce((p ->> 'active')::boolean, true),
            coalesce((select max(sort_order) + 10 from public.concession_types where institution_id = inst), 10))
        returning id into v_id;
        return v_id;
    end if;
    update public.concession_types set label_en = btrim(p ->> 'label_en'), label_bn = nullif(btrim(p ->> 'label_bn'), ''),
        basis = p ->> 'basis', value = (p ->> 'value')::numeric, max_amount = (p ->> 'max_amount')::numeric,
        fee_name = nullif(btrim(p ->> 'fee_name'), ''),
        course_ids = coalesce(array(select x::uuid from jsonb_array_elements_text(p -> 'course_ids') x), '{}'),
        eligibility_note = nullif(btrim(p ->> 'eligibility_note'), ''), paper_id = (p ->> 'paper_id')::uuid,
        stacking = coalesce(p ->> 'stacking', 'additive'), cap_percent = (p ->> 'cap_percent')::numeric, suggest = p ->> 'suggest',
        valid_from = (p ->> 'valid_from')::date, valid_to = (p ->> 'valid_to')::date,
        active = coalesce((p ->> 'active')::boolean, active), updated_at = now()
    where id = p_id and institution_id = inst
    returning id into v_id;
    if v_id is null then
        raise exception 'Concession type not found.' using errcode = 'P0002';
    end if;
    return v_id;
end
$$;

create or replace function public.concession_type_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not (public.has_permission('settings.manage') and public.can_write()) then
        raise exception 'Only an admin can change concession rules.' using errcode = '42501';
    end if;
    if exists (select 1 from public.fee_discounts where concession_type_id = p_id) then
        raise exception 'This concession was given to leads. Turn it off instead.' using errcode = '55000';
    end if;
    delete from public.concession_types where id = p_id and institution_id = inst;
end
$$;

-- The discount sheet: the types that fit this fee talk, what each would give, and the suggested ones first.
create or replace function public.concessions_for(p_neg_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    n public.lead_negotiations := private.open_neg(p_neg_id);
    sib boolean := private.has_admitted_sibling(n.lead_id);
begin
    return coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'key', t.key, 'label_en', t.label_en, 'label_bn', t.label_bn,
            'basis', t.basis, 'value', t.value, 'eligibility_note', t.eligibility_note,
            'suggested', coalesce(t.suggest = 'sibling' and sib, false), 'amount', (x.r ->> 'amount')::numeric, 'problem', x.r ->> 'problem')
            order by coalesce(t.suggest = 'sibling' and sib, false) desc, x.r ? 'problem', t.sort_order)
        from public.concession_types t cross join lateral (select private.concession_check(n, t) as r) x
        where t.institution_id = n.institution_id and t.active), '[]');
end
$$;

-- Give a concession: a discount of the type's amount with its name as the reason (limits and flows apply).
create or replace function public.request_concession(p_neg_id uuid, p_type_id uuid, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    n public.lead_negotiations := private.open_neg(p_neg_id);
    ct public.concession_types;
    chk jsonb;
    res jsonb;
begin
    select * into ct from public.concession_types where id = p_type_id and institution_id = n.institution_id;
    if ct.id is null then
        raise exception 'Concession type not found.' using errcode = 'P0002';
    end if;
    chk := private.concession_check(n, ct);
    if chk ? 'problem' then
        raise exception '%', chk ->> 'problem' using errcode = '22023';
    end if;
    res := public.request_discount(n.id, jsonb_build_object('kind', 'amount', 'value', chk -> 'amount', 'fee_id', chk -> 'fee_id',
        'reason', left(ct.label_en, 60), 'note', p_note));
    update public.fee_discounts set concession_type_id = ct.id where id = (res ->> 'id')::uuid;
    return res || jsonb_build_object('concession', ct.label_en);
end
$$;
