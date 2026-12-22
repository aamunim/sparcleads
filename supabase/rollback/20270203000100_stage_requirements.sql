-- Rolls back 20270203000100. Stage requirements and stale days are lost.
drop function if exists public.move_lead_stage(uuid, uuid, text, timestamptz, boolean);
create or replace function public.move_lead_stage(p_lead_id uuid, p_stage_id uuid, p_note text default null, p_due_at timestamptz default null)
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
revoke execute on function public.move_lead_stage(uuid, uuid, text, timestamptz) from public, anon;
grant execute on function public.move_lead_stage(uuid, uuid, text, timestamptz) to authenticated;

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
                            "course_ids", "counts_as_interested", "counts_as_ready", "is_active", "sort_order"],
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

drop function if exists public.stage_check(uuid, uuid);
drop trigger if exists pipeline_stages_rules on public.pipeline_stages;
drop function if exists private.pipeline_stage_rules();
drop function if exists private.stage_missing(public.leads, public.pipeline_stages);
alter table public.pipeline_stages drop column requirements, drop column stale_days;
