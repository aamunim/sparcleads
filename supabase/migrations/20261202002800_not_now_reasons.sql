-- 2-Q: Not Now reasons analysis (§2.59): sub-reasons, the competitor a lead went to, and the Not Now
-- report. Applicant feedback requests (§2.59 D, E) wait for automatic SMS sending. Decision D128.

-- ---------------------------------------------------------------------------
-- Reasons get a second level and rules
-- ---------------------------------------------------------------------------

alter table public.lost_reasons
    add column parent_id uuid references public.lost_reasons (id) on delete cascade,
    add column group_key text not null default 'other'
        check (group_key in ('fee', 'distance', 'course', 'competitor', 'timing', 'contact', 'not_interested', 'other')),
    add column asks_competitor boolean not null default false,
    add column note_required boolean not null default false,
    add column suggest_revive_months integer check (suggest_revive_months in (1, 3, 6)),
    add column course_ids uuid[] not null default '{}';
create index lost_reasons_parent_idx on public.lost_reasons (parent_id) where parent_id is not null;

-- The seeded reasons get their group and rules from their English name.
create or replace function private.lost_reason_defaults()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.parent_id is null and new.group_key = 'other' then
        case new.name
            when 'Fee too high' then new.group_key := 'fee';
            when 'Admitted elsewhere' then new.group_key := 'competitor'; new.asks_competitor := true;
            when 'Not interested' then new.group_key := 'not_interested';
            when 'Unreachable' then new.group_key := 'contact';
            when 'Wrong number' then new.group_key := 'contact';
            when 'Too far' then new.group_key := 'distance';
            when 'Other' then new.note_required := true;
            else null;
        end case;
    end if;
    return new;
end
$$;
create trigger lost_reasons_defaults before insert on public.lost_reasons
    for each row execute function private.lost_reason_defaults();

update public.lost_reasons set group_key = 'fee' where name = 'Fee too high';
update public.lost_reasons set group_key = 'competitor', asks_competitor = true where name = 'Admitted elsewhere';
update public.lost_reasons set group_key = 'not_interested' where name = 'Not interested';
update public.lost_reasons set group_key = 'contact' where name in ('Unreachable', 'Wrong number');
update public.lost_reasons set group_key = 'distance' where name = 'Too far';
update public.lost_reasons set note_required = true where name = 'Other' or lower(name) like 'other%';

-- Two levels at most, inside one institution.
create or replace function private.lost_reason_levels()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.parent_id is not null then
        if new.parent_id = new.id or not exists (select 1 from public.lost_reasons p where p.id = new.parent_id
                and p.institution_id = new.institution_id and p.parent_id is null) then
            raise exception 'A sub-reason must sit under a main reason.' using errcode = '22023';
        end if;
        if exists (select 1 from public.lost_reasons c where c.parent_id = new.id) then
            raise exception 'This reason has sub-reasons, so it cannot become one.' using errcode = '22023';
        end if;
    end if;
    return new;
end
$$;
create trigger lost_reasons_levels before insert or update of parent_id on public.lost_reasons
    for each row execute function private.lost_reason_levels();

-- ---------------------------------------------------------------------------
-- Competitors (§2.59 B)
-- ---------------------------------------------------------------------------

create table public.competitors (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 80),
    kind text not null default 'other' check (kind in ('school', 'college', 'coaching', 'university', 'other')),
    area text check (length(area) <= 80),
    is_active boolean not null default true,
    merged_into uuid references public.competitors (id) on delete set null,
    created_by uuid references auth.users (id) on delete set null default auth.uid(),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);
create unique index competitors_name_idx on public.competitors (institution_id, lower(btrim(name))) where merged_into is null;

alter table public.competitors enable row level security;
create policy competitors_select on public.competitors for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
revoke all on public.competitors from anon, authenticated;
grant select on public.competitors to authenticated;

alter table public.leads
    add column lost_sub_reason_id uuid references public.lost_reasons (id) on delete set null,
    add column lost_competitor_id uuid references public.competitors (id) on delete set null,
    add column lost_competitor_text text check (length(lost_competitor_text) <= 80);

