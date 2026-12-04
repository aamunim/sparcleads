-- 3-F2: guardians and siblings (§3.1 0.9.2 item 3). A lead can have several guardians, one of them
-- primary; the primary one stays mirrored in leads.guardian_name / guardian_phone / guardian_relation
-- so lists, search, import, export and templates keep working. Siblings are other leads that share a
-- guardian phone. Decisions D146–D147.

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('applicant',
     '{"type": "object", "additionalProperties": false, "properties": {
        "model": {"enum": ["self", "child"]},
        "max_guardians": {"type": "integer", "minimum": 1, "maximum": 6}}}',
     '{"model": "self", "max_guardians": 4}',
     'Who applies: the person themself, or a child with guardians (calls go to the primary guardian).', 'settings.manage');

-- Kindergartens and schools apply for a child (§3.1 0.9.1): from the institution's first level.
insert into public.app_settings (institution_id, key, value)
select distinct lv.institution_id, 'applicant', '{"model": "child", "max_guardians": 4}'::jsonb
from public.institution_levels lv
where lv.institution_type in ('kg', 'primary', 'high_school')
on conflict do nothing;

create or replace function private.levels_applicant_default()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.institution_type in ('kg', 'primary', 'high_school') then
        insert into public.app_settings (institution_id, key, value)
        values (new.institution_id, 'applicant', '{"model": "child", "max_guardians": 4}')
        on conflict do nothing;
    end if;
    return null;
end
$$;
create trigger institution_levels_applicant after insert on public.institution_levels
    for each row execute function private.levels_applicant_default();

create table public.lead_guardians (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    relation text check (length(relation) <= 40),
    name text check (length(name) <= 120),
    phone text check (length(phone) <= 20),
    whatsapp text check (length(whatsapp) <= 20),
    occupation text check (length(occupation) <= 80),
    nid text check (nid ~ '^[0-9]{10}$|^[0-9]{13}$|^[0-9]{17}$'),
    is_primary boolean not null default false,
    sort_order integer not null default 0,
    created_by uuid references auth.users (id) on delete set null default auth.uid(),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    check (name is not null or phone is not null)
);
create unique index lead_guardians_primary_key on public.lead_guardians (institution_id, lead_id) where is_primary;
create index lead_guardians_lead_idx on public.lead_guardians (institution_id, lead_id, sort_order);
create index lead_guardians_phone_idx on public.lead_guardians (institution_id, phone);

alter table public.lead_guardians enable row level security;
create policy lead_guardians_select on public.lead_guardians for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)));
revoke all on public.lead_guardians from anon, authenticated;
grant select on public.lead_guardians to authenticated;

create or replace function private.lead_guardians_clean()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    new.name := nullif(btrim(coalesce(new.name, '')), '');
    new.relation := nullif(btrim(coalesce(new.relation, '')), '');
    new.occupation := nullif(btrim(coalesce(new.occupation, '')), '');
    new.phone := nullif(public.normalize_bd_phone(new.phone), '');
    new.whatsapp := nullif(public.normalize_bd_phone(new.whatsapp), '');
    new.nid := nullif(regexp_replace(coalesce(new.nid, ''), '[^0-9]', '', 'g'), '');
    new.updated_at := now();
    return new;
end
$$;
create trigger lead_guardians_clean before insert or update on public.lead_guardians
    for each row execute function private.lead_guardians_clean();

-- The guardians already on leads become their primary guardian.
insert into public.lead_guardians (institution_id, lead_id, relation, name, phone, is_primary, created_by, created_at)
select l.institution_id, l.id, l.guardian_relation, l.guardian_name, l.guardian_phone, true, l.created_by, l.created_at
from public.leads l
where l.guardian_name is not null or l.guardian_phone is not null;

