-- What a stage asks before a lead enters it, and "stale after N days" (spec §2.30, D303).

alter table public.pipeline_stages
    add column requirements jsonb not null default '[]' check (jsonb_typeof(requirements) = 'array'),
    add column stale_days integer check (stale_days between 1 and 365);

-- Each requirement is {"type":"paper","paper_id":…}, {"type":"field","field":"phone"|"email"|"area"|"course"
-- |"custom:<key>"} or {"type":"visit"}; at most 10. Also at most 30 open stages in use.
create or replace function private.pipeline_stage_rules()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    q jsonb;
    ok boolean;
begin
    if tg_op = 'INSERT' or new.requirements is distinct from old.requirements then
        if jsonb_array_length(new.requirements) > 10 then
            raise exception 'A stage can ask for at most 10 things.' using errcode = '22023';
        end if;
        if jsonb_array_length(new.requirements) > 0 and new.kind <> 'open' then
            raise exception 'Only a normal stage can ask for something first.' using errcode = '22023';
        end if;
        for q in select * from jsonb_array_elements(new.requirements) loop
            ok := case q ->> 'type'
                when 'visit' then true
                when 'paper' then exists (select 1 from public.admission_papers
                    where institution_id = new.institution_id and id::text = q ->> 'paper_id')
                when 'field' then coalesce(q ->> 'field' in ('phone', 'email', 'area', 'course'), false)
                    or exists (select 1 from public.custom_field_defs d
                        where d.institution_id = new.institution_id and d.entity = 'lead' and 'custom:' || d.key = q ->> 'field')
                else false
            end;
            if not coalesce(ok, false) then
                raise exception 'This requirement is not known.' using errcode = '22023';
            end if;
        end loop;
    end if;
    if new.kind = 'open' and new.is_active and (tg_op = 'INSERT' or not old.is_active)
       and (select count(*) from public.pipeline_stages
            where institution_id = new.institution_id and kind = 'open' and is_active and id <> new.id) >= 30 then
        raise exception 'At most 30 stages can be in use.' using errcode = '22023';
    end if;
    return new;
end
$$;
create trigger pipeline_stages_rules before insert or update on public.pipeline_stages
    for each row execute function private.pipeline_stage_rules();

-- What this lead still lacks for stage s, in words. A paper or field that no longer exists, is off, or is for
-- other courses asks for nothing.
create or replace function private.stage_missing(l public.leads, s public.pipeline_stages)
returns text[]
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    q jsonb;
    f text;
    p public.admission_papers;
    d public.custom_field_defs;
    missing text[] := '{}';
begin
    for q in select * from jsonb_array_elements(s.requirements) loop
        if q ->> 'type' = 'visit' then
            if not exists (select 1 from public.lead_visits where lead_id = l.id and status = 'visited') then
                missing := missing || 'a campus visit'::text;
            end if;
        elsif q ->> 'type' = 'paper' then
            select * into p from public.admission_papers
            where institution_id = l.institution_id and id::text = q ->> 'paper_id' and is_active;
            if p.id is not null
               and (cardinality(p.course_ids) = 0 or p.course_ids && coalesce(l.course_ids, '{}'))
               and not exists (select 1 from public.lead_papers
                               where lead_id = l.id and paper_id = p.id and returned_at is null) then
                missing := missing || p.name;
            end if;
        else
            f := q ->> 'field';
            if f = 'phone' and nullif(l.phone, '') is null then
                missing := missing || 'a phone number'::text;
            elsif f = 'email' and nullif(l.email, '') is null then
                missing := missing || 'an email'::text;
            elsif f = 'area' and nullif(btrim(l.area), '') is null then
                missing := missing || 'the area'::text;
            elsif f = 'course' and cardinality(coalesce(l.course_ids, '{}')) = 0 then
                missing := missing || 'a course'::text;
            elsif f like 'custom:%' then
                select * into d from public.custom_field_defs
                where institution_id = l.institution_id and entity = 'lead' and key = substr(f, 8) and archived_at is null;
                if d.id is not null and nullif(btrim(l.custom ->> d.key), '') is null then
                    missing := missing || d.label_en;
                end if;
            end if;
        end if;
    end loop;
    return missing;
