-- Settings → Rules, automation (D266): Wait and Branch steps and AND / OR conditions (§2.32). ONLY IF may hold
-- groups {type: group, op: all | any, items} one level deep. THEN may hold {type: wait, unit, n} (up to 90 days): the
-- run stops there and a queued row carries on from the next step later, with the actions of the version that started
-- it. {type: branch, op, conditions, then, else} checks the lead as it is at that step and runs one side.

alter table public.rule_queue add column step integer not null default 0 check (step between 0 and 20);
alter table public.rule_queue add column rule_version integer;

-- One ONLY IF condition (never a group). Raises 22023 with a plain sentence.
create or replace function private.rule_check_cond(p_institution_id uuid, c jsonb)
returns void
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    ty text := c ->> 'type';
begin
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
end
$$;

-- A list of conditions; with p_groups an item may be a group of 1 to 10. Returns how many single conditions it holds.
create or replace function private.rule_check_conds(p_institution_id uuid, p jsonb, p_groups boolean)
returns integer
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    c jsonb;
    g jsonb;
    n integer := 0;
begin
    if jsonb_typeof(p) is distinct from 'array' then
        raise exception 'Add up to 10 conditions.' using errcode = '22023';
    end if;
    for c in select value from jsonb_array_elements(p) loop
        if p_groups and c ->> 'type' = 'group' then
            if coalesce(c ->> 'op', '') not in ('all', 'any') then
                raise exception 'Choose all or any for each group.' using errcode = '22023';
            end if;
            if jsonb_typeof(c -> 'items') is distinct from 'array' or jsonb_array_length(c -> 'items') not between 1 and 10 then
                raise exception 'Put 1 to 10 conditions in each group.' using errcode = '22023';
            end if;
            for g in select value from jsonb_array_elements(c -> 'items') loop
                perform private.rule_check_cond(p_institution_id, g);
                n := n + 1;
            end loop;
        else
            perform private.rule_check_cond(p_institution_id, c);
            n := n + 1;
        end if;
    end loop;
    return n;
end
$$;

-- One plain action (not a wait or a branch).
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
end
$$;

-- Checks the shape and the references of a rule. p_strict (activating) also needs every choice made;
-- a draft may leave a template or a person to pick later. Raises 22023 with a plain sentence.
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
    b jsonb;
    side text;
    i integer;
    total integer := 0;
    waits integer := 0;
    len integer;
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

    if private.rule_check_conds(p_institution_id, p -> 'conditions', true) > 10 then
        raise exception 'Add up to 10 conditions.' using errcode = '22023';
    end if;

    if jsonb_typeof(p -> 'actions') is distinct from 'array' then
        raise exception 'Add up to 20 actions.' using errcode = '22023';
    end if;
    len := jsonb_array_length(p -> 'actions');
    if p_strict and len = 0 then
        raise exception 'Add at least one action.' using errcode = '22023';
    end if;
    for a, i in select value, ordinality::integer from jsonb_array_elements(p -> 'actions') with ordinality loop
        if a ->> 'type' = 'wait' then
            if coalesce(a ->> 'unit', '') not in ('minutes', 'hours', 'days')
               or private.rule_int(a -> 'n', 1, case a ->> 'unit' when 'minutes' then 1440 when 'hours' then 720 else 90 end) is null then
                raise exception 'A wait is 1 to 1440 minutes, 1 to 720 hours or 1 to 90 days.' using errcode = '22023';
            end if;
            if p_strict and i = len then
                raise exception 'Add an action after the wait.' using errcode = '22023';
            end if;
            waits := waits + 1;
        elsif a ->> 'type' = 'branch' then
            if coalesce(a ->> 'op', 'all') not in ('all', 'any') then
                raise exception 'Choose all or any for the branch.' using errcode = '22023';
            end if;
            if jsonb_typeof(a -> 'conditions') is distinct from 'array' or jsonb_array_length(a -> 'conditions') not between 1 and 5 then
                raise exception 'Give each branch 1 to 5 conditions.' using errcode = '22023';
            end if;
            perform private.rule_check_conds(p_institution_id, a -> 'conditions', false);
            foreach side in array array['then', 'else'] loop
                if jsonb_typeof(coalesce(a -> side, '[]')) <> 'array' or jsonb_array_length(coalesce(a -> side, '[]')) > 10 then
                    raise exception 'Each side of a branch takes up to 10 actions.' using errcode = '22023';
                end if;
                for b in select value from jsonb_array_elements(coalesce(a -> side, '[]')) loop
                    if b ->> 'type' in ('wait', 'branch') then
                        raise exception 'A branch cannot hold a wait or another branch.' using errcode = '22023';
                    end if;
                    perform private.rule_check_action(p_institution_id, b, p_strict);
                    total := total + 1;
                end loop;
            end loop;
            if p_strict and jsonb_array_length(coalesce(a -> 'then', '[]')) + jsonb_array_length(coalesce(a -> 'else', '[]')) = 0 then
                raise exception 'Add an action to the branch.' using errcode = '22023';
            end if;
        else
            perform private.rule_check_action(p_institution_id, a, p_strict);
        end if;
        total := total + 1;
    end loop;
    if total > 20 then
        raise exception 'Add up to 20 actions.' using errcode = '22023';
    end if;
    if waits > 5 then
        raise exception 'Use up to 5 waits.' using errcode = '22023';
    end if;

    if jsonb_typeof(coalesce(p -> 'limits', '{}')) <> 'object'
       or (p -> 'limits' ? 'once_days' and private.rule_int(p -> 'limits' -> 'once_days', 0, 365) is null)
       or (p -> 'limits' ? 'max_messages' and private.rule_int(p -> 'limits' -> 'max_messages', 1, 500) is null) then
        raise exception 'Once per lead is 0 to 365 days; messages per day are 1 to 500.' using errcode = '22023';
    end if;
