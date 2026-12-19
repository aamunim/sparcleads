-- Settings → Roles (§2.4, D249): the roles list with people counts, saving a role and deleting one.
-- Rules (§2.4 review additions): config.roles may change roles below its own rank and cannot give a
-- right it does not hold itself; roles that work like Admin (rank 80 and up) are the Owner's. The
-- Owner role never changes. Every save writes a config version (kind 'role').

-- The list the screen shows: every role with people and pending invites, what I may do, and the
-- permission catalogue (keys an institution can give, grouped).
create or replace function public.roles_overview()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    star boolean;
    my_rank integer;
    can_edit boolean;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    select '*' = any (r.permissions), r.rank into star, my_rank
    from public.roles r where r.institution_id = inst and r.key = public.current_role_key();
    can_edit := public.has_permission('config.roles') and public.can_write();
    return jsonb_build_object(
        'can_edit', can_edit,
        'is_owner', coalesce(star, false),
        'my_rank', coalesce(my_rank, 0),
        'roles', coalesce((
            select jsonb_agg(jsonb_build_object(
                'key', r.key, 'name', r.name_en, 'name_bn', r.name_bn, 'description', r.description,
                'rank', r.rank, 'acts_as', r.acts_as, 'is_system', r.is_system, 'permissions', to_jsonb(r.permissions),
                'people', (select count(*) from public.memberships m
                           where m.institution_id = inst and m.role_key = r.key and m.status = 'active'),
                'invites', (select count(*) from public.invitations i
                            where i.institution_id = inst and i.role_key = r.key and i.status = 'pending'),
                'can_edit', can_edit and r.key <> 'owner'
                    and (coalesce(star, false) or (r.rank < coalesce(my_rank, 0) and r.rank < 80)))
                order by r.rank desc, r.name_en)
            from public.roles r where r.institution_id = inst), '[]'),
        'permissions', coalesce((
            select jsonb_agg(jsonb_build_object('key', p.key, 'group', p.group_key, 'label', p.label_en,
                    'label_bn', p.label_bn) order by p.group_key, p.key)
            from public.permissions p
            where p.key <> '*' and not p.owner_only and not p.platform_only), '[]'));
end
$$;

-- A short key from a name: "Front desk 2" → front_desk_2, made unique with _2, _3 …
create or replace function private.role_key_for(p_institution_id uuid, p_name text)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    base text := left(btrim(regexp_replace(lower(coalesce(p_name, '')), '[^a-z0-9]+', '_', 'g'), '_'), 30);
    k text;
    n integer := 1;
begin
    if base !~ '^[a-z]' then
        base := 'role' || case when base = '' then '' else '_' || base end;
    end if;
    base := left(base, 30);
    if length(base) < 2 then
        base := 'role';
    end if;
    k := base;
    while exists (select 1 from public.roles where institution_id = p_institution_id and key = k) loop
        n := n + 1;
        k := base || '_' || n;
    end loop;
    return k;
end
$$;

-- Create (p_key null) or change a role. Returns {key} or {error: code, ...}.
create or replace function public.save_role(
    p_key text, p_name_en text, p_name_bn text, p_description text, p_acts_as text, p_permissions text[])
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    star boolean;
    my_rank integer;
    cur public.roles;
    v_name_en text := btrim(coalesce(p_name_en, ''));
    v_name_bn text := nullif(btrim(coalesce(p_name_bn, '')), '');
    v_descr text := nullif(btrim(coalesce(p_description, '')), '');
    acts text := coalesce(p_acts_as, 'caller');
    perms text[];
    added text[];
    lacking text[];
    new_rank integer;
    k text;
    after_row public.roles;
