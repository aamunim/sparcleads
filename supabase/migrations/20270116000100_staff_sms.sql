-- Communication → Staff SMS alerts (§2.35 notification policy by channel, D267). Off by default. When on, a notice
-- raised as urgent also goes to the person's phone (profile number) by SMS through the institution's SMS company,
-- at most `daily_cap` a day per person (20 by default). Staff messages skip the applicant consent gate (1.25) but
-- count toward the institution's SMS use; they show in SMS history as the day's "Staff alerts" batch.

alter table public.sms_batches drop constraint sms_batches_audience_check;
alter table public.sms_batches add constraint sms_batches_audience_check
    check (audience in ('leads', 'test', 'otp', 'rule', 'feedback', 'staff'));
alter table public.sms_messages add column user_id uuid references auth.users (id) on delete set null;
create index sms_messages_user_idx on public.sms_messages (user_id, created_at) where user_id is not null;

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('staff_sms',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"},
        "daily_cap": {"type": "integer", "minimum": 1, "maximum": 50},
        "who": {"type": "object", "additionalProperties": false, "properties": {
            "mode": {"enum": ["all", "roles", "users"]},
            "roles": {"type": "array", "items": {"type": "string", "pattern": "^[a-z][a-z0-9_]{1,39}$"}, "uniqueItems": true, "maxItems": 50},
            "user_ids": {"type": "array", "items": {"type": "string", "format": "uuid"}, "uniqueItems": true, "maxItems": 500}}}}}',
     '{"enabled": false, "daily_cap": 20, "who": {"mode": "all", "roles": ["team_leader"], "user_ids": []}}',
     'Urgent notices also by SMS to staff (§2.35): off by default, capped per person per day.', 'settings.manage');

-- One staff alert by SMS. Returns why it was not sent (off, not_chosen, no_phone, sms_off, cap) or null when queued.
create or replace function private.staff_sms(p_institution_id uuid, p_user_id uuid, p_title text, p_body text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    cfg jsonb := private.setting(p_institution_id, 'staff_sms');
    prov uuid;
    s public.sms_senders;
    phone text;
    body text;
    bid uuid;
    mid bigint;
    day_start timestamptz := ((now() at time zone private.inst_tz(p_institution_id))::date::timestamp at time zone private.inst_tz(p_institution_id));
begin
    if not coalesce((cfg ->> 'enabled')::boolean, false) then
        return 'off';
    end if;
    if not (exists (select 1 from public.memberships m where m.institution_id = p_institution_id and m.user_id = p_user_id
                    and m.status = 'active' and m.role_key in ('owner', 'admin'))
            or private.who_rule_allows(p_institution_id, p_user_id, coalesce(cfg -> 'who', '{"mode": "all"}'))) then
        return 'not_chosen';
    end if;
    select public.bd_mobile(p.phone) into phone from public.profiles p where p.id = p_user_id;
    if phone is null then
        return 'no_phone';
    end if;
    prov := private.sms_ready(p_institution_id);
    if prov is null or not coalesce((private.sms_cfg(p_institution_id) ->> 'enabled')::boolean, false)
       or not private.module_enabled(p_institution_id, 'sms') then
        return 'sms_off';
    end if;
    select * into s from public.sms_senders where institution_id = p_institution_id and provider_id = prov and is_active
    order by is_default desc, created_at limit 1;
    if s.id is null then
        return 'sms_off';
    end if;
    if (select count(*) from public.sms_messages x where x.user_id = p_user_id and x.institution_id = p_institution_id
        and x.created_at >= day_start) >= coalesce((cfg ->> 'daily_cap')::int, 20) then
        return 'cap';
    end if;
    body := left(btrim(p_title) || case when btrim(coalesce(p_body, '')) <> '' then ': ' || btrim(p_body) else '' end, 300);
    select b.id into bid from public.sms_batches b
    where b.institution_id = p_institution_id and b.audience = 'staff' and b.status = 'sending' and b.provider_id = prov
      and b.sender_ref = s.id and b.created_at >= day_start
    order by b.created_at desc limit 1;
    if bid is null then
        insert into public.sms_batches (institution_id, audience, name, message, sender_ref, sender_text, sender_kind, provider_id)
        values (p_institution_id, 'staff', 'Staff alerts', body, s.id, s.sender_id, s.kind, prov)
        returning id into bid;
    end if;
    insert into public.sms_messages (institution_id, batch_id, user_id, name, phone, body, parts)
    values (p_institution_id, bid, p_user_id, left(private.person_name(p_user_id), 120), phone, body, public.sms_parts(body))
    returning id into mid;
    update public.sms_batches set total = total + 1 where id = bid;
    perform private.sms_dispatch(mid);
    return null;
end
$$;

create or replace function private.notify(
    p_institution_id uuid,
    p_user_id uuid,
    p_kind text,
    p_title text,
    p_body text default '',
    p_data jsonb default '{}',
    p_dedupe text default null,
    p_urgent boolean default false)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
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
            coalesce(p_data, '{}'), p_dedupe, urgent,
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
$$;

-- For the settings screen: whether SMS is ready, today's staff alerts, and active members with no phone number.
create or replace function public.staff_sms_status()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() or not public.has_permission('settings.manage') then
        raise exception 'You don''t have permission to change this setting.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'sms_ready', private.sms_ready(inst) is not null and coalesce((private.sms_cfg(inst) ->> 'enabled')::boolean, false)
                     and private.module_enabled(inst, 'sms'),
        'today', (select count(*) from public.sms_messages x where x.institution_id = inst and x.user_id is not null
                  and x.created_at >= ((now() at time zone private.inst_tz(inst))::date::timestamp at time zone private.inst_tz(inst))),
        'no_phone', coalesce((select jsonb_agg(coalesce(private.person_name(m.user_id), '—') order by private.person_name(m.user_id))
                     from public.memberships m left join public.profiles p on p.id = m.user_id
                     where m.institution_id = inst and m.status = 'active' and public.bd_mobile(p.phone) is null), '[]'));
end
$$;

revoke execute on function private.staff_sms(uuid, uuid, text, text) from public, anon, authenticated;
revoke all on function public.staff_sms_status() from public, anon;
grant execute on function public.staff_sms_status() to authenticated;
