-- D393: a switch the app shows must do something.

-- "Hold on holidays too" (Settings → Messaging rules) was saved and never read.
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
    -- the holidays of the working calendar are quiet days for offers when the institution says so
    hold boolean := p_class = 'promotional' and coalesce((win ->> 'hold_on_holidays')::boolean, false);
    d date;
    w_start timestamptz;
    w_end timestamptz;
begin
    for i in 0..case when hold then 60 else 8 end loop
        d := local_day + i;
        if days ? (array['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'])[extract(isodow from d)::int]
           and not (hold and exists (select 1 from public.holidays h
                                     where h.institution_id = p_institution_id and h.is_active and h.kind = 'closed'
                                       and d between h.start_date and h.end_date)) then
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

-- Modules, permissions and notice kinds that nothing in the product reads yet: they keep their rows
-- (packs, plans and roles name them) but are not offered as a switch.
alter table public.modules add column in_use boolean not null default true;
alter table public.permissions add column in_use boolean not null default true;
alter table public.notification_kinds add column in_use boolean not null default true;

update public.modules set in_use = false where key in (
    'workflow_rules', 'messaging_consent', 'help_notes', 'credits', 'scorecard', 'team_activity', 'whatsapp', 'missed_calls',
    'public_forms', 'merit_offers', 'admission_tests', 'lottery', 'calendar_sync');
update public.permissions set in_use = false where key in (
    'website.manage', 'config.pipeline', 'config.approvals', 'config.scoring', 'config.templates', 'config.documents', 'config.ids',
    'config.fees', 'config.payments', 'config.reports', 'config.providers', 'config.webhooks', 'config.retention',
    'consent.override_send', 'consent.override_class');
update public.notification_kinds set in_use = false where key in ('signup', 'support_reply', 'training', 'app_update');
update public.notification_prefs set muted = array(
    select k from unnest(muted) k where k not in ('signup', 'support_reply', 'training', 'app_update'))
where muted && array['signup', 'support_reply', 'training', 'app_update'];

-- lint: platform-policy notification_kinds_select
alter policy notification_kinds_select on public.notification_kinds using (in_use);

-- The applicant's link asked for a module that is no longer offered, and that never did anything.
update public.modules set depends_on = '{}' where key = 'self_service';

-- Public forms work without the module "public_forms", which is off by default, so nobody got the
-- notice that entries wait for a check. The other three follow their own settings.
update public.notification_kinds set module_key = null where key in ('form_held', 'opt_out', 'leaderboard', 'scorecard');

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
    where m.in_use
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
            where p.in_use and p.key <> '*' and not p.owner_only and not p.platform_only), '[]'));
end
$function$;
