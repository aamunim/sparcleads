-- Pipeline builder, part 2 (D305): which courses use a stage, and moving leads off a stage that goes away.

-- an empty course list means every course; a stage holding leads can't be switched off or narrowed under them
create or replace function private.stage_keeps_leads()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    n integer;
begin
    if cardinality(new.course_ids) = 0 then
        new.course_ids := null;
    end if;
    if tg_op = 'INSERT' or new.kind <> 'open' then
        return new;
    end if;
    if old.is_active and not new.is_active then
        select count(*) into n from public.leads where stage_id = old.id;
    elsif new.course_ids is not null and new.course_ids is distinct from old.course_ids then
        select count(*) into n from public.leads where stage_id = old.id and pipeline_course_id <> all (new.course_ids);
    else
        return new;
    end if;
    if n > 0 then
        raise exception '% leads are in "%". Move them to another stage first.', n, old.name using errcode = '55000';
    end if;
    return new;
end
$$;
create trigger pipeline_stages_keeps_leads before insert or update on public.pipeline_stages
    for each row execute function private.stage_keeps_leads();

-- Open leads per stage and pipeline course, for the pipeline screen.
create or replace function public.pipeline_counts()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.has_permission('settings.manage') then
        raise exception 'You don''t have permission to change lists.' using errcode = '42501';
    end if;
    return coalesce((
        select jsonb_agg(jsonb_build_object('stage_id', x.stage_id, 'course_id', x.course_id, 'leads', x.n))
        from (select l.stage_id, l.pipeline_course_id as course_id, count(*) as n
              from public.leads l join public.pipeline_stages s on s.id = l.stage_id
              where l.institution_id = inst and s.kind = 'open'
              group by l.stage_id, l.pipeline_course_id) x
    ), '[]'::jsonb);
end
$$;
revoke execute on function public.pipeline_counts() from public, anon;
grant execute on function public.pipeline_counts() to authenticated;

-- Switch a stage off (p_course_id null) or take one course off it, moving its leads to p_to_stage_id.
create or replace function public.stage_retire(p_stage_id uuid, p_to_stage_id uuid default null, p_course_id uuid default null)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    s public.pipeline_stages;
    t public.pipeline_stages;
    courses uuid[];
    moving uuid[];
begin
    if inst is null or not public.can_write() or not public.has_permission('settings.manage') then
        raise exception 'You don''t have permission to change lists.' using errcode = '42501';
    end if;
    select * into s from public.pipeline_stages where id = p_stage_id and institution_id = inst for update;
    if s.id is null or s.kind <> 'open' then
        raise exception 'Please choose a normal stage.' using errcode = '22023';
    end if;
    if s.is_system then
        raise exception 'A built-in stage can be renamed and recoloured, nothing more.' using errcode = '42501';
    end if;
    if p_course_id is not null then
        if not exists (select 1 from public.courses where id = p_course_id and institution_id = inst) then
            raise exception 'Unknown reference.' using errcode = '22023';
        end if;
        courses := array(select c from unnest(coalesce(s.course_ids,
            array(select id from public.courses where institution_id = inst))) c where c <> p_course_id);
        if cardinality(courses) = 0 then
            raise exception 'No other course uses "%". Switch the stage off instead.', s.name using errcode = '22023';
        end if;
    end if;
    moving := array(select id from public.leads where institution_id = inst and stage_id = s.id
                    and (p_course_id is null or pipeline_course_id = p_course_id) for update);
    if cardinality(moving) > 0 then
        select * into t from public.pipeline_stages where id = p_to_stage_id and institution_id = inst for share;
        if t.id is null or t.id = s.id or not t.is_active or t.kind <> 'open' then
            raise exception 'Choose where the % leads go.', cardinality(moving) using errcode = '22023';
        end if;
        if t.course_ids is not null and exists (select 1 from public.leads
                where id = any (moving) and pipeline_course_id <> all (t.course_ids)) then
            raise exception '"%" is not used by the course of some of these leads.', t.name using errcode = '22023';
        end if;
        perform set_config('app.lead_system_write', 'on', true);
        perform set_config('app.stage_reorg', 'on', true);
        perform set_config('app.stage_note', 'Pipeline changed: ' || s.name, true);
        update public.leads set stage_id = t.id where id = any (moving);
        perform set_config('app.stage_note', '', true);
        perform set_config('app.stage_reorg', 'off', true);
        perform set_config('app.lead_system_write', 'off', true);
    end if;
    if p_course_id is null then
        update public.pipeline_stages set is_active = false, updated_at = now() where id = s.id;
    else
        update public.pipeline_stages set course_ids = courses, updated_at = now() where id = s.id;
    end if;
    perform private.config_version(inst, 'lookups', 'pipeline_stages:' || s.id, null,
        jsonb_build_object('retired_course', p_course_id, 'moved_to', t.id, 'moved', cardinality(moving)));
    return cardinality(moving);
