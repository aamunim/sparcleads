-- Rollback for 20261202002800_not_now_reasons.sql
drop function if exists public.not_now_leads(date, date, uuid, uuid, text, text), public.not_now_report(date, date, text),
    private.not_now_base(uuid, date, date), public.competitor_merge(uuid, uuid), public.competitor_save(uuid, jsonb),
    public.bulk_mark_lost(uuid[], uuid, text, uuid, uuid, text), public.mark_lost(uuid, uuid, text, timestamptz, uuid, uuid, text);
drop trigger if exists roles_competitors_default on public.roles;
drop trigger if exists leads_lost_detail_clear on public.leads;
drop trigger if exists lost_reasons_levels on public.lost_reasons;
drop trigger if exists lost_reasons_defaults on public.lost_reasons;
drop function if exists private.roles_competitors_default(), private.lost_detail_clear(), private.lost_reason_levels(),
    private.lost_reason_defaults();
update public.roles set permissions = array_remove(permissions, 'competitors.add');
delete from public.permissions where key = 'competitors.add';
delete from public.app_settings where key = 'not_now';
delete from public.setting_definitions where key = 'not_now';
alter table public.leads drop column if exists lost_sub_reason_id, drop column if exists lost_competitor_id,
    drop column if exists lost_competitor_text;
drop table if exists public.competitors;
delete from public.lost_reasons where parent_id is not null;
alter table public.lost_reasons drop column if exists parent_id, drop column if exists group_key, drop column if exists asks_competitor,
    drop column if exists note_required, drop column if exists suggest_revive_months, drop column if exists course_ids;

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

create or replace function public.mark_lost(p_lead_id uuid, p_reason_id uuid, p_note text default null, p_revive_at timestamptz default null)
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
    select * into reason from public.lost_reasons where id = p_reason_id and institution_id = inst and is_active;
    if reason.id is null then
        raise exception 'Please choose why the lead is moving to Not Now.' using errcode = '22023';
    end if;
    if lower(reason.name) like 'other%' and length(btrim(coalesce(p_note, ''))) = 0 then
        raise exception 'Please add a note for "%".', reason.name using errcode = '22023';
    end if;
    if p_revive_at is not null and p_revive_at <= now() then
        raise exception 'The "try again" date must be in the future.' using errcode = '22023';
    end if;
    perform set_config('app.pipeline_action', 'on', true);
    perform set_config('app.stage_note', 'Not Now: ' || reason.name || coalesce(' · ' || nullif(btrim(p_note), ''), ''), true);
    update public.leads set stage_id = lost_stage, lost_reason_id = reason.id, lost_at = now(), lost_by = auth.uid(),
        lost_note = nullif(left(btrim(coalesce(p_note, '')), 1000), '')
    where id = l.id;
    perform set_config('app.stage_note', '', true);
    perform set_config('app.pipeline_action', 'off', true);
    update public.follow_ups set status = 'done', completed_at = now(), completed_by = auth.uid()
    where lead_id = l.id and status = 'pending';
    if p_revive_at is not null then
        perform private.schedule_follow_up(inst, l.id, p_revive_at, '♻️ Revive: Not Now (' || reason.name || '). Try again.', 'revive', auth.uid());
    end if;
    -- "✕ <name> moved to Not Now" to admins and the owner's Team Lead (§2.15.3, F.9)
    for who in
        select m.user_id from public.memberships m join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
        where m.institution_id = inst and m.status = 'active' and m.user_id <> auth.uid()
          and (r.acts_as = 'admin' or m.user_id = (select team_lead_id from public.memberships x
                                                    where x.institution_id = inst and x.user_id = l.assigned_to))
    loop
        perform private.notify_i18n(inst, who, 'outcome',
            jsonb_build_object('en', jsonb_build_object('title', '✕ ' || l.name || ' moved to Not Now',
                                    'body', 'By ' || coalesce((select full_name from public.profiles where id = auth.uid()), '—') || ' · ' || reason.name),
                               'bn', jsonb_build_object('title', '✕ ' || l.name || ' এখন না-তে গেছে',
                                    'body', coalesce((select full_name from public.profiles where id = auth.uid()), '—') || ' · ' || reason.name)),
            jsonb_build_object('lead_id', l.id), 'lost:' || l.id || ':' || extract(epoch from now())::bigint, false);
    end loop;
end
$$;

create or replace function public.bulk_mark_lost(p_ids uuid[], p_reason_id uuid, p_note text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    id uuid;
    done integer := 0;
    skipped integer := 0;
begin
    if not public.has_permission('leads.edit_team') then
        raise exception 'You can''t move many leads to Not Now at once.' using errcode = '42501';
    end if;
    foreach id in array coalesce(p_ids, '{}') loop
        begin
            perform public.mark_lost(id, p_reason_id, p_note, null);
            done := done + 1;
        exception when others then
            skipped := skipped + 1;
        end;
    end loop;
    return jsonb_build_object('done', done, 'skipped', skipped);
end
$$;

revoke execute on function public.mark_lost(uuid, uuid, text, timestamptz), public.bulk_mark_lost(uuid[], uuid, text) from public, anon;
grant execute on function public.mark_lost(uuid, uuid, text, timestamptz), public.bulk_mark_lost(uuid[], uuid, text) to authenticated;
