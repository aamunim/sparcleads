-- Settings → Phone contacts access (§2.13 13.3, D264): who may read the phone's contacts in the app
-- to make leads from them. Everyone by default; admins always. The Students tab setting (D135) gets
-- its screen in the app in the same part and needs no server change.

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('contacts_import',
     '{"type": "object", "additionalProperties": false, "properties": {
        "who": {"type": "object", "additionalProperties": false, "properties": {
            "mode": {"enum": ["all", "roles", "users"]},
            "roles": {"type": "array", "items": {"type": "string", "pattern": "^[a-z][a-z0-9_]{1,39}$"}, "uniqueItems": true, "maxItems": 50},
            "user_ids": {"type": "array", "items": {"type": "string", "format": "uuid"}, "uniqueItems": true, "maxItems": 500}}}}}',
     '{"who": {"mode": "all", "roles": ["team_leader"], "user_ids": []}}',
     'Who may make leads from the phone''s contacts (§2.13 13.3).', 'settings.manage');

-- Admins always; others by the who-rule. Read-only members never (they cannot add leads).
create or replace function public.can_import_contacts()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.current_institution_id() is not null and public.is_active_member() and public.can_write()
       and (public.has_permission('settings.manage')
            or private.my_acts_as(public.current_institution_id()) = 'admin'
            or private.who_rule_allows(public.current_institution_id(), auth.uid(),
                   coalesce(private.setting(public.current_institution_id(), 'contacts_import') -> 'who', '{"mode": "all"}')))
$$;

revoke all on function public.can_import_contacts() from public, anon;
grant execute on function public.can_import_contacts() to authenticated;
