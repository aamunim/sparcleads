-- Rollback for 20270115000100_rule_wait_branch.sql: rules go back to plain conditions and actions; runs waiting
-- after a Wait step are dropped.
create or replace function private.rule_check_def(p_institution_id uuid, p jsonb, p_strict boolean)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    t jsonb := p -> 'trigger';
    a jsonb;
    c jsonb;
    ty text;
    perm text;
begin
    if length(btrim(coalesce(p ->> 'name', ''))) not between 1 and 80 then
        raise exception 'Give the rule a name (up to 80 letters).' using errcode = '22023';
    end if;
    if jsonb_typeof(t) is distinct from 'object' or coalesce(t ->> 'type', '') not in ('lead_added', 'stage_changed', 'call_saved', 'no_contact', 'overdue',
            'not_called', 'visit', 'fee_paid', 'admitted', 'admission_cancelled', 'referral') then
        raise exception 'Choose when the rule runs.' using errcode = '22023';
    end if;
    case t ->> 'type'
        when 'lead_added' then
            if t ? 'source_id' and jsonb_typeof(t -> 'source_id') <> 'null' and not exists (select 1 from public.lead_sources s
                    where s.institution_id = p_institution_id and private.rule_uuid_ok(t -> 'source_id') and s.id = (t ->> 'source_id')::uuid) then
                raise exception 'That source is not on the list.' using errcode = '22023';
            end if;
        when 'stage_changed' then
            if t ? 'to' and jsonb_typeof(t -> 'to') <> 'null' and not exists (select 1 from public.pipeline_stages s
                    where s.institution_id = p_institution_id and private.rule_uuid_ok(t -> 'to') and s.id = (t ->> 'to')::uuid) then
                raise exception 'That stage is not on the list.' using errcode = '22023';
            end if;
        when 'call_saved' then
            if t ? 'outcome' and jsonb_typeof(t -> 'outcome') <> 'null' and t ->> 'outcome' not in ('connected', 'no_answer', 'busy',
                    'switched_off', 'wrong_number', 'call_back', 'missed', 'rejected') then
                raise exception 'Choose a call result.' using errcode = '22023';
            end if;
        when 'no_contact' then
            if private.rule_int(t -> 'days', 1, 365) is null then
                raise exception 'Days without contact must be 1 to 365.' using errcode = '22023';
            end if;
        when 'overdue' then
            if private.rule_int(t -> 'hours', 1, 720) is null then
                raise exception 'Hours past the next call must be 1 to 720.' using errcode = '22023';
            end if;
        when 'not_called' then
            if private.rule_int(t -> 'hours', 1, 720) is null then
                raise exception 'Hours without a call must be 1 to 720.' using errcode = '22023';
            end if;
        when 'visit' then
            if coalesce(t ->> 'status', '') not in ('planned', 'visited', 'missed') then
                raise exception 'Choose planned, visited or no-show.' using errcode = '22023';
            end if;
        when 'fee_paid' then
            if t ? 'full' and jsonb_typeof(t -> 'full') not in ('boolean', 'null') then
                raise exception 'Choose any payment or the fee paid in full.' using errcode = '22023';
            end if;
        else null;
    end case;

    if jsonb_typeof(p -> 'conditions') <> 'array' or jsonb_array_length(p -> 'conditions') > 10 then
        raise exception 'Add up to 10 conditions.' using errcode = '22023';
    end if;
    for c in select * from jsonb_array_elements(p -> 'conditions') loop
        ty := c ->> 'type';
        if ty in ('stage', 'course', 'source', 'branch', 'owner') then
            if cardinality(private.rule_uuids(c -> 'ids')) = 0 then
                raise exception 'Pick at least one item for each condition.' using errcode = '22023';
            end if;
        elsif ty = 'rating' then
            if jsonb_typeof(c -> 'values') <> 'array' or jsonb_array_length(c -> 'values') = 0
               or exists (select 1 from jsonb_array_elements_text(c -> 'values') v where v not in ('hot', 'warm', 'cold')) then
                raise exception 'Pick hot, warm or cold.' using errcode = '22023';
            end if;
        elsif ty = 'tag' then
            if not private.rule_uuid_ok(c -> 'id') or not exists (select 1 from public.tags g
                    where g.institution_id = p_institution_id and g.id = (c ->> 'id')::uuid) then
                raise exception 'Pick a tag.' using errcode = '22023';
            end if;
        elsif ty = 'field' then
            if not exists (select 1 from public.custom_field_defs f where f.institution_id = p_institution_id and f.entity = 'lead'
                    and f.archived_at is null and f.key = c ->> 'key')
               or coalesce(c ->> 'op', '') not in ('eq', 'empty', 'not_empty')
               or (c ->> 'op' = 'eq' and length(coalesce(c ->> 'value', '')) not between 1 and 200) then
                raise exception 'Pick a field and what it should be.' using errcode = '22023';
            end if;
        elsif ty = 'time' then
            if not private.rule_clock_ok(c -> 'from') or not private.rule_clock_ok(c -> 'to') then
                raise exception 'Give the time of day as from and to.' using errcode = '22023';
            end if;
        elsif ty = 'day' then
            if jsonb_typeof(c -> 'working') <> 'boolean' then
                raise exception 'Choose working day or holiday.' using errcode = '22023';
            end if;
        else
            raise exception 'Unknown condition.' using errcode = '22023';
        end if;
    end loop;

    if jsonb_typeof(p -> 'actions') <> 'array' or jsonb_array_length(p -> 'actions') > 20 then
        raise exception 'Add up to 20 actions.' using errcode = '22023';
    end if;
    if p_strict and jsonb_array_length(p -> 'actions') = 0 then
        raise exception 'Add at least one action.' using errcode = '22023';
    end if;
    for a in select * from jsonb_array_elements(p -> 'actions') loop
        ty := a ->> 'type';
        if ty not in ('next_call', 'stage', 'assign', 'tag_add', 'tag_remove', 'field', 'sms', 'email', 'notify', 'escalate') then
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
    end loop;

    if jsonb_typeof(coalesce(p -> 'limits', '{}')) <> 'object'
       or (p -> 'limits' ? 'once_days' and private.rule_int(p -> 'limits' -> 'once_days', 0, 365) is null)
       or (p -> 'limits' ? 'max_messages' and private.rule_int(p -> 'limits' -> 'max_messages', 1, 500) is null) then
        raise exception 'Once per lead is 0 to 365 days; messages per day are 1 to 500.' using errcode = '22023';
    end if;
