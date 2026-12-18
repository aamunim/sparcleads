-- Settings → Communication, first part (D233): the Messaging rules screen (§1.25.7 item 2).
-- The policy itself (messaging_policy, §1.25.10) and the gate that uses it came with 1-I1; this adds
-- one call that loads the screen, one that checks and saves it, and the STOP link at the end of
-- promotional SMS (optout_link_in_promo), which was a setting with no effect until now.

-- ---------------------------------------------------------------------------
-- Checks the schema cannot make (§1.25.7 additions)
-- ---------------------------------------------------------------------------

-- Minutes since midnight of "HH:MM".
create or replace function private.hhmm_minutes(p text)
returns integer
language sql
immutable
set search_path = ''
as $$
    select split_part(p, ':', 1)::integer * 60 + split_part(p, ':', 2)::integer
$$;

-- Trims and lower-cases the stop words and drops repeats, so "STOP " and "stop" are one word.
create or replace function private.messaging_policy_norm(p jsonb)
returns jsonb
language sql
immutable
set search_path = ''
as $$
    select case when jsonb_typeof(p -> 'keywords') = 'object' then
        jsonb_set(p, '{keywords}', (
            select coalesce(jsonb_object_agg(k.list, (
                select coalesce(jsonb_agg(w order by first_at), '[]'::jsonb)
                from (
                    select lower(btrim(x.v)) as w, min(x.o) as first_at
                    from jsonb_array_elements_text(k.arr) with ordinality as x(v, o)
                    where btrim(x.v) <> ''
                    group by lower(btrim(x.v))
                ) d)), '{}'::jsonb)
            from jsonb_each(p -> 'keywords') as k(list, arr)
            where jsonb_typeof(k.arr) = 'array'))
    else p end
$$;

-- The first problem with a policy, in plain words, or null when it is fine.
create or replace function private.messaging_policy_problem(p jsonb)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
    w text;
    s integer;
    e integer;
    dup text;
begin
    foreach w in array array['promo_window', 'transactional_window'] loop
        if p ? w then
            begin
                s := private.hhmm_minutes(p -> w ->> 'start');
                e := private.hhmm_minutes(p -> w ->> 'end');
            exception when others then
                return 'Sending hours must be times like 09:00.';
            end;
            if s is null or e is null then
                return 'Sending hours need a start and an end.';
            end if;
            if e <= s then
                return 'End must be after start.';
            end if;
            if e - s < 60 then
                return 'Sending hours must be at least 1 hour.';
            end if;
        end if;
    end loop;
    if p ? 'keywords' then
        if jsonb_array_length(coalesce(p -> 'keywords' -> 'stop', '[]'::jsonb)) = 0 then
            return 'Keep at least one stop word.';
        end if;
        select a.v into dup
        from jsonb_each(p -> 'keywords') as k(list, arr), jsonb_array_elements_text(k.arr) as a(v)
        group by a.v
        having count(distinct k.list) > 1
        limit 1;
        if dup is not null then
            return format('"%s" is in two lists. A word can only be in one.', dup);
        end if;
    end if;
    return null;
end
$$;

-- ---------------------------------------------------------------------------
-- The screen
-- ---------------------------------------------------------------------------

create or replace function public.messaging_rules()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    def public.setting_definitions;
    cur public.app_settings;
    host text := (select value from private.platform_config where key = 'web_host');
    slug text := (select i.slug from public.institutions i where i.id = inst);
    link jsonb;