-- Reopen, the bank and restore clear lost_reason_id; the detail goes with it.
create or replace function private.lost_detail_clear()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.lost_reason_id is null then
        new.lost_sub_reason_id := null;
        new.lost_competitor_id := null;
        new.lost_competitor_text := null;
    end if;
    return new;
end
$$;
create trigger leads_lost_detail_clear before update of lost_reason_id on public.leads
    for each row execute function private.lost_detail_clear();

-- ---------------------------------------------------------------------------
-- Setting and permissions
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('not_now',
     '{"type": "object", "additionalProperties": false, "properties": {
        "sub_reason_required": {"type": "boolean"},
        "competitor_required": {"type": "boolean"}}}',
     '{"sub_reason_required": false, "competitor_required": true}',
     'Not Now sheet: is a sub-reason required, is a competitor required when the reason asks (§2.59).', 'settings.manage');

insert into public.permissions (key, group_key, label_en, label_bn, owner_only, platform_only) values
    ('competitors.add', 'leads', 'Add a competitor from the Not Now sheet', 'এখন না শিটে প্রতিযোগী যোগ', false, false)
on conflict (key) do nothing;

update public.roles set permissions = permissions || array['competitors.add']
where acts_as in ('admin', 'team_lead') and not ('competitors.add' = any (permissions)) and not ('*' = any (permissions));

create or replace function private.roles_competitors_default()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.is_system and new.acts_as in ('admin', 'team_lead')
       and not ('competitors.add' = any (new.permissions)) and not ('*' = any (new.permissions)) then
        new.permissions := new.permissions || array['competitors.add'];
    end if;
    return new;
end
$$;
create trigger roles_competitors_default before insert on public.roles
    for each row execute function private.roles_competitors_default();

-- ---------------------------------------------------------------------------
-- Lists: the new reason fields, and reasons in use cannot be deleted
-- ---------------------------------------------------------------------------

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

