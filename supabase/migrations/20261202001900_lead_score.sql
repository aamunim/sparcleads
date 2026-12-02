-- 2-H: lead score, the admission chance 0–100 without AI (§2.17). Points per sign from the
-- `lead_score` setting; stage and source flags instead of fixed keys and names; worked out on every
-- lead write, after calls and visits, nightly at 02:10 local time and on demand. Decisions D104–D106.

-- ---------------------------------------------------------------------------
-- Flags (review additions): which stages count as interested / ready, which sources are referrals
-- ---------------------------------------------------------------------------

alter table public.pipeline_stages
    add column counts_as_interested boolean,
    add column counts_as_ready boolean;
alter table public.lead_sources add column is_referral boolean;

create or replace function private.score_flags_default()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    if tg_table_name = 'pipeline_stages' then
        new.counts_as_interested := coalesce(new.counts_as_interested,
            new.key in ('interested', 'campus_visit', 'follow_up', 'papers_pending', 'ready'));
        new.counts_as_ready := coalesce(new.counts_as_ready, new.key in ('papers_pending', 'ready'));
    else
        new.is_referral := coalesce(new.is_referral, new.name ilike '%referr%');
    end if;
    return new;
end
$$;
create trigger pipeline_stages_score_flags before insert on public.pipeline_stages
    for each row execute function private.score_flags_default();
create trigger lead_sources_score_flags before insert on public.lead_sources
    for each row execute function private.score_flags_default();

update public.pipeline_stages
set counts_as_interested = key in ('interested', 'campus_visit', 'follow_up', 'papers_pending', 'ready'),
    counts_as_ready = key in ('papers_pending', 'ready');
update public.lead_sources set is_referral = name ilike '%referr%';
-- not given on insert: the trigger above fills them from the key / name
alter table public.pipeline_stages alter column counts_as_interested set not null, alter column counts_as_ready set not null;
alter table public.lead_sources alter column is_referral set not null;

-- Settings → Lists may set the new flags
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
        "lost_reasons": ["name", "name_bn", "is_active", "sort_order"],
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

-- ---------------------------------------------------------------------------
-- The setting
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('lead_score',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"},
        "base": {"type": "integer", "minimum": 0, "maximum": 100},
        "rules": {"type": "object", "additionalProperties": false, "properties": {
            "visited": {"type": "integer", "minimum": -100, "maximum": 100},
            "visit_planned": {"type": "integer", "minimum": -100, "maximum": 100},
            "fee_talk": {"type": "integer", "minimum": -100, "maximum": 100},
            "answered": {"type": "integer", "minimum": -100, "maximum": 100},
            "interested_stage": {"type": "integer", "minimum": -100, "maximum": 100},
            "ready_stage": {"type": "integer", "minimum": -100, "maximum": 100},
            "referral": {"type": "integer", "minimum": -100, "maximum": 100},
            "hot": {"type": "integer", "minimum": -100, "maximum": 100},
            "cold": {"type": "integer", "minimum": -100, "maximum": 100},
            "silent_7": {"type": "integer", "minimum": -100, "maximum": 100},
            "silent_30": {"type": "integer", "minimum": -100, "maximum": 100},
            "missed_3": {"type": "integer", "minimum": -100, "maximum": 100},
            "wrong_number": {"type": "integer", "minimum": -100, "maximum": 100}}}}}',
     '{"enabled": true, "base": 30, "rules": {"visited": 25, "visit_planned": 10, "fee_talk": 15, "answered": 15,
       "interested_stage": 10, "ready_stage": 10, "referral": 10, "hot": 10, "cold": -10, "silent_7": -15,
       "silent_30": -15, "missed_3": -20, "wrong_number": -40}}',
     'Admission chance: on or off, the start value and the points of each sign (§2.17).', 'settings.manage');

-- ---------------------------------------------------------------------------
-- Working it out
-- ---------------------------------------------------------------------------

-- {score, reasons: [{key, points}]} for a lead row; null when the score is off.
create or replace function private.lead_score_of(l public.leads)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    cfg jsonb := private.setting(l.institution_id, 'lead_score');
    rules jsonb := coalesce(cfg -> 'rules', '{}');
    st public.pipeline_stages;
    score integer := coalesce((cfg ->> 'base')::integer, 30);
    reasons jsonb := '[]';
    last_out text[];
    last_call text;
    quiet_since timestamptz := coalesce(l.last_contacted_at, l.created_at);
    signs text[] := '{}';
    s text;
    pts integer;