end
$$;

-- Whether one single condition matches the lead now.
create or replace function private.rule_cond_ok(c jsonb, l public.leads)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    ok boolean;
    local timestamp := now() at time zone private.inst_tz(l.institution_id);
    v text;
begin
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
    return coalesce(ok, false);
end
$$;

-- The first condition that does not match (its type; 'any' when no item of an any-group matches), or null when all match.
create or replace function private.rule_conditions_fail(p_conditions jsonb, l public.leads)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    c jsonb;
    t text;
begin
    for c in select value from jsonb_array_elements(coalesce(p_conditions, '[]')) with ordinality order by ordinality loop
        if c ->> 'type' = 'group' then
            if c ->> 'op' = 'any' then
                if not exists (select 1 from jsonb_array_elements(coalesce(c -> 'items', '[]')) g where private.rule_cond_ok(g, l)) then
                    return 'any';
                end if;
            else
                select g ->> 'type' into t from jsonb_array_elements(coalesce(c -> 'items', '[]')) with ordinality x (g, o)
                where not private.rule_cond_ok(g, l) order by o limit 1;
                if t is not null then
                    return t;
                end if;
            end if;
        elsif not private.rule_cond_ok(c, l) then
            return c ->> 'type';
        end if;
    end loop;
    return null;
end
$$;

-- Whether a branch's conditions match the lead now (all, or any with op any).
create or replace function private.rule_branch_ok(a jsonb, l public.leads)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select private.rule_conditions_fail(jsonb_build_array(jsonb_build_object('type', 'group', 'op', coalesce(a ->> 'op', 'all'),
        'items', coalesce(a -> 'conditions', '[]'))), l) is null
$$;

-- When a wait ends.
create or replace function private.rule_wait_until(a jsonb)
returns timestamptz
language sql
stable
set search_path = ''
as $$
    select now() + case a ->> 'unit' when 'minutes' then make_interval(mins => (a ->> 'n')::int)
                                     when 'hours' then make_interval(hours => (a ->> 'n')::int)
                                     else make_interval(days => (a ->> 'n')::int) end
$$;

