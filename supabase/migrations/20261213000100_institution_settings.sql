-- Settings → Institution (D228): the institution profile and branches. Words, modules, branding and the
-- security policy already have their RPCs (get_terms/set_terms, get_modules/set_module, set_setting).

-- The profile every admin edits (§1.30.4 step 1, §2.28). Any active member may read it.
create or replace function public.institution_profile()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when public.is_active_member() then jsonb_build_object(
        'name', i.name, 'name_bn', i.name_bn, 'short_name', private.setting(i.id, 'branding') ->> 'short_name',
        'phone', i.phone, 'email', i.email, 'address', i.address, 'district', i.district, 'website', i.website,
        'receipt_name', i.receipt_name, 'time_zone', i.time_zone,
        'can_edit', public.can_write() and public.has_permission('settings.manage'),
        'can_brand', public.can_write() and public.has_permission('config.branding')) end
    from public.institutions i
    where i.id = public.current_institution_id()
$$;

create or replace function public.institution_profile_save(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    before jsonb;
    v_phone text;
    v_site text := nullif(btrim(coalesce(p ->> 'website', '')), '');
    v_email text := nullif(lower(btrim(coalesce(p ->> 'email', ''))), '');
    v_short text := nullif(btrim(coalesce(p ->> 'short_name', '')), '');
    brand public.app_settings;
begin
    if not public.can_write() or not public.has_permission('settings.manage') then
        raise exception 'You don''t have permission to change the institution''s profile.' using errcode = '42501';
    end if;
    if length(btrim(coalesce(p ->> 'name', ''))) not between 2 and 120 then
        raise exception 'Write the institution''s name (2–120 characters).' using errcode = '22023';
    end if;
    if length(coalesce(p ->> 'name_bn', '')) > 120 or length(coalesce(p ->> 'receipt_name', '')) > 120 then
        raise exception 'A name can be at most 120 characters.' using errcode = '22023';
    end if;
    v_phone := coalesce(public.bd_mobile(p ->> 'phone'), nullif(regexp_replace(coalesce(p ->> 'phone', ''), '[^0-9]', '', 'g'), ''));
    if v_phone is null or v_phone !~ '^(01[3-9][0-9]{8}|0[2-9][0-9]{6,9})$' then
        raise exception 'Write a mobile or landline number, like 01XXXXXXXXX or 02XXXXXXX.' using errcode = '22023';
    end if;
    if v_email is not null and (length(v_email) > 254 or v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$') then
        raise exception 'Write a valid email address.' using errcode = '22023';
    end if;
    if v_site is not null and v_site !~* '^https?://' then
        v_site := 'https://' || v_site;
    end if;
    if v_site is not null and (length(v_site) > 200 or v_site !~ '^https?://[^\s/]+\.[^\s]+$') then
        raise exception 'Write a valid website, like example.com.' using errcode = '22023';
    end if;
    if length(coalesce(p ->> 'address', '')) > 300 then
        raise exception 'The address can be at most 300 characters.' using errcode = '22023';
    end if;
    if length(coalesce(p ->> 'district', '')) > 40 then
        raise exception 'Choose a district from the list.' using errcode = '22023';
    end if;
    if v_short is not null and length(v_short) > 20 then
        raise exception 'The short name can be at most 20 characters.' using errcode = '22023';
    end if;

    select jsonb_build_object('name', name, 'name_bn', name_bn, 'phone', phone, 'email', email, 'address', address,
        'district', district, 'website', website, 'receipt_name', receipt_name)
    into before from public.institutions where id = inst;

    update public.institutions set
        name = btrim(p ->> 'name'),
        name_bn = nullif(btrim(coalesce(p ->> 'name_bn', '')), ''),
        phone = v_phone,
        email = v_email,
        address = nullif(btrim(coalesce(p ->> 'address', '')), ''),
        district = nullif(btrim(coalesce(p ->> 'district', '')), ''),
        website = v_site,
        receipt_name = coalesce(nullif(btrim(coalesce(p ->> 'receipt_name', '')), ''), btrim(p ->> 'name')),
        updated_at = now()
    where id = inst;

    -- the short name lives in the branding setting (§1.19)
    if p ? 'short_name' and v_short is distinct from (private.setting(inst, 'branding') ->> 'short_name') then
        select * into brand from public.app_settings where institution_id = inst and key = 'branding';
        perform public.set_setting('branding',
            case when v_short is null then coalesce(brand.value, '{}') - 'short_name'
                 else coalesce(brand.value, '{}') || jsonb_build_object('short_name', v_short) end,
            coalesce(brand.version, 0));
    end if;

    perform private.audit(inst, 'institution.profile', 'institution', inst::text, before,
        (select jsonb_build_object('name', name, 'name_bn', name_bn, 'phone', phone, 'email', email, 'address', address,
            'district', district, 'website', website, 'receipt_name', receipt_name) from public.institutions where id = inst));
    return public.institution_profile();
end
$$;

-- Branches (§1.14 "Branches" module): listed with what uses them; never deleted, only closed.
create or replace function public.branches_list()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when public.is_active_member() then coalesce(jsonb_agg(jsonb_build_object(
        'id', b.id, 'name', b.name, 'code', b.code, 'active', b.is_active,
        'leads', (select count(*) from public.leads l where l.branch_id = b.id and l.deleted_at is null),
        'teams', (select count(*) from public.teams t where t.branch_id = b.id))
        order by b.is_active desc, lower(b.name)), '[]'::jsonb) end
    from public.branches b
    where b.institution_id = public.current_institution_id()
$$;

create or replace function public.branch_save(p_id uuid, p_name text, p_code text default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_name text := btrim(coalesce(p_name, ''));
    v_code text := nullif(upper(btrim(coalesce(p_code, ''))), '');
    before jsonb;
    new_id uuid;
begin
    if not public.can_write() or not public.has_permission('config.branches') then
        raise exception 'You don''t have permission to change branches.' using errcode = '42501';
    end if;
    if length(v_name) not between 1 and 120 then
        raise exception 'Write the branch''s name.' using errcode = '22023';
    end if;
    if v_code is not null and v_code !~ '^[A-Z0-9-]{1,12}$' then
        raise exception 'The code is up to 12 capital letters, digits or "-".' using errcode = '22023';
    end if;
    if exists (select 1 from public.branches where institution_id = inst and lower(name) = lower(v_name)
               and id is distinct from p_id) then
        raise exception 'A branch named % already exists.', v_name using errcode = '23505';
    end if;
    if v_code is not null and exists (select 1 from public.branches where institution_id = inst and code = v_code
               and id is distinct from p_id) then
        raise exception 'Another branch uses the code %.', v_code using errcode = '23505';
    end if;
    if p_id is null then
        insert into public.branches (institution_id, name, code) values (inst, v_name, v_code) returning id into new_id;
    else
        select to_jsonb(b) - 'institution_id' into before from public.branches b where id = p_id and institution_id = inst;
        if before is null then
            raise exception 'Branch not found.' using errcode = 'P0002';
        end if;
        update public.branches set name = v_name, code = v_code, updated_at = now() where id = p_id returning id into new_id;
    end if;
    perform private.audit(inst, case when p_id is null then 'branch.add' else 'branch.edit' end, 'branch', new_id::text,
        before, jsonb_build_object('name', v_name, 'code', v_code));
    return new_id;
end
$$;

create or replace function public.branch_set_active(p_id uuid, p_active boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.can_write() or not public.has_permission('config.branches') then
        raise exception 'You don''t have permission to change branches.' using errcode = '42501';
    end if;
    if p_active is null then
        raise exception 'Say whether the branch is open.' using errcode = '22023';
    end if;
    if not p_active and (select count(*) from public.branches where institution_id = inst and is_active and id <> p_id) = 0 then
        raise exception 'Keep at least one branch open.' using errcode = '22023';
    end if;
    update public.branches set is_active = p_active, updated_at = now() where id = p_id and institution_id = inst;
    if not found then
        raise exception 'Branch not found.' using errcode = 'P0002';
    end if;
    perform private.audit(inst, case when p_active then 'branch.open' else 'branch.close' end, 'branch', p_id::text, null, null);
end
$$;

revoke all on function public.institution_profile(), public.institution_profile_save(jsonb), public.branches_list(),
    public.branch_save(uuid, text, text), public.branch_set_active(uuid, boolean) from public, anon;
grant execute on function public.institution_profile(), public.institution_profile_save(jsonb), public.branches_list(),
    public.branch_save(uuid, text, text), public.branch_set_active(uuid, boolean) to authenticated;