begin
    if not coalesce((cfg ->> 'enabled')::boolean, true) then
        return null;
    end if;
    select * into st from public.pipeline_stages where id = l.stage_id;
    if st.kind = 'won' then
        return jsonb_build_object('score', 100, 'reasons', jsonb_build_array(jsonb_build_object('key', 'admitted', 'points', 0)));
    end if;
    if l.deleted_at is not null or st.kind in ('lost', 'cancelled') then
        return jsonb_build_object('score', 0, 'reasons', jsonb_build_array(jsonb_build_object('key', 'closed', 'points', 0)));
    end if;
    if l.id is not null then
        select array_agg(c.outcome order by c.called_at desc) into last_out
        from (select outcome, called_at from public.call_logs
              where lead_id = l.id and deleted_at is null and direction = 'outgoing' and channel = 'phone'
              order by called_at desc limit 3) c;
        select outcome into last_call from public.call_logs
        where lead_id = l.id and deleted_at is null and outcome <> 'message' order by called_at desc limit 1;
        if exists (select 1 from public.lead_visits where lead_id = l.id and status = 'visited') then
            signs := signs || 'visited'::text;
        end if;
    end if;
    if l.visit_status = 'planned' then signs := signs || 'visit_planned'::text; end if;
    if last_call = 'connected' then signs := signs || 'answered'::text; end if;
    if coalesce(st.counts_as_interested, false) then signs := signs || 'interested_stage'::text; end if;
    if coalesce(st.counts_as_ready, false) then signs := signs || 'ready_stage'::text; end if;
    if exists (select 1 from public.lead_sources where id = l.source_id and is_referral) then signs := signs || 'referral'::text; end if;
    if l.rating = 'hot' then signs := signs || 'hot'::text; end if;
    if l.rating = 'cold' then signs := signs || 'cold'::text; end if;
    if quiet_since < now() - interval '7 days' then signs := signs || 'silent_7'::text; end if;
    if quiet_since < now() - interval '30 days' then signs := signs || 'silent_30'::text; end if;
    if cardinality(coalesce(last_out, '{}')) = 3 and not 'connected' = any (last_out) then signs := signs || 'missed_3'::text; end if;
    if last_call = 'wrong_number' then signs := signs || 'wrong_number'::text; end if;
    foreach s in array signs loop
        pts := coalesce((rules ->> s)::integer, 0);
        continue when pts = 0;
        score := score + pts;
        reasons := reasons || jsonb_build_array(jsonb_build_object('key', s, 'points', pts));
    end loop;
    return jsonb_build_object('score', greatest(0, least(100, score)), 'reasons', reasons);
end
$$;

-- The last before-trigger on leads: the score follows every write (a score-only change keeps the version).
create or replace function private.leads_score()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    r jsonb;
begin
    begin
        r := private.lead_score_of(new);
    exception when others then
        return new;
    end;
    if r is null then
        new.score := null;
        new.score_reasons := null;
    else
        new.score := (r ->> 'score')::integer;
        new.score_reasons := r -> 'reasons';
    end if;
    new.score_at := now();
    return new;
end
$$;
create trigger leads_9_score before insert or update on public.leads
    for each row execute function private.leads_score();

-- After a call or visit: work the lead out again; never blocks the call or visit.
create or replace function private.lead_score_touch()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    begin
        perform set_config('app.lead_system_write', 'on', true);
        update public.leads set score_at = now() where id = new.lead_id;
        perform set_config('app.lead_system_write', 'off', true);
    exception when others then
        perform set_config('app.lead_system_write', 'off', true);
    end;
    return new;
end
$$;
create trigger call_logs_score_touch after insert or update on public.call_logs
    for each row execute function private.lead_score_touch();
create trigger lead_visits_score_touch after insert or update on public.lead_visits
    for each row execute function private.lead_score_touch();

-- Lead by lead; a lead that fails is skipped. Only rows whose score or reasons change are written.
create or replace function private.refresh_lead_scores(p_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads;
    r jsonb;
    n integer := 0;
begin
    for l in select * from public.leads where id = any (p_ids) loop
        begin
            r := private.lead_score_of(l);
            if (r ->> 'score')::integer is distinct from l.score or (r -> 'reasons') is distinct from l.score_reasons then
                perform set_config('app.lead_system_write', 'on', true);
                update public.leads set score_at = now() where id = l.id;
                perform set_config('app.lead_system_write', 'off', true);
                n := n + 1;
            end if;
        exception when others then
            perform set_config('app.lead_system_write', 'off', true);
        end;
    end loop;
    return n;
end
$$;

-- Nightly, hourly at :10 for the institutions where it is now 02:xx: open leads whose score changes.
create or replace function private.lead_scores_nightly()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    i record;
    n integer := 0;
begin
    for i in select id from public.institutions
             where status in ('trial', 'active', 'past_due', 'grace')
               and extract(hour from now() at time zone time_zone) = 2 loop
        n := n + private.refresh_lead_scores(array(
            select l.id from public.leads l join public.pipeline_stages s on s.id = l.stage_id
            where l.institution_id = i.id and l.deleted_at is null and l.merged_into is null and s.kind = 'open'));
    end loop;
    return n;
end
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('lead-scores-nightly', '10 * * * *', 'select private.lead_scores_nightly()');
    end if;
end
$$;

-- After an admin changes the points: every lead of the institution (returns how many changed).
create or replace function public.recalc_lead_scores()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.has_permission('settings.manage') then
        raise exception 'Only admins can do this.' using errcode = '42501';
    end if;
    return private.refresh_lead_scores(array(select id from public.leads where institution_id = inst and merged_into is null));
end
$$;

-- Existing leads get their first score.
do $$
begin
    perform set_config('app.lead_system_write', 'on', true);
    update public.leads set score_at = now();
    perform set_config('app.lead_system_write', 'off', true);
end
$$;

revoke execute on function public.recalc_lead_scores() from public, anon;
grant execute on function public.recalc_lead_scores() to authenticated;
revoke execute on function private.lead_score_of(public.leads), private.leads_score(), private.lead_score_touch(),
    private.refresh_lead_scores(uuid[]), private.lead_scores_nightly(), private.score_flags_default()
    from public, anon, authenticated;
