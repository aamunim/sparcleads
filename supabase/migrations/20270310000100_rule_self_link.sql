-- An automation rule can send the applicant's own page (D355, continues D202 and D232): the action `self_link` makes the
-- link and sends it by SMS. It skips a lead that already has a link from staff, because a new one switches the old one off.

create or replace function private.rule_action_permission(p_type text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case p_type
        when 'assign' then 'leads.assign'
        when 'stage' then 'leads.edit_all'
        when 'tag_add' then 'leads.edit_all'
        when 'tag_remove' then 'leads.edit_all'
        when 'field' then 'leads.edit_all'
        when 'self_link' then 'leads.edit_all'
        when 'next_call' then 'leads.edit_all' end
$$;

create or replace function private.rule_check_action(p_institution_id uuid, a jsonb, p_strict boolean)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    ty text := a ->> 'type';
    perm text;
begin
    if ty not in ('next_call', 'stage', 'assign', 'tag_add', 'tag_remove', 'field', 'sms', 'email', 'notify', 'escalate', 'self_link') then
        raise exception 'Unknown action.' using errcode = '22023';
    end if;
    perm := private.rule_action_permission(ty);
    if perm is not null and auth.uid() is not null and not public.has_permission(perm) then
        raise exception 'You can''t add an action you are not allowed to do yourself.' using errcode = '42501';
    end if;
    if ty = 'next_call' then
        if coalesce(a ->> 'unit', '') not in ('minutes', 'hours', 'days')
           or private.rule_int(a -> 'n', 0, case a ->> 'unit' when 'minutes' then 1440 when 'hours' then 720 else 90 end) is null
           or (a ->> 'unit' = 'days' and not private.rule_clock_ok(a -> 'at'))
           or (a ->> 'unit' <> 'days' and private.rule_int(a -> 'n', 1, 1440) is null)
           or length(coalesce(a ->> 'note', '')) > 200 then
            raise exception 'Set when the next call is.' using errcode = '22023';
        end if;
    elsif ty = 'stage' then
        if not private.rule_uuid_ok(a -> 'stage_id') or not exists (select 1 from public.pipeline_stages s
                where s.institution_id = p_institution_id and s.id = (a ->> 'stage_id')::uuid and s.kind = 'open') then
            raise exception 'Pick an open stage to move to.' using errcode = '22023';
        end if;
    elsif ty = 'assign' then
        if coalesce(a ->> 'to', '') not in ('user', 'team', 'round_robin') then
            raise exception 'Choose a person, a team or turns in a team.' using errcode = '22023';
        end if;
        if a ->> 'to' = 'user' and (p_strict or a ? 'user_id') and not exists (select 1 from public.memberships m
                where m.institution_id = p_institution_id and private.rule_uuid_ok(a -> 'user_id')
                  and m.user_id = (a ->> 'user_id')::uuid and m.status = 'active') then
            raise exception 'Pick an active member.' using errcode = '22023';
        end if;
        if a ->> 'to' in ('team', 'round_robin') and (p_strict or a ? 'team_id') and not exists (select 1 from public.teams g
                where g.institution_id = p_institution_id and private.rule_uuid_ok(a -> 'team_id')
                  and g.id = (a ->> 'team_id')::uuid and g.archived_at is null) then
            raise exception 'Pick a team.' using errcode = '22023';
        end if;
    elsif ty in ('tag_add', 'tag_remove') then
        if not private.rule_uuid_ok(a -> 'tag_id') or not exists (select 1 from public.tags g
                where g.institution_id = p_institution_id and g.id = (a ->> 'tag_id')::uuid) then
            raise exception 'Pick a tag.' using errcode = '22023';
        end if;
    elsif ty = 'field' then
        if a ->> 'key' = 'rating' then
            if coalesce(a ->> 'value', '') not in ('hot', 'warm', 'cold') then
                raise exception 'Pick hot, warm or cold.' using errcode = '22023';
            end if;
        elsif not exists (select 1 from public.custom_field_defs f where f.institution_id = p_institution_id and f.entity = 'lead'
                and f.archived_at is null and f.key = a ->> 'key'
                and f.type in ('text', 'long_text', 'integer', 'decimal', 'dropdown', 'yes_no', 'date'))
           or length(coalesce(a ->> 'value', '')) > 200 then
            raise exception 'Pick a field and its new value.' using errcode = '22023';
        end if;
    elsif ty in ('sms', 'email') then
        if (p_strict or a ? 'template_id') and not exists (select 1 from public.message_templates m
                where m.institution_id = p_institution_id and private.rule_uuid_ok(a -> 'template_id')
                  and m.id = (a ->> 'template_id')::uuid and m.is_active and m.is_shared and ty = any (m.channels)) then
            raise exception 'Pick a shared % template.', upper(ty) using errcode = '22023';
        end if;
    elsif ty = 'notify' then
        if coalesce(a ->> 'to', '') not in ('owner', 'team_lead', 'user', 'admins') then
            raise exception 'Choose who hears about it.' using errcode = '22023';
        end if;
        if a ->> 'to' = 'user' and (p_strict or a ? 'user_id') and not exists (select 1 from public.memberships m
                where m.institution_id = p_institution_id and private.rule_uuid_ok(a -> 'user_id')
                  and m.user_id = (a ->> 'user_id')::uuid and m.status = 'active') then
            raise exception 'Pick an active member.' using errcode = '22023';
        end if;
        if length(coalesce(a ->> 'text', '')) > 200 then
            raise exception 'Keep the notice to 200 letters.' using errcode = '22023';
        end if;
    end if;
end
$$;

create or replace function public.rule_options()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.rules_need();
begin
    return jsonb_build_object(
        'stages', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'kind', kind) order by sort_order)
                            from public.pipeline_stages where institution_id = inst and is_active), '[]'),
        'sources', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by sort_order, name)
                             from public.lead_sources where institution_id = inst and is_active), '[]'),
        'courses', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name)
                             from public.courses where institution_id = inst and is_active), '[]'),
        'branches', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name)
                              from public.branches where institution_id = inst and is_active), '[]'),
        'tags', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by sort_order, name)
                          from public.tags where institution_id = inst and is_active), '[]'),
        'members', coalesce((select jsonb_agg(jsonb_build_object('id', m.user_id, 'name', coalesce(private.person_name(m.user_id), '—'))
                                              order by private.person_name(m.user_id))
                             from public.memberships m where m.institution_id = inst and m.status = 'active'), '[]'),
        'teams', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name)
                           from public.teams where institution_id = inst and archived_at is null), '[]'),
        'templates', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'channels', channels) order by sort_order, name)
                               from public.message_templates where institution_id = inst and is_active and is_shared
                                 and channels && array['sms', 'email']), '[]'),
        'fields', coalesce((select jsonb_agg(jsonb_build_object('key', key, 'label_en', label_en, 'label_bn', label_bn, 'type', type,
                                'options', config -> 'options') order by sort)
                            from public.custom_field_defs where institution_id = inst and entity = 'lead' and archived_at is null
                              and type in ('text', 'long_text', 'integer', 'decimal', 'dropdown', 'yes_no', 'date')), '[]'),
        'can', jsonb_build_object('self_link', private.module_enabled(inst, 'self_service')
                and exists (select 1 from private.platform_config where key = 'web_host'),
            'assign', public.has_permission('leads.assign'), 'edit', public.has_permission('leads.edit_all'),
            'sms', private.sms_ready(inst) is not null and coalesce((private.sms_cfg(inst) ->> 'enabled')::boolean, false),
            'email', private.email_ready(inst) is not null and coalesce((private.email_cfg(inst) ->> 'enabled')::boolean, false)));