-- Lead → guardians: a change to the guardian fields on the lead (form, import, merge) updates the
-- primary guardian, or adds one.
create or replace function private.leads_guardian_sync()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if current_setting('app.guardian_sync', true) = 'on' then
        return null;
    end if;
    if tg_op = 'UPDATE' and (new.guardian_name, new.guardian_phone, new.guardian_relation)
        is not distinct from (old.guardian_name, old.guardian_phone, old.guardian_relation) then
        return null;
    end if;
    if new.guardian_name is null and new.guardian_phone is null then
        if tg_op = 'UPDATE' then
            delete from public.lead_guardians where lead_id = new.id and is_primary;
        end if;
        return null;
    end if;
    perform set_config('app.guardian_sync', 'on', true);
    update public.lead_guardians set name = new.guardian_name, phone = new.guardian_phone, relation = new.guardian_relation
    where lead_id = new.id and is_primary;
    if not found then
        insert into public.lead_guardians (institution_id, lead_id, relation, name, phone, is_primary)
        values (new.institution_id, new.id, new.guardian_relation, new.guardian_name, new.guardian_phone, true);
    end if;
    perform set_config('app.guardian_sync', 'off', true);
    return null;
end
$$;
create trigger leads_9_guardian_sync after insert or update of guardian_name, guardian_phone, guardian_relation on public.leads
    for each row execute function private.leads_guardian_sync();

-- Guardians → lead: the primary guardian is written back to the lead's columns.
create or replace function private.guardian_to_lead(p_lead uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    g public.lead_guardians;
begin
    select * into g from public.lead_guardians where lead_id = p_lead and is_primary;
    perform set_config('app.guardian_sync', 'on', true);
    perform set_config('app.lead_system_write', 'on', true);
    update public.leads set guardian_name = g.name, guardian_phone = g.phone, guardian_relation = g.relation
    where id = p_lead
      and (guardian_name, guardian_phone, guardian_relation) is distinct from (g.name, g.phone, g.relation);
    perform set_config('app.lead_system_write', 'off', true);
    perform set_config('app.guardian_sync', 'off', true);
end
$$;

create or replace function private.guardian_row(g public.lead_guardians)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', g.id, 'relation', g.relation, 'name', g.name, 'phone', g.phone, 'whatsapp', g.whatsapp,
        'occupation', g.occupation, 'nid', g.nid, 'is_primary', g.is_primary)
$$;

-- The guardians card (lead page): the applicant model, the guardians (primary first) and siblings —
-- other leads the person may see with a guardian phone in common (or whose own phone is one of them).
create or replace function public.lead_guardians(p_lead_id uuid)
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
    phones text[];
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    cfg := '{"model": "self", "max_guardians": 4}'::jsonb || coalesce(private.setting(inst, 'applicant'), '{}');
    phones := array(select phone from public.lead_guardians where lead_id = l.id and phone is not null);
    return jsonb_build_object(
        'model', cfg ->> 'model',
        'max', (cfg ->> 'max_guardians')::int,
        'can_edit', public.can_write() and public.can_edit_lead(inst, l.assigned_to) and l.deleted_at is null,
        'guardians', coalesce((select jsonb_agg(private.guardian_row(g) order by g.is_primary desc, g.sort_order, g.created_at)
            from public.lead_guardians g where g.lead_id = l.id), '[]'),
        'siblings', case when cardinality(phones) = 0 then '[]'::jsonb else coalesce((
            select jsonb_agg(jsonb_build_object('id', o.id, 'name', o.name, 'admitted', o.admitted_at is not null,
                    'stage', st.name, 'stage_bn', st.name_bn, 'stage_kind', st.kind,
                    'course', (select name from public.courses where id = coalesce(o.admitted_course_id, o.course_ids[1])),
                    'student_ref', o.student_ref)
                order by o.admitted_at desc nulls last, o.created_at desc)
            from public.leads o
            left join public.pipeline_stages st on st.id = o.stage_id
            where o.institution_id = inst and o.id <> l.id and o.deleted_at is null and o.merged_into is null
              and (o.phone = any (phones)
                   or exists (select 1 from public.lead_guardians x where x.lead_id = o.id and x.phone = any (phones)))
              and public.lead_visible(inst, o.assigned_to, o.created_by, o.course_ids, o.deleted_at, o.merged_into, o.banked_at)
            limit 20), '[]') end);
end
$$;