end
$$;

create or replace function private.rule_conditions_fail(p_conditions jsonb, l public.leads)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    c jsonb;
    ok boolean;
    local timestamp := now() at time zone private.inst_tz(l.institution_id);
    v text;
begin
    for c in select * from jsonb_array_elements(coalesce(p_conditions, '[]')) loop
        ok := case c ->> 'type'
            when 'stage' then l.stage_id = any (private.rule_uuids(c -> 'ids'))
            when 'rating' then l.rating is not null and c -> 'values' ? l.rating
            when 'course' then l.course_ids && private.rule_uuids(c -> 'ids') or l.pipeline_course_id = any (private.rule_uuids(c -> 'ids'))
                               or l.admitted_course_id = any (private.rule_uuids(c -> 'ids'))
            when 'source' then l.source_id = any (private.rule_uuids(c -> 'ids'))
            when 'branch' then l.branch_id = any (private.rule_uuids(c -> 'ids'))
            when 'owner' then l.assigned_to = any (private.rule_uuids(c -> 'ids'))
            when 'tag' then exists (select 1 from public.lead_tags t where t.lead_id = l.id and t.tag_id = (c ->> 'id')::uuid)
                            = coalesce((c ->> 'has')::boolean, true)
            when 'time' then case when (c ->> 'from')::time <= (c ->> 'to')::time
                                  then local::time between (c ->> 'from')::time and (c ->> 'to')::time
                                  else local::time >= (c ->> 'from')::time or local::time <= (c ->> 'to')::time end
            when 'day' then private.is_working_day(l.institution_id, local::date) = (c ->> 'working')::boolean
            else null end;
        if c ->> 'type' = 'field' then
            v := nullif(btrim(coalesce(l.custom ->> (c ->> 'key'), '')), '');
            ok := case c ->> 'op' when 'empty' then v is null when 'not_empty' then v is not null
                  else lower(v) = lower(btrim(c ->> 'value')) end;
        end if;
        if not coalesce(ok, false) then
            return c ->> 'type';
        end if;
    end loop;
    return null;
end
$$;

create or replace function private.rule_run(q public.rule_queue)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    r public.rules;
    l public.leads;
    a jsonb;
    step jsonb;
    steps jsonb := '[]';
    fail text;
    st text;
    once integer;
    err text;
    n_done integer := 0;
    n_err integer := 0;
