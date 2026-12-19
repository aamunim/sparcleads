-- Settings → Web access (§9.5, §0.8 item 2, D250). The website is off unless the platform turns on
-- institutions.web_enabled; then admins, holders of web.access and the people the `web` setting picks
-- may use it. web_allowed() is the one check the website and its RPCs use.

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('web',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"},
        "who": {"type": "object", "additionalProperties": false, "properties": {
            "mode": {"enum": ["everyone", "roles", "users"]},
            "roles": {"type": "array", "items": {"type": "string", "pattern": "^[a-z][a-z0-9_]{1,39}$"}, "uniqueItems": true, "maxItems": 50},
            "user_ids": {"type": "array", "items": {"type": "string", "format": "uuid"}, "uniqueItems": true, "maxItems": 500}}}}}',
     '{"enabled": true, "who": {"mode": "roles", "roles": ["team_leader"], "user_ids": []}}',
     'Who may use the website besides admins (§9.5); only when the platform turned web access on.', 'settings.manage')
on conflict (key) do nothing;

-- May this person use the website for the institution they work in now?
create or replace function public.web_allowed()
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    cfg jsonb;
    who jsonb;
begin
    if inst is null or not public.is_active_member()
       or not coalesce((select web_enabled from public.institutions where id = inst), false) then
        return false;
    end if;
    if public.has_permission('web.access') or private.my_acts_as(inst) = 'admin' then
        return true;
    end if;
    select coalesce(s.value, d.default_value) into cfg
    from public.setting_definitions d
    left join public.app_settings s on s.institution_id = inst and s.key = d.key
    where d.key = 'web';
    if not coalesce((cfg ->> 'enabled')::boolean, false) then
        return false;
    end if;
    who := coalesce(cfg -> 'who', '{}');
    return case coalesce(who ->> 'mode', 'roles')
        when 'everyone' then true
        when 'roles' then coalesce(who -> 'roles', '[]') ? public.current_role_key()
        when 'users' then coalesce(who -> 'user_ids', '[]') ? auth.uid()::text
        else false
    end;
end
$$;

-- What the app's Web access screen needs: is the add-on on, and may I use it.
create or replace function public.web_access_info()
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
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'web_enabled', coalesce((select web_enabled from public.institutions where id = inst), false),
        'allowed', public.web_allowed());
end
$$;

revoke all on function public.web_allowed(), public.web_access_info() from public, anon;
grant execute on function public.web_allowed(), public.web_access_info() to authenticated;