-- Add (p_id null) or change a guardian. p: {relation, name, phone, whatsapp, occupation, nid, is_primary}
create or replace function public.guardian_save(p_lead_id uuid, p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    g public.lead_guardians;
    cfg jsonb;
    v_primary boolean;
    v_id uuid;
    v_nid text := nullif(regexp_replace(coalesce(p ->> 'nid', ''), '[^0-9]', '', 'g'), '');
begin
    if not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    l := private.pipeline_lead(p_lead_id);
    cfg := '{"max_guardians": 4}'::jsonb || coalesce(private.setting(inst, 'applicant'), '{}');
    if nullif(btrim(coalesce(p ->> 'name', '')), '') is null and nullif(btrim(coalesce(p ->> 'phone', '')), '') is null then
        raise exception 'Please enter a name or a phone number.' using errcode = '22023';
    end if;
    if nullif(btrim(coalesce(p ->> 'phone', '')), '') is not null and nullif(public.normalize_bd_phone(p ->> 'phone'), '') is null then
        raise exception 'This phone number does not look right.' using errcode = '22023';
    end if;
    if v_nid is not null and length(v_nid) not in (10, 13, 17) then
        raise exception 'An NID has 10, 13 or 17 digits.' using errcode = '22023';
    end if;
    if p_id is not null then
        select * into g from public.lead_guardians where id = p_id and lead_id = l.id for update;
        if g.id is null then
            raise exception 'Guardian not found.' using errcode = 'P0002';
        end if;
    elsif (select count(*) from public.lead_guardians where lead_id = l.id) >= (cfg ->> 'max_guardians')::int then
        raise exception 'At most % guardians.', cfg ->> 'max_guardians' using errcode = '22023';
    end if;
    -- the first guardian is primary; asking for primary moves it here
    v_primary := coalesce((p ->> 'is_primary')::boolean, false)
        or coalesce(g.is_primary, false)
        or not exists (select 1 from public.lead_guardians where lead_id = l.id and is_primary and id is distinct from g.id);
    if v_primary then
        update public.lead_guardians set is_primary = false where lead_id = l.id and is_primary and id is distinct from g.id;
    end if;
    if g.id is null then
        insert into public.lead_guardians (institution_id, lead_id, relation, name, phone, whatsapp, occupation, nid, is_primary,
            sort_order)
        values (inst, l.id, left(p ->> 'relation', 40), left(p ->> 'name', 120), p ->> 'phone', p ->> 'whatsapp',
            left(p ->> 'occupation', 80), v_nid, v_primary,
            coalesce((select max(sort_order) + 1 from public.lead_guardians where lead_id = l.id), 0))
        returning id into v_id;
    else
        update public.lead_guardians set relation = left(p ->> 'relation', 40), name = left(p ->> 'name', 120), phone = p ->> 'phone',
            whatsapp = p ->> 'whatsapp', occupation = left(p ->> 'occupation', 80), nid = v_nid, is_primary = v_primary
        where id = g.id returning id into v_id;
    end if;
    perform private.guardian_to_lead(l.id);
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), case when g.id is null then 'guardian_added' else 'guardian_changed' end,
        jsonb_build_object('name', p ->> 'name', 'relation', p ->> 'relation', 'primary', v_primary));
    return v_id;
end
$$;

create or replace function public.guardian_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    g public.lead_guardians;
    l public.leads;
begin
    if not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    select * into g from public.lead_guardians where id = p_id and institution_id = inst;
    if g.id is null then
        raise exception 'Guardian not found.' using errcode = 'P0002';
    end if;
    l := private.pipeline_lead(g.lead_id);
    delete from public.lead_guardians where id = g.id;
    -- the next guardian becomes primary
    if g.is_primary then
        update public.lead_guardians set is_primary = true
        where id = (select id from public.lead_guardians where lead_id = l.id order by sort_order, created_at limit 1);
    end if;
    perform private.guardian_to_lead(l.id);
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'guardian_removed', jsonb_build_object('name', g.name, 'relation', g.relation));
end
$$;

revoke all on function private.levels_applicant_default(), private.lead_guardians_clean(), private.leads_guardian_sync(), private.guardian_to_lead(uuid),
    private.guardian_row(public.lead_guardians) from public, anon, authenticated;
revoke all on function public.lead_guardians(uuid), public.guardian_save(uuid, uuid, jsonb), public.guardian_delete(uuid)
    from public, anon;
grant execute on function public.lead_guardians(uuid), public.guardian_save(uuid, uuid, jsonb), public.guardian_delete(uuid)
    to authenticated;
