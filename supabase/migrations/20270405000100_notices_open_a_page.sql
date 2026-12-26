-- D394: a notice about today's visits or about the bill had no page to open; the ones that carry a place keep it.
CREATE OR REPLACE FUNCTION private.notify(p_institution_id uuid, p_user_id uuid, p_kind text, p_title text, p_body text DEFAULT ''::text, p_data jsonb DEFAULT '{}'::jsonb, p_dedupe text DEFAULT NULL::text, p_urgent boolean DEFAULT false)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    k public.notification_kinds;
    settings jsonb;
    inst_name text;
    title text := btrim(p_title);
    urgent boolean := p_urgent;
    new_id uuid;
begin
    if p_user_id is null or p_institution_id is null then
        return null;
    end if;
    select * into k from public.notification_kinds where key = p_kind;
    if k.key is null then
        raise exception 'Unknown notification kind: %', p_kind using errcode = '22023';
    end if;
    if k.module_key is not null and not private.module_enabled(p_institution_id, k.module_key) then
        return null;
    end if;
    if not exists (
        select 1 from public.memberships m join public.institutions i on i.id = m.institution_id
        where m.institution_id = p_institution_id and m.user_id = p_user_id and m.status = 'active'
          and i.status not in ('suspended', 'deleted', 'pending_deletion')) then
        return null;
    end if;
    if k.switchable then
        settings := private.setting(p_institution_id, 'notifications');
        if (settings -> 'kinds' ->> p_kind) = 'false' then
            return null;
        end if;
        if exists (select 1 from public.notification_prefs
                   where institution_id = p_institution_id and user_id = p_user_id and p_kind = any (muted)) then
            return null;
        end if;
        if p_kind = 'assigned' and coalesce((settings ->> 'assigned_in_quiet_hours')::boolean, false) then
            urgent := true;
        end if;
    end if;
    if (select count(*) from public.memberships where user_id = p_user_id and status = 'active') > 1 then
        select name into inst_name from public.institutions where id = p_institution_id;
        title := left(inst_name || ': ' || title, 120);
    end if;

    insert into public.notifications (institution_id, user_id, kind, title, body, data, dedupe, urgent, deliver_after)
    values (p_institution_id, p_user_id, p_kind, left(title, 120), left(coalesce(p_body, ''), 400),
            coalesce(nullif(p_data, '{}'), case p_kind when 'visit' then '{"route": "/visits"}'::jsonb
                                                      when 'billing' then '{"route": "/plan"}'::jsonb end, '{}'), p_dedupe, urgent,
            case when urgent then now() else private.quiet_until_for(p_institution_id, p_user_id, now()) end)
    on conflict (institution_id, user_id, dedupe) where dedupe is not null do nothing
    returning id into new_id;

    if new_id is not null and (select deliver_after <= now() from public.notifications where id = new_id) then
        perform private.push_dispatch();
    end if;
    -- An urgent notice also goes by SMS when the institution turned staff SMS alerts on (D267).
    if new_id is not null and p_urgent then
        begin
            perform private.staff_sms(p_institution_id, p_user_id, left(title, 120), coalesce(p_body, ''));
        exception when others then
            null;
        end;
    end if;
    return new_id;
end
$function$;