end
$$;

create or replace function private.rule_do(r public.rules, p_lead uuid, a jsonb, p_dry boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := r.institution_id;
    l public.leads;
    ty text := a ->> 'type';
    kind text;
    who uuid;
    tm uuid[];
    t public.message_templates;
    pt uuid;
    gate jsonb;
    phone text;
    body text;
    s public.sms_senders;
    prov uuid;
    bid uuid;
    course text;
    tok text;
    host text;
    stage text;
    texts jsonb;
    lim integer := coalesce((r.limits ->> 'max_messages')::int, 500);
    today date := (now() at time zone private.inst_tz(r.institution_id))::date;
    ok text := case when p_dry then 'would' else 'done' end;
begin
    select * into l from public.leads where id = p_lead;
    select st.kind, st.name into kind, stage from public.pipeline_stages st where st.id = l.stage_id;

    if ty = 'next_call' then
        if kind in ('won', 'cancelled') then
            return private.rule_step(ty, 'skipped', 'closed', null);
        end if;
        if not p_dry then
            perform private.schedule_follow_up(inst, l.id, private.rule_due(inst, a), a ->> 'note', case when kind = 'lost' then 'revive' end, null);
        end if;
        return private.rule_step(ty, ok, null, to_char(private.rule_due(inst, a) at time zone private.inst_tz(inst), 'YYYY-MM-DD HH24:MI'));

    elsif ty = 'stage' then
        if kind <> 'open' then
            return private.rule_step(ty, 'skipped', 'closed', null);
        end if;
        if l.stage_id = (a ->> 'stage_id')::uuid then
            return private.rule_step(ty, 'skipped', 'same', null);
        end if;
        select st.name into stage from public.pipeline_stages st
        where st.id = (a ->> 'stage_id')::uuid and st.institution_id = inst and st.kind = 'open' and st.is_active;
        if stage is null then
            return private.rule_step(ty, 'error', 'stage_gone', null);
        end if;
        if not p_dry then
            update public.leads set stage_id = (a ->> 'stage_id')::uuid where id = l.id;
        end if;
        return private.rule_step(ty, ok, null, stage);

    elsif ty = 'assign' then
        if not coalesce((private.assignment_policy(inst) ->> 'enabled')::boolean, true) then
            return private.rule_step(ty, 'skipped', 'assign_off', null);
        end if;
        if a ->> 'to' = 'user' then
            who := (select m.user_id from public.memberships m where m.institution_id = inst and m.status = 'active'
                    and m.user_id = (a ->> 'user_id')::uuid);
        else
            select array_agg(tmm.user_id order by tmm.user_id) into tm
            from public.team_members tmm join public.memberships m on m.institution_id = tmm.institution_id and m.user_id = tmm.user_id
            join public.teams g on g.id = tmm.team_id
            where tmm.team_id = (a ->> 'team_id')::uuid and tmm.institution_id = inst and tmm.valid_to is null
              and m.status = 'active' and g.archived_at is null;
            if coalesce(cardinality(tm), 0) > 0 then
                if a ->> 'to' = 'round_robin' then
                    who := tm[(r.rr_index % cardinality(tm)) + 1];
                    if not p_dry then
                        update public.rules set rr_index = rr_index + 1 where id = r.id;
                    end if;
                else
                    select u into who from unnest(tm) u
                    order by (select count(*) from public.leads x join public.pipeline_stages xs on xs.id = x.stage_id
                              where x.institution_id = inst and x.assigned_to = u and x.deleted_at is null and xs.kind = 'open'), u
                    limit 1;
                end if;
            end if;
        end if;
        if who is null then
            return private.rule_step(ty, 'error', 'nobody', null);
        end if;
        if l.assigned_to = who then
            return private.rule_step(ty, 'skipped', 'same', private.person_name(who));
        end if;
        if not p_dry then
            update public.leads set assigned_to = who, assignment_method = 'rule' where id = l.id;
        end if;
        return private.rule_step(ty, ok, null, private.person_name(who));

    elsif ty in ('tag_add', 'tag_remove') then
        if not exists (select 1 from public.tags g where g.id = (a ->> 'tag_id')::uuid and g.institution_id = inst) then
            return private.rule_step(ty, 'error', 'tag_gone', null);
        end if;
        if (ty = 'tag_add') = exists (select 1 from public.lead_tags x where x.lead_id = l.id and x.tag_id = (a ->> 'tag_id')::uuid) then
            return private.rule_step(ty, 'skipped', 'same', (select name from public.tags where id = (a ->> 'tag_id')::uuid));
        end if;
        if not p_dry then
            if ty = 'tag_add' then
                insert into public.lead_tags (lead_id, tag_id, institution_id) values (l.id, (a ->> 'tag_id')::uuid, inst)
                on conflict do nothing;
            else
                delete from public.lead_tags where lead_id = l.id and tag_id = (a ->> 'tag_id')::uuid;
            end if;
        end if;
        return private.rule_step(ty, ok, null, (select name from public.tags where id = (a ->> 'tag_id')::uuid));

    elsif ty = 'field' then
        if a ->> 'key' = 'rating' then
            if l.rating is not distinct from a ->> 'value' then
                return private.rule_step(ty, 'skipped', 'same', null);
            end if;
            if not p_dry then
                update public.leads set rating = a ->> 'value' where id = l.id;
            end if;
        else
            if not exists (select 1 from public.custom_field_defs f where f.institution_id = inst and f.entity = 'lead'
                           and f.key = a ->> 'key' and f.archived_at is null) then
                return private.rule_step(ty, 'error', 'field_gone', null);
            end if;
            if l.custom ->> (a ->> 'key') is not distinct from a ->> 'value' then
                return private.rule_step(ty, 'skipped', 'same', null);
            end if;
            if not p_dry then
                update public.leads set custom = custom || jsonb_build_object(a ->> 'key', a -> 'value') where id = l.id;
            end if;
        end if;
        return private.rule_step(ty, ok, null, a ->> 'value');

    elsif ty in ('sms', 'email', 'self_link') then
        if ty = 'self_link' then
            -- the applicant's own page (D355): the same link staff send, by SMS, as a service message
            host := (select value from private.platform_config where key = 'web_host');
            if host is null or not private.module_enabled(inst, 'self_service') then
                return private.rule_step(ty, 'error', 'self_off', null);
            end if;
            if l.cancelled_at is not null or (l.admitted_at is not null and l.admitted_at < now() - interval '30 days') then
                return private.rule_step(ty, 'skipped', 'closed', null);
            end if;
            -- a new link would switch off the one the family already has
            if exists (select 1 from public.self_service_links k where k.institution_id = inst and k.lead_id = l.id
                       and k.for_phone is null and k.revoked_at is null and k.expires_at > now()) then
                return private.rule_step(ty, 'skipped', 'has_link', null);
            end if;
            tok := private.random_token();
            t.category := 'transactional';
            t.body := left((select coalesce(nullif(btrim(private.setting(inst, 'branding') ->> 'short_name'), ''), i.name)
                            from public.institutions i where i.id = inst), 60) || ': আপনার আবেদনের পাতা https://' || host || '/a/';
        else
            select * into t from public.message_templates m
            where m.id = nullif(a ->> 'template_id', '')::uuid and m.institution_id = inst and m.is_active and ty = any (m.channels);
            if t.id is null then
                return private.rule_step(ty, 'error', 'template_gone', null);
            end if;
        end if;
        if r.msg_day = today and r.msg_count >= lim then
            return private.rule_step(ty, 'skipped', 'day_limit', t.name);
        end if;
        select c.name into course from public.courses c where c.id = coalesce(l.admitted_course_id, l.pipeline_course_id, l.course_ids[1]);
        body := private.sms_fill(t.body, l.name, course, stage, l.student_ref,
            case when l.admitted_at is not null then l.fee_due end, private.person_name(l.assigned_to),
            (select coalesce(p.phone, p.whatsapp_number) from public.profiles p where p.id = l.assigned_to));
        if ty = 'self_link' then
            body := t.body || tok;
        end if;
        if ty in ('sms', 'self_link') then
            prov := private.sms_ready(inst);
            if prov is null or not coalesce((private.sms_cfg(inst) ->> 'enabled')::boolean, false)
               or not private.module_enabled(inst, 'sms') then
                return private.rule_step(ty, 'error', 'sms_off', t.name);
            end if;
            select * into s from public.sms_senders where institution_id = inst and provider_id = prov and is_active
            order by is_default desc, created_at limit 1;
            if s.id is null then
                return private.rule_step(ty, 'error', 'sms_off', t.name);
            end if;
            phone := coalesce(public.bd_mobile(l.phone), public.bd_mobile(l.alt_phone));
            if phone is null then
                return private.rule_step(ty, 'skipped', 'no_number', t.name);
            end if;
            if p_dry then
                gate := jsonb_build_object('reason', private.sms_gate_peek(inst, phone));
                pt := private.contact_point(inst, 'phone', phone, false);
                if ty = 'self_link' and (pt is not null or gate ->> 'reason' is distinct from 'blocked') then
                    -- the page is a service message, so the rules for promotion do not count
                    gate := case when pt is null then '{}'
                                 else private.can_message(inst, pt, 'sms', 'transactional', now()) end;
                end if;
                if gate ->> 'reason' is not null then
                    return private.rule_step(ty, 'skipped', gate ->> 'reason', t.name);
                end if;
                return private.rule_step(ty, ok, null, t.name);
            end if;
            pt := private.contact_point(inst, 'phone', phone, true);
            gate := private.message_reserve(inst, pt, 'sms', private.email_class(t.category), 'automation', r.id::text, 'rule', now());
            if not coalesce((gate ->> 'allow')::boolean, false) then
                return private.rule_step(ty, 'skipped', coalesce(gate ->> 'reason', 'blocked'), t.name);
            end if;
            body := left(body, 1600);
            if ty = 'self_link' then
                insert into public.self_service_links (institution_id, lead_id, token_hash, expires_at)
                values (inst, l.id, private.sha256_hex(tok),
                    now() + make_interval(days => (private.self_cfg(inst) ->> 'expiry_days')::int));
            end if;
            select b.id into bid from public.sms_batches b
            where b.rule_id = r.id and b.status = 'sending' and b.provider_id = prov and b.sender_ref = s.id
              and b.created_at >= (today::timestamp at time zone private.inst_tz(inst))
            order by b.created_at desc limit 1;
            if bid is null then
                insert into public.sms_batches (institution_id, audience, name, message, sender_ref, sender_text, sender_kind, provider_id, rule_id)
                values (inst, 'rule', left(r.name, 80), left(t.body, 1000), s.id, s.sender_id, s.kind, prov, r.id)
                returning id into bid;
            end if;
            insert into public.sms_messages (institution_id, batch_id, lead_id, name, phone, body, parts, ledger_id, not_before)
            values (inst, bid, l.id, left(l.name, 120), phone, body, public.sms_parts(body), (gate ->> 'ledger_id')::bigint,
                nullif(gate ->> 'not_before', '')::timestamptz);
            update public.sms_batches set total = total + 1 where id = bid;
        else
            prov := private.email_ready(inst);
            if prov is null or not coalesce((private.email_cfg(inst) ->> 'enabled')::boolean, false) then
                return private.rule_step(ty, 'error', 'email_off', t.name);
            end if;
            phone := private.email_norm(l.email);
            if phone is null then
                return private.rule_step(ty, 'skipped', 'no_email', t.name);
            end if;
            if exists (select 1 from public.email_suppressions x where x.institution_id = inst and x.email = phone
                       and (x.until is null or x.until > now())) then
                return private.rule_step(ty, 'skipped', 'bounced', t.name);
            end if;
            pt := private.contact_point(inst, 'email', phone, not p_dry);
            if p_dry then
                gate := case when pt is null then jsonb_build_object('allow', true)
                             else private.can_message(inst, pt, 'email', private.email_class(t.category), now()) end;
                if not coalesce((gate ->> 'allow')::boolean, false) then
                    return private.rule_step(ty, 'skipped', coalesce(gate ->> 'reason', 'blocked'), t.name);
                end if;
                return private.rule_step(ty, ok, null, t.name);
            end if;
            gate := private.message_reserve(inst, pt, 'email', private.email_class(t.category), 'automation', r.id::text, 'rule', now());
            if not coalesce((gate ->> 'allow')::boolean, false) then
                return private.rule_step(ty, 'skipped', coalesce(gate ->> 'reason', 'blocked'), t.name);
            end if;
            insert into public.email_messages (institution_id, lead_id, template_id, provider_id, category, to_email, subject, body,
                ledger_id, not_before)
            values (inst, l.id, t.id, prov, t.category, phone, left(coalesce(nullif(btrim(t.subject), ''), t.name), 150), left(body, 20000),
                (gate ->> 'ledger_id')::bigint, nullif(gate ->> 'not_before', '')::timestamptz);
        end if;
        if not p_dry then
            update public.rules set msg_count = case when msg_day = today then msg_count + 1 else 1 end, msg_day = today where id = r.id;
            update public.message_templates set use_count = use_count + 1, last_used_at = now() where id = t.id;
        end if;
        return private.rule_step(ty, ok, null, t.name);

    elsif ty in ('notify', 'escalate') then
        if ty = 'escalate' or a ->> 'to' = 'team_lead' then
            if l.assigned_to is null then
                return private.rule_step(ty, 'error', 'no_owner', null);
            end if;
            tm := array_remove(array[private.rule_team_lead(inst, l.assigned_to)], null);
            if cardinality(tm) = 0 then
                return private.rule_step(ty, 'error', 'no_team_lead', null);
            end if;
        elsif a ->> 'to' = 'owner' then
            if l.assigned_to is null then
                return private.rule_step(ty, 'error', 'no_owner', null);
            end if;
            tm := array[l.assigned_to];
        elsif a ->> 'to' = 'user' then
            tm := array(select m.user_id from public.memberships m where m.institution_id = inst and m.status = 'active'
                        and m.user_id = (a ->> 'user_id')::uuid);
        else
            tm := array(select m.user_id from public.memberships m where m.institution_id = inst and m.status = 'active'
                        and m.role_key in ('owner', 'admin'));
        end if;
        if coalesce(cardinality(tm), 0) = 0 then
            return private.rule_step(ty, 'error', 'nobody', null);
        end if;
        if not p_dry then
            texts := jsonb_build_object(
                'en', jsonb_build_object('title', '⚙️ ' || case when ty = 'escalate' then 'Needs you: ' else '' end || l.name,
                    'body', coalesce(nullif(btrim(a ->> 'text'), ''), 'Rule "' || r.name || '"')),
                'bn', jsonb_build_object('title', '⚙️ ' || case when ty = 'escalate' then 'আপনাকে দেখতে হবে: ' else '' end || l.name,
                    'body', coalesce(nullif(btrim(a ->> 'text'), ''), 'নিয়ম "' || r.name || '"')));
            perform private.notify_i18n(inst, u, 'rule_notify', texts, jsonb_build_object('lead_id', l.id, 'rule_id', r.id),
                'rule:' || r.id || ':' || l.id || ':' || u || ':' || extract(epoch from now())::bigint, ty = 'escalate')
            from unnest(tm) u;
        end if;
        return private.rule_step(ty, ok, null, (select string_agg(private.person_name(u), ', ') from unnest(tm) u));
    end if;
    return private.rule_step(ty, 'error', 'unknown', null);
exception when others then
    return private.rule_step(ty, 'error', 'failed', left(sqlerrm, 200));
end
$$;
