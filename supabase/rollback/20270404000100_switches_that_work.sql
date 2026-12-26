-- Rollback of 20270404000100_switches_that_work.
CREATE OR REPLACE FUNCTION private.next_window(p_institution_id uuid, p_class text, p_at timestamp with time zone)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    tz text := (select time_zone from public.institutions where id = p_institution_id);
    pol jsonb := private.setting(p_institution_id, 'messaging_policy');
    win jsonb := case when p_class = 'promotional' then pol -> 'promo_window' else pol -> 'transactional_window' end;
    days jsonb := coalesce(win -> 'days', '["sat", "sun", "mon", "tue", "wed", "thu", "fri"]');
    local_day date := (p_at at time zone tz)::date;
    d date;
    w_start timestamptz;
    w_end timestamptz;
begin
    for i in 0..8 loop
        d := local_day + i;
        if days ? (array['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'])[extract(isodow from d)::int] then
            w_start := (d + (win ->> 'start')::time) at time zone tz;
            w_end := (d + (win ->> 'end')::time) at time zone tz;
            if p_at < w_end then
                return greatest(p_at, w_start);
            end if;
        end if;
    end loop;
    return null;
end
$function$;

CREATE OR REPLACE FUNCTION public.get_modules()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
    select case when public.is_active_member() then jsonb_agg(jsonb_build_object(
        'key', m.key, 'name_en', m.name_en, 'name_bn', m.name_bn, 'core', m.is_core,
        'on', private.module_enabled(public.current_institution_id(), m.key),
        'plan_allowed', coalesce(im.plan_allowed, true), 'depends_on', m.depends_on) order by m.sort) end
    from public.modules m
    left join public.institution_modules im on im.module_key = m.key and im.institution_id = public.current_institution_id()
$function$;

CREATE OR REPLACE FUNCTION public.roles_overview()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$;

update public.notification_kinds set module_key = case key
    when 'form_held' then 'public_forms' when 'opt_out' then 'messaging_consent'
    when 'leaderboard' then 'credits' when 'scorecard' then 'scorecard' end
where key in ('form_held', 'opt_out', 'leaderboard', 'scorecard');
update public.modules set depends_on = '{public_forms}' where key = 'self_service';
alter policy notification_kinds_select on public.notification_kinds using (true);
alter table public.notification_kinds drop column in_use;
alter table public.permissions drop column in_use;
alter table public.modules drop column in_use;
