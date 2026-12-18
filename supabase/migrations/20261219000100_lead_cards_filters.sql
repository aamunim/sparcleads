-- Settings → Leads, second part (D235): Lead cards (§12.6, §2.4 stale warning, §4.2 list design
-- for everyone) and Lead filters (§6.3).

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('lead_cards',
     '{"type": "object", "additionalProperties": false, "properties": {
        "stale_days": {"type": "integer", "enum": [0, 3, 5, 7, 10, 15, 30]},
        "papers_from": {"type": "string", "pattern": "^(auto|all|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$"}}}',
     '{"stale_days": 7, "papers_from": "auto"}',
     'Lead cards: days without contact before the orange warning (0 = off), and the stage the papers badge starts from (auto, all or a stage id).',
     'settings.manage'),
    ('lead_filters',
     '{"type": "object", "additionalProperties": false, "required": ["fields"], "properties": {
        "fields": {"type": "array", "maxItems": 40, "items": {"type": "object", "additionalProperties": false,
            "required": ["key", "enabled"], "properties": {
                "key": {"type": "string", "enum": ["next_call", "activity", "rating", "ai_chance", "stage", "tags",
                    "assigned_to", "source", "course", "campaign", "lead_type", "added", "last_contacted", "admitted",
                    "papers", "visit", "fee", "batch", "not_now_reason", "contact_by"]},
                "enabled": {"type": "boolean"}}}}}}',
     '{"fields": [
        {"key": "next_call", "enabled": true}, {"key": "activity", "enabled": true}, {"key": "rating", "enabled": true},
        {"key": "ai_chance", "enabled": true}, {"key": "stage", "enabled": true}, {"key": "tags", "enabled": true},
        {"key": "assigned_to", "enabled": true}, {"key": "source", "enabled": true}, {"key": "course", "enabled": true},
        {"key": "campaign", "enabled": false}, {"key": "lead_type", "enabled": false}, {"key": "added", "enabled": true},
        {"key": "last_contacted", "enabled": true}, {"key": "admitted", "enabled": true}, {"key": "papers", "enabled": true},
        {"key": "visit", "enabled": true}, {"key": "fee", "enabled": true}, {"key": "batch", "enabled": true},
        {"key": "not_now_reason", "enabled": true}, {"key": "contact_by", "enabled": true}]}',
     'Which filters the Leads filter sheet shows, and in what order.',
     'settings.manage');

-- ---------------------------------------------------------------------------
-- Lead filters (§6.3)
-- ---------------------------------------------------------------------------

-- Unknown keys are dropped, a key given twice is kept once, and missing keys are appended in
-- their default place and state.
create or replace function private.lead_filters_norm(p jsonb)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    with known as (
        select f ->> 'key' as key, (f ->> 'enabled')::boolean as enabled, n
        from public.setting_definitions d,
             jsonb_array_elements(d.default_value -> 'fields') with ordinality as x (f, n)
        where d.key = 'lead_filters'
    ), given as (
        select distinct on (f ->> 'key') f ->> 'key' as key,
               case when jsonb_typeof(f -> 'enabled') = 'boolean' then (f ->> 'enabled')::boolean else true end as enabled, n
        from jsonb_array_elements(case when jsonb_typeof(p -> 'fields') = 'array' then p -> 'fields' else '[]'::jsonb end)
             with ordinality as x (f, n)
        where jsonb_typeof(f) = 'object' and f ->> 'key' in (select key from known)
        order by f ->> 'key', n
    )
    select jsonb_build_object('fields', coalesce(jsonb_agg(jsonb_build_object('key', key, 'enabled', enabled)
        order by grp, n), '[]'::jsonb))
    from (
        select key, enabled, 0 as grp, n from given
        union all
        select key, enabled, 1, n from known where key not in (select key from given)
    ) all_fields
$$;

-- The screen: the list (always complete), its version, whether this person may change it, and the
-- filters shared with everyone.
create or replace function public.lead_filter_settings()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    cur public.app_settings;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    select * into cur from public.app_settings where institution_id = inst and key = 'lead_filters';
    return jsonb_build_object(
        'value', private.lead_filters_norm(coalesce(cur.value,
            (select default_value from public.setting_definitions where key = 'lead_filters'))),
        'version', coalesce(cur.version, 0),
        'can_edit', public.has_permission('settings.manage'),
        'shared', coalesce((
            select jsonb_agg(jsonb_build_object('id', f.id, 'name', f.name, 'owner', p.full_name,
                'created_at', f.created_at) order by f.sort_order, f.name)
            from public.saved_filters f
            left join public.profiles p on p.id = f.owner_id
            where f.institution_id = inst and f.is_shared), '[]'::jsonb));
end
$$;

create or replace function public.lead_filters_save(p jsonb, p_version integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v jsonb;
begin
    if not public.has_permission('settings.manage') then
        raise exception 'Only admins can change these settings.' using errcode = '42501';
    end if;
    v := private.lead_filters_norm(p);
    if not exists (select 1 from jsonb_array_elements(v -> 'fields') f where (f ->> 'enabled')::boolean) then
        raise exception 'Keep at least one filter switched on.' using errcode = '22023';
    end if;
    perform public.set_setting('lead_filters', v, p_version);
    return public.lead_filter_settings();
end
$$;

-- ---------------------------------------------------------------------------
-- List design for everyone (§4.2): every active member of this institution gets it on their
-- profile; anyone can switch back for themselves in More → List design.
-- ---------------------------------------------------------------------------

create or replace function public.set_list_design_all(p_design text)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    n integer;
begin
    if inst is null or not public.is_active_member() or not public.has_permission('settings.manage') then
        raise exception 'Only admins can change these settings.' using errcode = '42501';
    end if;
    if p_design is null or p_design not in ('new', 'classic') then
        raise exception 'Choose New or Classic.' using errcode = '22023';
    end if;
    update public.profiles p set list_design = p_design, updated_at = now()
    where p.id in (select m.user_id from public.memberships m where m.institution_id = inst and m.status = 'active');
    get diagnostics n = row_count;
    perform private.audit(inst, 'list_design.all', 'institution', inst::text, null,
        jsonb_build_object('design', p_design, 'people', n));
    return n;
end
$$;

revoke execute on function private.lead_filters_norm(jsonb) from public, anon, authenticated;
revoke execute on function public.lead_filter_settings(), public.lead_filters_save(jsonb, integer),
    public.set_list_design_all(text) from public, anon;
grant execute on function public.lead_filter_settings(), public.lead_filters_save(jsonb, integer),
    public.set_list_design_all(text) to authenticated;