begin
    if inst is null or not public.has_permission('config.roles') then
        raise exception 'Only people who manage roles can change them.' using errcode = '42501';
    end if;
    if not public.can_write() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    select '*' = any (r.permissions), r.rank into star, my_rank
    from public.roles r where r.institution_id = inst and r.key = public.current_role_key();
    star := coalesce(star, false);
    my_rank := coalesce(my_rank, 0);

    if p_key is not null then
        select * into cur from public.roles where institution_id = inst and key = p_key;
        if not found then
            return jsonb_build_object('error', 'not_found');
        end if;
        if cur.key = 'owner' then
            return jsonb_build_object('error', 'owner_fixed');
        end if;
        if not star and cur.rank >= 80 then
            return jsonb_build_object('error', 'admin_owner_only');
        end if;
        if not star and cur.rank >= my_rank then
            return jsonb_build_object('error', 'above_you');
        end if;
    end if;

    if acts not in ('caller', 'team_lead', 'admin') then
        return jsonb_build_object('error', 'acts_as');
    end if;
    if cur.is_system then
        acts := cur.acts_as;
        new_rank := cur.rank;
    else
        new_rank := case acts when 'admin' then 85 when 'team_lead' then 55 else 15 end;
    end if;
    if not star and (acts = 'admin' or new_rank >= 80) then
        return jsonb_build_object('error', 'admin_owner_only');
    end if;
    if not star and new_rank >= my_rank then
        return jsonb_build_object('error', 'above_you');
    end if;

    if length(v_name_en) < 2 or length(v_name_en) > 40 or (v_name_bn is not null and length(v_name_bn) > 40) then
        return jsonb_build_object('error', 'name_length');
    end if;
    v_name_bn := coalesce(v_name_bn, v_name_en);
    if exists (select 1 from public.roles r
               where r.institution_id = inst and r.key is distinct from p_key
                 and (lower(r.name_en) in (lower(v_name_en), lower(v_name_bn)) or lower(r.name_bn) in (lower(v_name_en), lower(v_name_bn)))) then
        return jsonb_build_object('error', 'name_taken');
    end if;
    if v_descr is not null and length(v_descr) > 200 then
        return jsonb_build_object('error', 'description_long');
    end if;

    -- only keys an institution can give; unknown, owner-only and platform keys are dropped
    select coalesce(array_agg(distinct p.key order by p.key), '{}') into perms
    from public.permissions p
    where p.key = any (coalesce(p_permissions, '{}')) and p.key <> '*' and not p.owner_only and not p.platform_only;
    -- a key the role already had may stay; a newly added one must be mine too
    select coalesce(array_agg(x), '{}') into added
    from unnest(perms) x where cur.key is null or not (x = any (cur.permissions));
    if not star then
        select coalesce(array_agg(x order by x), '{}') into lacking from unnest(added) x where not public.has_permission(x);
        if cardinality(lacking) > 0 then
            return jsonb_build_object('error', 'more_rights', 'keys', to_jsonb(lacking));
        end if;
    end if;

    if cur.key is null then
        k := private.role_key_for(inst, v_name_en);
        insert into public.roles (institution_id, key, name_en, name_bn, description, rank, permissions, is_system, acts_as)
        values (inst, k, v_name_en, v_name_bn, v_descr, new_rank, perms, false, acts)
        returning * into after_row;
    else
        k := cur.key;
        update public.roles set name_en = v_name_en, name_bn = v_name_bn, description = v_descr,
            rank = new_rank, permissions = perms, acts_as = acts
        where id = cur.id
        returning * into after_row;
    end if;
    perform private.config_version(inst, 'role', k,
        case when cur.key is null then null else jsonb_build_object('name', cur.name_en, 'name_bn', cur.name_bn,
            'description', cur.description, 'acts_as', cur.acts_as, 'permissions', to_jsonb(cur.permissions)) end,
        jsonb_build_object('name', after_row.name_en, 'name_bn', after_row.name_bn, 'description', after_row.description,
            'acts_as', after_row.acts_as, 'permissions', to_jsonb(after_row.permissions)));
    return jsonb_build_object('key', k);
end
$$;

-- Delete a role nobody has. Pending invites (and earlier ones) move to Counsellor. Returns {ok, invites}
-- or {error: code, people}.
create or replace function public.delete_role(p_key text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    star boolean;
    my_rank integer;
    cur public.roles;
    n_people integer;
    n_invites integer;
begin
    if inst is null or not public.has_permission('config.roles') then
        raise exception 'Only people who manage roles can change them.' using errcode = '42501';
    end if;
    if not public.can_write() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    select '*' = any (r.permissions), r.rank into star, my_rank
    from public.roles r where r.institution_id = inst and r.key = public.current_role_key();
    star := coalesce(star, false);
    select * into cur from public.roles where institution_id = inst and key = p_key;
    if not found then
        return jsonb_build_object('error', 'not_found');
    end if;
    if cur.is_system then
        return jsonb_build_object('error', 'system_role');
    end if;
    if not star and (cur.rank >= 80 or cur.rank >= coalesce(my_rank, 0)) then
        return jsonb_build_object('error', 'above_you');
    end if;
    select count(*) into n_people from public.memberships
    where institution_id = inst and role_key = p_key and status in ('active', 'pending', 'deactivated');
    if n_people > 0 then
        return jsonb_build_object('error', 'in_use', 'people', n_people);
    end if;
    select count(*) into n_invites from public.invitations
    where institution_id = inst and role_key = p_key and status = 'pending';
    update public.invitations set role_key = 'counsellor' where institution_id = inst and role_key = p_key;
    update public.memberships set role_key = 'counsellor' where institution_id = inst and role_key = p_key;
    delete from public.roles where id = cur.id;
    perform private.config_version(inst, 'role', p_key,
        jsonb_build_object('name', cur.name_en, 'name_bn', cur.name_bn, 'description', cur.description,
            'acts_as', cur.acts_as, 'permissions', to_jsonb(cur.permissions)), null);
    return jsonb_build_object('ok', true, 'invites', n_invites);
end
$$;

revoke all on function public.roles_overview(), public.save_role(text, text, text, text, text, text[]),
    public.delete_role(text), private.role_key_for(uuid, text) from public, anon;
grant execute on function public.roles_overview(), public.save_role(text, text, text, text, text, text[]),
    public.delete_role(text) to authenticated;