end
$$;
revoke execute on function public.stage_retire(uuid, uuid, uuid) from public, anon;
grant execute on function public.stage_retire(uuid, uuid, uuid) to authenticated;

-- Add a course to a stage; when every course is on it, the list is cleared (= every course).
create or replace function public.stage_use(p_stage_id uuid, p_course_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    s public.pipeline_stages;
    courses uuid[];
begin
    if inst is null or not public.can_write() or not public.has_permission('settings.manage') then
        raise exception 'You don''t have permission to change lists.' using errcode = '42501';
    end if;
    select * into s from public.pipeline_stages where id = p_stage_id and institution_id = inst for update;
    if s.id is null or not exists (select 1 from public.courses where id = p_course_id and institution_id = inst) then
        raise exception 'Unknown reference.' using errcode = '22023';
    end if;
    if s.course_ids is null or p_course_id = any (s.course_ids) then
        return;
    end if;
    courses := s.course_ids || p_course_id;
    if not exists (select 1 from public.courses where institution_id = inst and id <> all (courses)) then
        courses := null;
    end if;
    update public.pipeline_stages set course_ids = courses, updated_at = now() where id = s.id;
    perform private.config_version(inst, 'lookups', 'pipeline_stages:' || s.id, null, jsonb_build_object('course_ids', courses));
end
$$;
revoke execute on function public.stage_use(uuid, uuid) from public, anon;
grant execute on function public.stage_use(uuid, uuid) to authenticated;

-- rules stay quiet while a pipeline change moves leads
create or replace function private.rules_on_lead()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    -- leads moved by a pipeline change (stage_retire) did not progress: no rules, no messages
    if current_setting('app.stage_reorg', true) = 'on' then
        return null;
    end if;
    if new.is_demo or new.deleted_at is not null or new.merged_into is not null
       or not exists (select 1 from public.rules r where r.institution_id = new.institution_id and r.status = 'active') then
        return null;
    end if;
    if tg_op = 'INSERT' then
        perform private.rule_emit(new.institution_id, new.id, 'lead_added', jsonb_build_object('source_id', new.source_id), new.id::text);
        return null;
    end if;
    if new.stage_id is distinct from old.stage_id then
        perform private.rule_emit(new.institution_id, new.id, 'stage_changed',
            jsonb_build_object('from', old.stage_id, 'to', new.stage_id), new.id || ':' || new.version);
    end if;
    if old.admitted_at is null and new.admitted_at is not null then
        perform private.rule_emit(new.institution_id, new.id, 'admitted', '{}', new.id || ':' || extract(epoch from new.admitted_at));
    end if;
    if old.cancelled_at is null and new.cancelled_at is not null then
        perform private.rule_emit(new.institution_id, new.id, 'admission_cancelled', '{}', new.id || ':' || extract(epoch from new.cancelled_at));
    end if;
    return null;
end
$$;