begin
    if inst is null or not public.is_active_member() or not public.has_permission('config.messaging') then
        raise exception 'You don''t have permission to see messaging rules.' using errcode = '42501';
    end if;
    select * into def from public.setting_definitions where key = 'messaging_policy';
    select * into cur from public.app_settings where institution_id = inst and key = 'messaging_policy';
    -- the reply link is made the first time anyone opens the screen
    insert into public.inbound_channels (institution_id, channel) values (inst, 'sms') on conflict do nothing;
    select jsonb_build_object('token', c.token, 'created_at', c.created_at, 'last_received_at', c.last_received_at)
    into link from public.inbound_channels c where c.institution_id = inst and c.channel = 'sms';
    return jsonb_build_object(
        'policy', def.default_value || coalesce(cur.value, '{}'::jsonb),
        'version', coalesce(cur.version, 0),
        'defaults', def.default_value,
        'can_edit', public.can_write(),
        'inbound', link,
        'stop_link_example', case when host is not null then 'https://' || host || '/i/' || slug || '/stop/Ab12Cd34Ef56' end,
        'stats', jsonb_build_object(
            'opted_out', (select count(*) from public.contact_consent c
                where c.institution_id = inst and c.channel = 'sms' and c.status in ('opted_out', 'opted_out_all')),
            'suppressed_7d', (select count(*) from public.send_suppressions s
                where s.institution_id = inst and s.created_at > now() - interval '7 days'),
            'waiting', (select count(*) from public.message_ledger m
                where m.institution_id = inst and m.status = 'queued' and m.send_at > now())));
end
$$;

-- Checks, tidies and saves the policy; p_version guards against two admins overwriting each other.
create or replace function public.messaging_rules_save(p jsonb, p_version integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    pol jsonb;
    problem text;
begin
    if not public.has_permission('config.messaging') then
        raise exception 'You don''t have permission to change messaging rules.' using errcode = '42501';
    end if;
    if jsonb_typeof(p) is distinct from 'object' then
        raise exception 'Nothing to save.' using errcode = '22023';
    end if;
    pol := private.messaging_policy_norm(p);
    problem := private.messaging_policy_problem(pol);
    if problem is not null then
        raise exception '%', problem using errcode = '22023';
    end if;
    begin
        perform public.set_setting('messaging_policy', pol, p_version);
    exception when invalid_parameter_value then
        raise exception 'Some values are out of range. Check the numbers (0–50) and the reply text length.' using errcode = '22023';
    end;
    return public.messaging_rules();
end
$$;

-- ---------------------------------------------------------------------------
-- STOP link at the end of promotional SMS (§1.25.5 item 3)
-- ---------------------------------------------------------------------------

-- Every path that queues an SMS goes through sms_messages with the gate's ledger row, so one
-- trigger covers the SMS Center, automation rules and anything added later.
create or replace function private.sms_stop_link()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    led public.message_ledger;
    host text;
    suffix text;
begin
    if new.ledger_id is null then
        return new;
    end if;
    select * into led from public.message_ledger where id = new.ledger_id;
    if not found or led.class <> 'promotional'
        or not coalesce((private.setting(new.institution_id, 'messaging_policy') ->> 'optout_link_in_promo')::boolean, false) then
        return new;
    end if;
    host := (select value from private.platform_config where key = 'web_host');
    if host is null then
        return new;
    end if;
    suffix := ' Stop: https://' || host || '/i/' || (select i.slug from public.institutions i where i.id = new.institution_id)
        || '/stop/' || (select c.optout_token from public.contact_points c where c.id = led.contact_point_id);
    if suffix is null or position(suffix in new.body) > 0 then
        return new;
    end if;
    new.body := left(new.body, 1600 - length(suffix)) || suffix;
    new.parts := public.sms_parts(new.body);
    return new;
end
$$;

create trigger sms_messages_stop_link before insert on public.sms_messages
    for each row execute function private.sms_stop_link();

revoke execute on function private.hhmm_minutes(text), private.messaging_policy_norm(jsonb),
    private.messaging_policy_problem(jsonb), private.sms_stop_link() from public, anon, authenticated;
revoke execute on function public.messaging_rules(), public.messaging_rules_save(jsonb, integer) from public, anon;
grant execute on function public.messaging_rules(), public.messaging_rules_save(jsonb, integer) to authenticated;