create or replace function public.lookup_delete(p_table text, p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    n integer;
    stage_name text;
begin
    if not public.can_write() or not public.has_permission('settings.manage') then
        raise exception 'You don''t have permission to change lists.' using errcode = '42501';
    end if;
    if p_table = 'pipeline_stages' then
        select count(*), max(s.name) into n, stage_name from public.leads l join public.pipeline_stages s on s.id = l.stage_id
        where l.stage_id = p_id and l.institution_id = inst;
        if n > 0 then
            raise exception '% leads are in "%". Move them to another stage first.', n, stage_name using errcode = '23503';
        end if;
    end if;
    if p_table = 'lost_reasons' then
        select count(*) into n from public.leads l
        where l.institution_id = inst and (l.lost_reason_id = p_id or l.lost_sub_reason_id = p_id);
        if n > 0 then
            raise exception '% leads use this reason. Switch it off instead.', n using errcode = '23503';
        end if;
    end if;
    if p_table not in ('lead_sources', 'campaigns', 'courses', 'pipeline_stages', 'lost_reasons', 'tags', 'lead_types',
                       'course_fees', 'batches') then
        raise exception 'Unknown list.' using errcode = '22023';
    end if;
    begin
        execute format('delete from public.%I where id = $1 and institution_id = $2', p_table) using p_id, inst;
    exception when foreign_key_violation then
        execute format('update public.%I set is_active = false where id = $1 and institution_id = $2', p_table) using p_id, inst;
    end;
    perform private.config_version(inst, 'lookups', p_table || ':' || p_id, null, null);
end
$$;

-- ---------------------------------------------------------------------------
-- Competitors: add from the sheet, change and merge in settings
-- ---------------------------------------------------------------------------

create or replace function public.competitor_save(p_id uuid, p_row jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_name text := btrim(coalesce(p_row ->> 'name', ''));
    v_kind text := coalesce(p_row ->> 'kind', 'other');
    v_id uuid;
    old public.competitors;
begin
    if inst is null or not public.can_write()
       or not (public.has_permission('settings.manage') or (p_id is null and public.has_permission('competitors.add'))) then
        raise exception 'You can''t change competitors.' using errcode = '42501';
    end if;
    if v_name = '' or length(v_name) > 80 then
        raise exception 'Please enter the competitor''s name.' using errcode = '22023';
    end if;
    if v_kind not in ('school', 'college', 'coaching', 'university', 'other') then
        raise exception 'Unknown kind.' using errcode = '22023';
    end if;
    select id into v_id from public.competitors
    where institution_id = inst and merged_into is null and lower(btrim(name)) = lower(v_name) and id is distinct from p_id;
    if v_id is not null then
        if p_id is null then
            return v_id; -- the same name added again: use the one we have
        end if;
        raise exception 'A competitor with this name already exists.' using errcode = '23505';
    end if;
    if p_id is null then
        insert into public.competitors (institution_id, name, kind, area)
        values (inst, v_name, v_kind, nullif(btrim(p_row ->> 'area'), ''))
        returning id into v_id;
    else
        select * into old from public.competitors where id = p_id and institution_id = inst and merged_into is null for update;
        if old.id is null then
            raise exception 'Competitor not found.' using errcode = 'P0002';
        end if;
        update public.competitors set name = v_name, kind = v_kind, area = nullif(btrim(p_row ->> 'area'), ''),
            is_active = coalesce((p_row ->> 'is_active')::boolean, is_active), updated_at = now()
        where id = p_id returning id into v_id;
    end if;
    insert into public.audit_log (institution_id, actor_id, action, object_kind, object_id, before, after)
    values (inst, auth.uid(), case when p_id is null then 'competitor.create' else 'competitor.update' end, 'competitor', v_id,
        case when old.id is not null then to_jsonb(old) end, (select to_jsonb(c) from public.competitors c where c.id = v_id));
    return v_id;
end
$$;

-- Merge one competitor into another: leads move, the merged one is hidden (logged).
create or replace function public.competitor_merge(p_from uuid, p_into uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    n integer;
begin
    if inst is null or not public.can_write() or not public.has_permission('settings.manage') then
        raise exception 'You can''t change competitors.' using errcode = '42501';
    end if;
    if p_from = p_into or (select count(*) from public.competitors
                           where id in (p_from, p_into) and institution_id = inst and merged_into is null) <> 2 then
        raise exception 'Choose two different competitors.' using errcode = '22023';
    end if;
    update public.leads set lost_competitor_id = p_into where institution_id = inst and lost_competitor_id = p_from;
    get diagnostics n = row_count;
    update public.competitors set merged_into = p_into, is_active = false, updated_at = now() where id = p_from;
    insert into public.audit_log (institution_id, actor_id, action, object_kind, object_id, after)
    values (inst, auth.uid(), 'competitor.merge', 'competitor', p_from, jsonb_build_object('into', p_into, 'leads', n));
    return n;
end
$$;

-- ---------------------------------------------------------------------------
-- Not Now with a sub-reason and a competitor (§2.59 C)
-- ---------------------------------------------------------------------------

drop function public.bulk_mark_lost(uuid[], uuid, text);
drop function public.mark_lost(uuid, uuid, text, timestamptz);

create or replace function public.mark_lost(p_lead_id uuid, p_reason_id uuid, p_note text default null, p_revive_at timestamptz default null,
    p_sub_reason_id uuid default null, p_competitor_id uuid default null, p_competitor_text text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    kind text;
    reason public.lost_reasons;
    sub public.lost_reasons;
    comp public.competitors;
    v_comp_text text := nullif(left(btrim(coalesce(p_competitor_text, '')), 80), '');
    cfg jsonb;
    detail text;
    lost_stage uuid := private.stage_of_kind(inst, 'lost');
    who uuid;
begin
    l := private.pipeline_lead(p_lead_id);
    select s.kind into kind from public.pipeline_stages s where s.id = l.stage_id;
    if kind in ('won') then
        raise exception 'This lead is admitted. Use Cancel admission instead.' using errcode = '55000';
    end if;
    if kind = 'lost' then
        raise exception 'This lead is already in Not Now.' using errcode = '55000';
    end if;
    select * into reason from public.lost_reasons
    where id = p_reason_id and institution_id = inst and is_active and parent_id is null;
    if reason.id is null then
        raise exception 'Please choose why.' using errcode = '22023';
    end if;
    if cardinality(reason.course_ids) > 0 and not (reason.course_ids && l.course_ids) then
        raise exception 'This reason is not used for this lead''s course.' using errcode = '22023';
    end if;
    cfg := coalesce(private.setting(inst, 'not_now'), '{}');
    if p_sub_reason_id is not null then
        select * into sub from public.lost_reasons
        where id = p_sub_reason_id and institution_id = inst and is_active and parent_id = reason.id;
        if sub.id is null then
            raise exception 'Please choose more detail.' using errcode = '22023';
        end if;
    elsif coalesce((cfg ->> 'sub_reason_required')::boolean, false)
          and exists (select 1 from public.lost_reasons c where c.parent_id = reason.id and c.is_active) then
        raise exception 'Please choose more detail.' using errcode = '22023';
    end if;
    if p_competitor_id is not null then
        select * into comp from public.competitors where id = p_competitor_id and institution_id = inst and merged_into is null;
        if comp.id is null then
            raise exception 'Please choose where they went.' using errcode = '22023';
        end if;
        v_comp_text := null;
    end if;
    if reason.asks_competitor then
        if comp.id is null and v_comp_text is null and coalesce((cfg ->> 'competitor_required')::boolean, true) then
            raise exception 'Please choose where they went.' using errcode = '22023';
        end if;
    else
        comp := null;
        v_comp_text := null;
    end if;
    if (reason.note_required or coalesce(sub.note_required, false)) and length(btrim(coalesce(p_note, ''))) = 0 then
        raise exception 'Please add a note.' using errcode = '22023';
    end if;
    if p_revive_at is not null and p_revive_at <= now() then
        raise exception 'The "try again" date must be in the future.' using errcode = '22023';
    end if;
    detail := reason.name || coalesce(' › ' || sub.name, '') || coalesce(' · went to ' || coalesce(comp.name, v_comp_text), '');
    perform set_config('app.pipeline_action', 'on', true);
    perform set_config('app.stage_note', 'Not Now: ' || detail || coalesce(' · ' || nullif(btrim(p_note), ''), ''), true);
    update public.leads set stage_id = lost_stage, lost_reason_id = reason.id, lost_sub_reason_id = sub.id,
        lost_competitor_id = comp.id, lost_competitor_text = v_comp_text, lost_at = now(), lost_by = auth.uid(),
        lost_note = nullif(left(btrim(coalesce(p_note, '')), 1000), '')
    where id = l.id;
    perform set_config('app.stage_note', '', true);
    perform set_config('app.pipeline_action', 'off', true);
    update public.follow_ups set status = 'done', completed_at = now(), completed_by = auth.uid()
    where lead_id = l.id and status = 'pending';
    if p_revive_at is not null then
        perform private.schedule_follow_up(inst, l.id, p_revive_at, '♻️ Revive: Not Now (' || reason.name || '). Try again.', 'revive', auth.uid());
    end if;
    -- "✕ <name> moved to Not Now" to admins and the owner's Team Lead (§2.15.3, F.9), with the reason and competitor
    for who in
        select m.user_id from public.memberships m join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
        where m.institution_id = inst and m.status = 'active' and m.user_id <> auth.uid()
          and (r.acts_as = 'admin' or m.user_id = (select team_lead_id from public.memberships x
                                                    where x.institution_id = inst and x.user_id = l.assigned_to))
    loop
        perform private.notify_i18n(inst, who, 'outcome',
            jsonb_build_object('en', jsonb_build_object('title', '✕ ' || l.name || ' moved to Not Now',
                                    'body', 'By ' || coalesce((select full_name from public.profiles where id = auth.uid()), '—') || ' · ' || detail),
                               'bn', jsonb_build_object('title', '✕ ' || l.name || ' এখন না-তে গেছে',
                                    'body', coalesce((select full_name from public.profiles where id = auth.uid()), '—') || ' · '
                                        || coalesce(reason.name_bn, reason.name) || coalesce(' › ' || coalesce(sub.name_bn, sub.name), '')
                                        || coalesce(' · ' || coalesce(comp.name, v_comp_text), ''))),
            jsonb_build_object('lead_id', l.id), 'lost:' || l.id || ':' || extract(epoch from now())::bigint, false);
    end loop;
end
$$;

create or replace function public.bulk_mark_lost(p_ids uuid[], p_reason_id uuid, p_note text default null,
    p_sub_reason_id uuid default null, p_competitor_id uuid default null, p_competitor_text text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    id uuid;
    done integer := 0;
    skipped integer := 0;
    first_error text;
begin
    if not public.has_permission('leads.edit_team') then
        raise exception 'You can''t move many leads to Not Now at once.' using errcode = '42501';
    end if;
    if cardinality(coalesce(p_ids, '{}')) > 2000 then
        raise exception 'At most 2,000 leads at a time.' using errcode = '54000';
    end if;
    foreach id in array coalesce(p_ids, '{}') loop
        begin
            perform public.mark_lost(id, p_reason_id, p_note, null, p_sub_reason_id, p_competitor_id, p_competitor_text);
            done := done + 1;
        exception when others then
            skipped := skipped + 1;
            first_error := coalesce(first_error, sqlerrm);
        end;
    end loop;
    return jsonb_build_object('done', done, 'skipped', skipped, 'error', case when done = 0 then first_error end);
end
$$;

-- ---------------------------------------------------------------------------
-- The Not Now report (§2.59.4 1): leads moved to Not Now in a period and still there
-- ---------------------------------------------------------------------------

create or replace function private.not_now_base(p_institution_id uuid, p_from date, p_to date)
returns table (id uuid, name text, reason_id uuid, sub_reason_id uuid, competitor_id uuid, competitor_text text,
               source_id uuid, assigned_to uuid, course_id uuid, lost_at timestamptz, days_open integer)
language sql
stable
security definer
set search_path = ''
as $$
    select l.id, l.name, l.lost_reason_id, l.lost_sub_reason_id, l.lost_competitor_id, l.lost_competitor_text,
           l.source_id, l.assigned_to, l.course_ids[1], l.lost_at,
           greatest(0, (l.lost_at::date - l.created_at::date))::integer
    from public.leads l
    join public.institutions i on i.id = l.institution_id
    where l.institution_id = p_institution_id and l.lost_reason_id is not null and l.deleted_at is null and l.merged_into is null
      and l.lost_at >= (p_from::timestamp at time zone i.time_zone) and l.lost_at < ((p_to + 1)::timestamp at time zone i.time_zone)
      and public.lead_visible(p_institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
$$;

-- p_by: source | counsellor | course | month — the second breakdown next to the reasons.
create or replace function public.not_now_report(p_from date, p_to date, p_by text default 'source')
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if p_to < p_from or p_to > p_from + 800 then
        raise exception 'Choose a shorter period.' using errcode = '22023';
    end if;
    if coalesce(p_by, 'source') not in ('source', 'counsellor', 'course', 'month') then
        raise exception 'Unknown breakdown.' using errcode = '22023';
    end if;
    return (
        with b as (select * from private.not_now_base(inst, p_from, p_to)),
        by_key as (
            select case p_by when 'counsellor' then b.assigned_to::text when 'course' then b.course_id::text
                             when 'month' then to_char(b.lost_at at time zone tz, 'YYYY-MM') else b.source_id::text end as k,
                   b.reason_id, count(*) as n
            from b group by 1, 2
        )
        select jsonb_build_object(
            'total', (select count(*) from b),
            'avg_days', (select round(avg(days_open)) from b),
            'reasons', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'name', r.name, 'name_bn', r.name_bn,
                    'group_key', r.group_key, 'count', x.n,
                    'subs', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'name_bn', s.name_bn, 'count', y.n)
                                        order by y.n desc)
                                      from (select b2.sub_reason_id, count(*) as n from b b2
                                            where b2.reason_id = r.id and b2.sub_reason_id is not null group by 1) y
                                      join public.lost_reasons s on s.id = y.sub_reason_id), '[]'))
                    order by x.n desc, r.sort_order)
                from (select b.reason_id, count(*) as n from b group by 1) x
                join public.lost_reasons r on r.id = x.reason_id), '[]'),
            'by', coalesce((select jsonb_agg(jsonb_build_object('key', g.k, 'label', g.label, 'count', g.n, 'top_reason', g.top)
                    order by g.n desc, g.label)
                from (select k, sum(n)::integer as n,
                             case p_by when 'counsellor' then coalesce(private.person_name(k::uuid), '—')
                                       when 'course' then coalesce((select c.name from public.courses c where c.id = k::uuid), '—')
                                       when 'month' then k
                                       else coalesce((select s.name from public.lead_sources s where s.id = k::uuid), '—') end as label,
                             (select r.name from by_key t join public.lost_reasons r on r.id = t.reason_id
                              where t.k is not distinct from by_key.k order by t.n desc, r.sort_order limit 1) as top
                      from by_key group by k) g), '[]'),
            'competitors', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', coalesce(cc.name, c.txt), 'typed', cc.id is null,
                    'count', c.n) order by c.n desc)
                from (select b.competitor_id as id, case when b.competitor_id is null then b.competitor_text end as txt, count(*) as n
                      from b where b.competitor_id is not null or b.competitor_text is not null group by 1, 2) c
                left join public.competitors cc on cc.id = c.id), '[]'))
    );
