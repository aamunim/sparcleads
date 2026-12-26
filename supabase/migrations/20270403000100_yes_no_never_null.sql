-- D392: yes/no answers that came out as null stopped the app: is_account_owner while an institution has no
-- account owner (nobody accepted yet, or it was cleared at closing), and queued for a lead with no AI chance.

create or replace function public.boot_info()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'profile', jsonb_build_object(
            'id', p.id, 'full_name', p.full_name, 'email', p.email, 'phone', p.phone,
            'must_change_password', p.must_change_password or coalesce(x.expires_at <= now(), false),
            'password_expired', coalesce(x.expires_at <= now(), false),
            'password_expires_at', x.expires_at,
            'last_institution_id', p.last_institution_id),
        'current_institution_id', public.current_institution_id(),
        'memberships', coalesce((
            select jsonb_agg(jsonb_build_object(
                'institution_id', i.id, 'slug', i.slug, 'name', i.name, 'name_bn', i.name_bn,
                'institution_status', i.status, 'is_account_owner', coalesce(i.account_owner_id = p.id, false),
                'role_key', m.role_key, 'membership_status', m.status)
                order by i.name)
            from public.memberships m
            join public.institutions i on i.id = m.institution_id
            where m.user_id = p.id and m.status in ('active', 'pending') and i.status <> 'deleted'), '[]'::jsonb))
    from public.profiles p
    cross join lateral (select private.password_expires_at(p.id) as expires_at) x
    where p.id = auth.uid()
$$;

create or replace function public.switch_institution(p_institution_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    uid uuid := auth.uid();
    sid uuid := nullif(auth.jwt() ->> 'session_id', '')::uuid;
    m public.memberships;
    inst public.institutions;
begin
    if uid is null or sid is null then
        raise exception 'Sign in first.' using errcode = '42501';
    end if;
    select * into m from public.memberships
    where institution_id = p_institution_id and user_id = uid and status = 'active';
    select * into inst from public.institutions where id = p_institution_id;
    if m.id is null or inst.id is null
       or inst.status = 'deleted'
       or (inst.status = 'pending_deletion' and inst.account_owner_id is distinct from uid) then
        raise exception 'You are not a member of this institution.' using errcode = '42501';
    end if;
    if inst.status = 'suspended' then
        raise exception '% is suspended. Contact support.', inst.name using errcode = '42501';
    end if;

    insert into public.session_context (session_id, user_id, institution_id, entered_at)
    values (sid, uid, p_institution_id, now())
    on conflict (session_id) do update
        set institution_id = excluded.institution_id, user_id = excluded.user_id, entered_at = now();

    update public.profiles set last_institution_id = p_institution_id where id = uid;

    return jsonb_build_object(
        'institution', jsonb_build_object(
            'id', inst.id, 'slug', inst.slug, 'name', inst.name, 'name_bn', inst.name_bn,
            'status', inst.status, 'time_zone', inst.time_zone,
            'writable', inst.status in ('trial', 'active', 'past_due', 'grace')),
        'role_key', m.role_key,
        'is_account_owner', coalesce(inst.account_owner_id = uid, false),
        'mfa_required', not public.mfa_satisfied(),
        'permissions', (
            select coalesce(jsonb_agg(p.key order by p.key), '[]'::jsonb)
            from public.permissions p
            where not p.platform_only and p.key <> '*' and public.has_permission(p.key)),
        'settings', public.get_settings());
end
$$;

create or replace function private.ai_chance_json(p_lead_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'status', coalesce(c.status, 'idle'),
        'queued', coalesce(c.status in ('pending', 'working'), false),
        'chance', c.chance, 'level', c.level, 'prev_chance', c.prev_chance,
        'summary', c.summary, 'good', coalesce(c.good, '[]'), 'risks', coalesce(c.risks, '[]'),
        'objections', coalesce(c.objections, '[]'), 'actions', coalesce(c.actions, '[]'), 'script', coalesce(c.script, '[]'),
        'best_time', c.best_time, 'next_call_days', c.next_call_days, 'next_call_why', c.next_call_why,
        'provider', c.provider, 'model', c.model, 'done_at', c.done_at, 'error', c.error,
        'side_note', case when public.has_permission('settings.manage') then c.side_note end,
        'today_same', c.done_at is not null
            and (c.done_at at time zone i.time_zone)::date = (now() at time zone i.time_zone)::date
            and not private.ai_chance_changed(p_lead_id, c.done_at),
        'answers', coalesce((select jsonb_agg(jsonb_build_object('provider', a.provider, 'chance', a.chance, 'level', a.level,
                                     'model', a.model, 'done_at', a.done_at) || a.answer order by a.provider)
                             from public.lead_chance_answers a where a.lead_id = p_lead_id), '[]'),
        'ready', private.ai_chance_ready(l.institution_id))
    from public.leads l
    join public.institutions i on i.id = l.institution_id
    left join public.lead_chances c on c.lead_id = l.id
    where l.id = p_lead_id
$$;