-- One action for real, with a timeline line when it was done.
create or replace function private.rule_apply(r public.rules, p_lead uuid, a jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    step jsonb := private.rule_do(r, p_lead, a, false);
begin
    if step ->> 'status' = 'done' then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (r.institution_id, p_lead, null, 'rule_applied',
            jsonb_build_object('rule_id', r.id, 'rule_name', r.name, 'action', step ->> 'type', 'text', step ->> 'text'));
    end if;
    return step;
end
$$;

-- One queued run. A first run (step 0) checks the rule is on, the loop guard, the once-per-lead limit and the
-- conditions; a run carrying on after a wait checks only that the rule is on and the lead is still there.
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
    b jsonb;
    steps jsonb := '[]';
    fail text;
    st text;
    once integer;
    err text;
    n_done integer;
    n_err integer;
    acts jsonb;
    ver integer;
    i integer := coalesce(q.step, 0);
    due timestamptz;
    yes boolean;
begin
    select * into r from public.rules where id = q.rule_id for update;
    select * into l from public.leads where id = q.lead_id;
    if r.id is null or r.status <> 'active' or l.id is null or l.deleted_at is not null or l.merged_into is not null then
        return null;
    end if;
    if i > 0 then
        ver := coalesce(q.rule_version, r.version);
        select v.def -> 'actions' into acts from public.rule_versions v where v.rule_id = r.id and v.version = ver;
        if jsonb_typeof(acts) is distinct from 'array' then
            return null;
        end if;
    else
        ver := r.version;
        acts := r.actions;
        if q.event ->> 'type' = 'fee_paid' and coalesce((r.trigger ->> 'full')::boolean, false)
           and not (l.fee_final is not null and coalesce(l.fee_due, 0) <= 0) then
            return null;
        end if;
    end if;
    if q.depth >= 3 then
        st := 'chain';
    elsif i = 0 and (select count(*) from public.rule_runs x where x.lead_id = l.id and x.status <> 'skipped'
           and x.ran_at > now() - interval '1 hour') >= 10 then
        st := 'too_often';
    elsif i = 0 then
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
        values (r.institution_id, r.id, ver, l.id, 'skipped', st,
            case when fail is not null then jsonb_build_array(jsonb_build_object('type', 'condition', 'code', fail)) else '[]' end, q.depth);
        return 'skipped';
    end if;

    perform set_config('app.rule_depth', (q.depth + 1)::text, true);
    perform set_config('app.lead_system_write', 'on', true);
    while i < jsonb_array_length(acts) loop
        a := acts -> i;
        select * into r from public.rules where id = r.id;
        if a ->> 'type' = 'wait' then
            due := private.rule_wait_until(a);
            insert into public.rule_queue (institution_id, rule_id, lead_id, event, depth, dedupe_key, run_after, step, rule_version)
            values (r.institution_id, r.id, l.id, q.event, q.depth, left(q.dedupe_key, 180) || ':s' || (i + 1), due, i + 1, ver)
            on conflict (institution_id, rule_id, dedupe_key) do nothing;
            steps := steps || private.rule_step('wait', 'done', null, to_char(due at time zone private.inst_tz(r.institution_id), 'YYYY-MM-DD HH24:MI'));
            exit;
        elsif a ->> 'type' = 'branch' then
            select * into l from public.leads where id = l.id;
            yes := private.rule_branch_ok(a, l);
            steps := steps || private.rule_step('branch', 'done', case when yes then 'yes' else 'no' end, null);
            for b in select value from jsonb_array_elements(coalesce(a -> case when yes then 'then' else 'else' end, '[]')) loop
                select * into r from public.rules where id = r.id;
                steps := steps || private.rule_apply(r, l.id, b);
            end loop;
        else
            steps := steps || private.rule_apply(r, l.id, a);
        end if;
        i := i + 1;
    end loop;
    perform set_config('app.rule_depth', '', true);
    perform set_config('app.lead_system_write', '', true);

    select count(*) filter (where s ->> 'status' = 'done' and s ->> 'type' <> 'branch'), count(*) filter (where s ->> 'status' = 'error')
    into n_done, n_err from jsonb_array_elements(steps) s;
    select coalesce(s ->> 'text', s ->> 'code') into err from jsonb_array_elements(steps) with ordinality x (s, o)
    where s ->> 'status' = 'error' order by o limit 1;
    st := case when n_err > 0 then 'error' when n_done > 0 then 'done' else 'skipped' end;
    insert into public.rule_runs (institution_id, rule_id, rule_version, lead_id, status, reason, steps, depth)
    values (r.institution_id, r.id, ver, l.id, st, case when st = 'skipped' then 'nothing' end, steps, q.depth);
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

-- Test on a lead: what this rule (as edited, saved or not) would do to one lead now. Changes nothing. A wait says
-- when the rest would run; a branch is checked against the lead as it is now.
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
    b jsonb;
    steps jsonb := '[]';
    fail text;
    once integer;
    yes boolean;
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
    for a in select value from jsonb_array_elements(r.actions) loop
        if a ->> 'type' = 'wait' then
            steps := steps || private.rule_step('wait', 'would', null,
                to_char(private.rule_wait_until(a) at time zone private.inst_tz(inst), 'YYYY-MM-DD HH24:MI'));
        elsif a ->> 'type' = 'branch' then
            yes := private.rule_branch_ok(a, l);
            steps := steps || private.rule_step('branch', 'would', case when yes then 'yes' else 'no' end, null);
            for b in select value from jsonb_array_elements(coalesce(a -> case when yes then 'then' else 'else' end, '[]')) loop
                steps := steps || private.rule_do(r, l.id, b, true);
            end loop;
        else
            steps := steps || private.rule_do(r, l.id, a, true);
        end if;
    end loop;
    return jsonb_build_object('lead', l.name, 'steps', steps);
end
$$;

revoke execute on function private.rule_check_cond(uuid, jsonb), private.rule_check_conds(uuid, jsonb, boolean),
    private.rule_check_action(uuid, jsonb, boolean), private.rule_cond_ok(jsonb, public.leads),
    private.rule_branch_ok(jsonb, public.leads), private.rule_wait_until(jsonb), private.rule_apply(public.rules, uuid, jsonb)
    from public, anon, authenticated;