begin
    select * into r from public.rules where id = q.rule_id for update;
    select * into l from public.leads where id = q.lead_id;
    if r.id is null or r.status <> 'active' or l.id is null or l.deleted_at is not null or l.merged_into is not null then
        return null;
    end if;
    if q.event ->> 'type' = 'fee_paid' and coalesce((r.trigger ->> 'full')::boolean, false)
       and not (l.fee_final is not null and coalesce(l.fee_due, 0) <= 0) then
        return null;
    end if;
    if q.depth >= 3 then
        st := 'chain';
    elsif (select count(*) from public.rule_runs x where x.lead_id = l.id and x.status <> 'skipped'
           and x.ran_at > now() - interval '1 hour') >= 10 then
        st := 'too_often';
    else
        once := coalesce((r.limits ->> 'once_days')::int, 0);
        if once > 0 and exists (select 1 from public.rule_runs x where x.rule_id = r.id and x.lead_id = l.id and x.status = 'done'
                                and x.ran_at > now() - make_interval(days => once)) then
            st := 'once';
        else
            fail := private.rule_conditions_fail(r.conditions, l);
            if fail is not null then
                st := 'condition';
            end if;
        end if;
    end if;
    if st is not null then
        insert into public.rule_runs (institution_id, rule_id, rule_version, lead_id, status, reason, steps, depth)
        values (r.institution_id, r.id, r.version, l.id, 'skipped', st,
            case when fail is not null then jsonb_build_array(jsonb_build_object('type', 'condition', 'code', fail)) else '[]' end, q.depth);
        return 'skipped';
    end if;

    perform set_config('app.rule_depth', (q.depth + 1)::text, true);
    perform set_config('app.lead_system_write', 'on', true);
    for a in select * from jsonb_array_elements(r.actions) loop
        select * into r from public.rules where id = r.id;
        step := private.rule_do(r, l.id, a, false);
        steps := steps || step;
        if step ->> 'status' = 'done' then
            n_done := n_done + 1;
            insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
            values (r.institution_id, l.id, null, 'rule_applied',
                jsonb_build_object('rule_id', r.id, 'rule_name', r.name, 'action', step ->> 'type', 'text', step ->> 'text'));
        elsif step ->> 'status' = 'error' then
            n_err := n_err + 1;
            err := coalesce(err, coalesce(step ->> 'text', step ->> 'code'));
        end if;
    end loop;
    perform set_config('app.rule_depth', '', true);
    perform set_config('app.lead_system_write', '', true);

    st := case when n_err > 0 then 'error' when n_done > 0 then 'done' else 'skipped' end;
    insert into public.rule_runs (institution_id, rule_id, rule_version, lead_id, status, reason, steps, depth)
    values (r.institution_id, r.id, r.version, l.id, st, case when st = 'skipped' then 'nothing' end, steps, q.depth);
    if st = 'error' then
        update public.rules set fail_streak = fail_streak + 1, last_error = left(err, 300), last_run_at = now()
        where id = r.id returning * into r;
        if r.fail_streak >= 5 then
            perform private.rule_auto_pause(r, err);
        end if;
    else
        update public.rules set fail_streak = 0, last_run_at = now() where id = r.id;
    end if;
    return st;
end
$$;

create or replace function public.rule_test(p jsonb, p_lead uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    inst uuid := private.rules_need();
    l public.leads;
    r public.rules;
    a jsonb;
    steps jsonb := '[]';
    fail text;
    once integer;
begin
    select * into l from public.leads where id = p_lead and institution_id = inst and deleted_at is null and merged_into is null;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    perform private.rule_check_def(inst, jsonb_build_object('name', coalesce(nullif(btrim(p ->> 'name'), ''), 'Test'),
        'trigger', p -> 'trigger', 'conditions', coalesce(p -> 'conditions', '[]'), 'actions', coalesce(p -> 'actions', '[]'),
        'limits', coalesce(p -> 'limits', '{}')), true);
    if nullif(p ->> 'id', '') is not null then
        select * into r from public.rules where id = (p ->> 'id')::uuid and institution_id = inst;
    end if;
    r.id := coalesce(r.id, gen_random_uuid());
    r.institution_id := inst;
    r.name := coalesce(nullif(btrim(p ->> 'name'), ''), 'Test');
    r.trigger := p -> 'trigger';
    r.conditions := coalesce(p -> 'conditions', '[]');
    r.actions := coalesce(p -> 'actions', '[]');
    r.limits := coalesce(p -> 'limits', '{}');
    r.rr_index := coalesce(r.rr_index, 0);
    r.msg_count := coalesce(r.msg_count, 0);
    fail := private.rule_conditions_fail(r.conditions, l);
    once := coalesce((r.limits ->> 'once_days')::int, 0);
    if fail is null and once > 0 and exists (select 1 from public.rule_runs x where x.rule_id = r.id and x.lead_id = l.id
                                            and x.status = 'done' and x.ran_at > now() - make_interval(days => once)) then
        return jsonb_build_object('lead', l.name, 'skipped', 'once', 'steps', '[]');
    end if;
    if fail is not null then
        return jsonb_build_object('lead', l.name, 'skipped', 'condition', 'condition', fail, 'steps', '[]');
    end if;
    for a in select * from jsonb_array_elements(r.actions) loop
        steps := steps || private.rule_do(r, l.id, a, true);
    end loop;
    return jsonb_build_object('lead', l.name, 'steps', steps);
end
$$;


drop function if exists private.rule_apply(public.rules, uuid, jsonb);
drop function if exists private.rule_wait_until(jsonb);
drop function if exists private.rule_branch_ok(jsonb, public.leads);
drop function if exists private.rule_cond_ok(jsonb, public.leads);
drop function if exists private.rule_check_action(uuid, jsonb, boolean);
drop function if exists private.rule_check_conds(uuid, jsonb, boolean);
drop function if exists private.rule_check_cond(uuid, jsonb);

delete from public.rule_queue where step > 0;
alter table public.rule_queue drop column rule_version;
alter table public.rule_queue drop column step;
