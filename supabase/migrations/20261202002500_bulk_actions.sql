-- 2-N: marking and bulk actions on the leads list (§2.4.11, §2.4.12): rating, note and tags for
-- many leads at once. Stage, Not Now, Give to, Next call, Share, To bank and Delete already have
-- their own RPCs. Decision D125.

-- The marked leads this person may edit, in one place. At most 2,000 a call.
create or replace function private.bulk_editable(p_ids uuid[])
returns setof public.leads
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if cardinality(coalesce(p_ids, '{}')) > 2000 then
        raise exception 'At most 2,000 leads at a time.' using errcode = '54000';
    end if;
    return query
        select l.* from public.leads l
        where l.institution_id = inst and l.id = any (p_ids) and l.deleted_at is null and l.merged_into is null
          and l.banked_at is null
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
          and public.can_edit_lead(inst, l.assigned_to);
end
$$;

-- Hot, Warm, Cold or none. The timeline line comes from the leads trigger.
create or replace function public.bulk_set_rating(p_ids uuid[], p_rating text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    ids uuid[];
    total integer := cardinality(coalesce(p_ids, '{}'));
begin
    if p_rating is not null and p_rating not in ('hot', 'warm', 'cold') then
        raise exception 'Unknown rating.' using errcode = '22023';
    end if;
    select coalesce(array_agg(e.id), '{}') into ids from private.bulk_editable(p_ids) e;
    update public.leads l set rating = p_rating, version = l.version + 1, updated_at = now()
    where l.id = any (ids) and l.rating is distinct from p_rating;
    return jsonb_build_object('done', cardinality(ids), 'skipped', total - cardinality(ids));
end
$$;

-- "Added below the leads' notes, with today's date and your name. Old notes stay." (§2.4.12)
create or replace function public.add_lead_note(p_ids uuid[], p_text text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_text text := btrim(coalesce(p_text, ''));
    head text;
    n integer;
    total integer := cardinality(coalesce(p_ids, '{}'));
begin
    if v_text = '' then
        raise exception 'Please write the note.' using errcode = '22023';
    end if;
    if length(v_text) > 2000 then
        raise exception 'A note can be at most 2,000 characters.' using errcode = '22023';
    end if;
    head := '— ' || to_char((now() at time zone coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka'))::date,
        'FMDD Mon YYYY') || ' · ' || coalesce(private.person_name(auth.uid()), 'Someone');
    with t as (
        update public.leads l
        set notes = right(concat_ws(E'\n\n', nullif(l.notes, ''), head || E'\n' || v_text), 20000),
            version = l.version + 1, updated_at = now()
        where l.id in (select e.id from private.bulk_editable(p_ids) e)
        returning l.id, l.institution_id
    )
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    select t.institution_id, t.id, auth.uid(), 'note_added', jsonb_build_object('text', left(v_text, 500), 'count', total)
    from t;
    get diagnostics n = row_count;
    return jsonb_build_object('done', n, 'skipped', total - n);
end
$$;

-- Add and remove tags. Adding never duplicates a tag a lead already has.
create or replace function public.bulk_tags(p_ids uuid[], p_add uuid[] default '{}', p_remove uuid[] default '{}')
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    ids uuid[];
    adds uuid[];
    removes uuid[];
    total integer := cardinality(coalesce(p_ids, '{}'));
begin
    select array_agg(e.id) into ids from private.bulk_editable(p_ids) e;
    ids := coalesce(ids, '{}');
    select coalesce(array_agg(t.id), '{}') into adds from public.tags t
    where t.institution_id = inst and t.id = any (coalesce(p_add, '{}'));
    select coalesce(array_agg(t.id), '{}') into removes from public.tags t
    where t.institution_id = inst and t.id = any (coalesce(p_remove, '{}')) and not t.id = any (adds);
    with ins as (
        insert into public.lead_tags (lead_id, tag_id, institution_id)
        select l, t, inst from unnest(ids) l cross join unnest(adds) t
        on conflict do nothing
        returning lead_id, tag_id
    )
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    select inst, ins.lead_id, auth.uid(), 'tag_added', jsonb_build_object('tag_id', ins.tag_id, 'name', tg.name)
    from ins join public.tags tg on tg.id = ins.tag_id;
    with del as (
        delete from public.lead_tags lt where lt.lead_id = any (ids) and lt.tag_id = any (removes)
        returning lt.lead_id, lt.tag_id
    )
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    select inst, del.lead_id, auth.uid(), 'tag_removed', jsonb_build_object('tag_id', del.tag_id, 'name', tg.name)
    from del join public.tags tg on tg.id = del.tag_id;
    update public.leads set updated_at = now() where id = any (ids);
    return jsonb_build_object('done', cardinality(ids), 'skipped', total - cardinality(ids));
end
$$;

revoke execute on function private.bulk_editable(uuid[]) from public, anon, authenticated;
revoke execute on function public.bulk_set_rating(uuid[], text), public.add_lead_note(uuid[], text),
    public.bulk_tags(uuid[], uuid[], uuid[]) from public, anon;
grant execute on function public.bulk_set_rating(uuid[], text), public.add_lead_note(uuid[], text),
    public.bulk_tags(uuid[], uuid[], uuid[]) to authenticated;