end
$$;
revoke execute on function private.pipeline_stage_rules(), private.stage_missing(public.leads, public.pipeline_stages)
    from public, anon, authenticated;

-- For the move dialog: what is missing, and whether I may move anyway.
create or replace function public.stage_check(p_lead_id uuid, p_stage_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads;
    s public.pipeline_stages;
begin
    l := private.pipeline_lead(p_lead_id);
    select * into s from public.pipeline_stages where id = p_stage_id and institution_id = public.current_institution_id();
    if s.id is null then
        raise exception 'Please choose a normal stage.' using errcode = '22023';
    end if;
    return jsonb_build_object('missing', to_jsonb(private.stage_missing(l, s)),
        'can_override', public.has_permission('leads.edit_all'));
end
$$;
revoke execute on function public.stage_check(uuid, uuid) from public, anon;
grant execute on function public.stage_check(uuid, uuid) to authenticated;

-- move_lead_stage gains p_override (older apps keep calling it with four arguments).
drop function public.move_lead_stage(uuid, uuid, text, timestamptz);
create or replace function public.move_lead_stage(p_lead_id uuid, p_stage_id uuid, p_note text default null, p_due_at timestamptz default null,
    p_override boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    s public.pipeline_stages;
    cur_kind text;
    due timestamptz;
    missing text[];
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
begin
    l := private.pipeline_lead(p_lead_id);
    select kind into cur_kind from public.pipeline_stages where id = l.stage_id;
    if cur_kind <> 'open' then
        raise exception 'This lead is closed. Reopen it first.' using errcode = '55000';
    end if;
    select * into s from public.pipeline_stages where id = p_stage_id and institution_id = inst;
    if s.id is null or not s.is_active or s.kind <> 'open' then
        raise exception 'Please choose a normal stage.' using errcode = '22023';
    end if;
    if s.id = l.stage_id and p_due_at is null then
        return jsonb_build_object('follow_up_at', null);
    end if;
    if s.note_required and s.id <> l.stage_id and length(btrim(coalesce(p_note, ''))) = 0 then
        raise exception 'A note is needed to move to "%".', s.name using errcode = '22023';
    end if;
    if s.ask_date and p_due_at is null then
        raise exception 'Please pick the % for "%".', lower(coalesce(s.date_label, 'date & time')), s.name using errcode = '22023';
    end if;
    if p_due_at is not null and p_due_at < now() - interval '5 minutes' then
        raise exception 'The date & time must be in the future.' using errcode = '22023';
    end if;
    if s.id <> l.stage_id then
        missing := private.stage_missing(l, s);
        if cardinality(missing) > 0 then
            if not coalesce(p_override, false) then
                raise exception 'Before "%": still needed: %.', s.name, array_to_string(missing, ', ') using errcode = '55000';
            end if;
            if not public.has_permission('leads.edit_all') then
                raise exception 'You can''t move a lead past what "%" needs.', s.name using errcode = '42501';
            end if;
            if length(btrim(coalesce(p_note, ''))) = 0 then
                raise exception 'Write why you are moving it without: %.', array_to_string(missing, ', ') using errcode = '22023';
            end if;
            insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
            values (inst, l.id, auth.uid(), 'requirements_skipped', jsonb_build_object('stage', s.name, 'missing', to_jsonb(missing)));
        end if;
    end if;
    perform set_config('app.stage_note', coalesce(btrim(p_note), ''), true);
    update public.leads set stage_id = s.id where id = l.id;
    perform set_config('app.stage_note', '', true);
    if p_due_at is not null then
        due := p_due_at;
        perform private.schedule_follow_up(inst, l.id, due,
            '📌 ' || s.name || ': ' || to_char(due at time zone tz, 'DD Mon, FMHH12:MI AM') || coalesce(' · ' || nullif(btrim(p_note), ''), ''),
            'stage', auth.uid());
    elsif s.follow_up_days is not null then
        due := private.ten_am_in(inst, s.follow_up_days);
        perform private.schedule_follow_up(inst, l.id, due, coalesce(nullif(btrim(p_note), ''), 'Moved to ' || s.name), 'stage', auth.uid());
    end if;
    return jsonb_build_object('follow_up_at', due);
end
$$;
revoke execute on function public.move_lead_stage(uuid, uuid, text, timestamptz, boolean) from public, anon;
grant execute on function public.move_lead_stage(uuid, uuid, text, timestamptz, boolean) to authenticated;

create or replace function public.lookup_save(p_table text, p_id uuid, p_row jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    allowed jsonb := '{
        "lead_sources": ["name", "name_bn", "is_referral", "is_active", "sort_order"],
        "campaigns": ["source_id", "name", "cost", "start_date", "end_date", "is_active", "sort_order"],
        "courses": ["name", "name_bn", "short_code", "category", "duration", "description", "level_id", "is_active", "sort_order"],
        "pipeline_stages": ["name", "name_bn", "kind", "color", "ask_date", "date_label", "follow_up_days", "note_required",
                            "course_ids", "counts_as_interested", "counts_as_ready", "requirements", "stale_days", "is_active", "sort_order"],
        "lost_reasons": ["parent_id", "name", "name_bn", "group_key", "asks_competitor", "note_required",
                         "suggest_revive_months", "course_ids", "is_active", "sort_order"],
        "tags": ["name", "color", "is_active", "sort_order"],
        "lead_types": ["name", "is_active", "sort_order"],
        "course_fees": ["course_id", "name", "amount", "is_active", "sort_order"],
        "batches": ["course_id", "name", "start_date", "class_time", "seat_capacity", "status", "is_active", "sort_order"]}';
    cols text[];
    k text;
    sets text := '';
    v_id uuid;
begin
    if not public.can_write() or not public.has_permission('settings.manage') then
        raise exception 'You don''t have permission to change lists.' using errcode = '42501';
    end if;
    if not allowed ? p_table then
        raise exception 'Unknown list.' using errcode = '22023';
    end if;
    select array_agg(x) into cols from jsonb_object_keys(p_row) x;
    foreach k in array coalesce(cols, '{}') loop
        if not (allowed -> p_table) ? k then
            raise exception 'Unknown field: %', k using errcode = '22023';
        end if;
    end loop;
    -- references must stay inside the institution
    if (p_row ? 'source_id' and p_row ->> 'source_id' is not null
            and not exists (select 1 from public.lead_sources where id = (p_row ->> 'source_id')::uuid and institution_id = inst))
       or (p_row ? 'parent_id' and p_row ->> 'parent_id' is not null
            and not exists (select 1 from public.lost_reasons where id = (p_row ->> 'parent_id')::uuid and institution_id = inst))
       or (p_row ? 'course_id'
            and not exists (select 1 from public.courses where id = (p_row ->> 'course_id')::uuid and institution_id = inst)) then
        raise exception 'Unknown reference.' using errcode = '22023';
    end if;
    if p_id is null then
        -- new stages get a key from their name
        if p_table = 'pipeline_stages' then
            p_row := p_row || jsonb_build_object('key', 's_' || substr(md5(random()::text), 1, 10));
            cols := array_append(cols, 'key');
        end if;
        execute format('insert into public.%I (institution_id, %s) select $1, %s from jsonb_populate_record(null::public.%I, $2) r returning id',
            p_table, (select string_agg(format('%I', c), ', ') from unnest(cols) c),
            (select string_agg(format('r.%I', c), ', ') from unnest(cols) c), p_table)
            using inst, p_row into v_id;
    else
        foreach k in array coalesce(cols, '{}') loop
            sets := sets || case when sets = '' then '' else ', ' end || format('%I = r.%I', k, k);
        end loop;
        if sets = '' then
            return p_id;
        end if;
        execute format('update public.%I t set %s from jsonb_populate_record(null::public.%I, $2) r where t.id = $3 and t.institution_id = $1 returning t.id',
            p_table, sets, p_table)
            using inst, p_row, p_id into v_id;
        if v_id is null then
            raise exception 'This item no longer exists.' using errcode = 'P0002';
        end if;
    end if;
    perform private.config_version(inst, 'lookups', p_table || ':' || v_id, null, p_row);
    return v_id;
end
$$;