end
$$;

-- Drill-down: the leads behind a number (≤100, newest first).
create or replace function public.not_now_leads(p_from date, p_to date, p_reason_id uuid default null,
    p_competitor_id uuid default null, p_by text default null, p_key text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return coalesce((
        select jsonb_agg(jsonb_build_object('id', b.id, 'name', b.name, 'lost_at', b.lost_at,
                'reason', r.name, 'reason_bn', r.name_bn, 'sub_reason', s.name,
                'competitor', coalesce(c.name, b.competitor_text), 'assigned', private.person_name(b.assigned_to))
                order by b.lost_at desc)
        from (select * from private.not_now_base(inst, p_from, p_to) b0
              where (p_reason_id is null or b0.reason_id = p_reason_id or b0.sub_reason_id = p_reason_id)
                and (p_competitor_id is null or b0.competitor_id = p_competitor_id)
                and (p_by is null or p_key is null or p_key = case p_by when 'counsellor' then b0.assigned_to::text
                        when 'course' then b0.course_id::text when 'month' then to_char(b0.lost_at at time zone tz, 'YYYY-MM')
                        else b0.source_id::text end)
              order by b0.lost_at desc limit 100) b
        join public.lost_reasons r on r.id = b.reason_id
        left join public.lost_reasons s on s.id = b.sub_reason_id
        left join public.competitors c on c.id = b.competitor_id), '[]');
end
$$;

revoke execute on function private.lost_reason_defaults(), private.lost_reason_levels(), private.lost_detail_clear(),
    private.roles_competitors_default(), private.not_now_base(uuid, date, date) from public, anon, authenticated;
revoke execute on function public.competitor_save(uuid, jsonb), public.competitor_merge(uuid, uuid),
    public.mark_lost(uuid, uuid, text, timestamptz, uuid, uuid, text), public.bulk_mark_lost(uuid[], uuid, text, uuid, uuid, text),
    public.not_now_report(date, date, text), public.not_now_leads(date, date, uuid, uuid, text, text) from public, anon;
grant execute on function public.competitor_save(uuid, jsonb), public.competitor_merge(uuid, uuid),
    public.mark_lost(uuid, uuid, text, timestamptz, uuid, uuid, text), public.bulk_mark_lost(uuid[], uuid, text, uuid, uuid, text),
    public.not_now_report(date, date, text), public.not_now_leads(date, date, uuid, uuid, text, text) to authenticated;
