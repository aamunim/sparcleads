-- Settings → Forms & fields (D229): the custom field list with how many records hold a value, the field order,
-- and the blocked numbers / words list for the app.

-- Fields of one record type, in order, archived last. `used` (records holding a value) only for config.fields.
create or replace function public.fields_list(p_entity text default 'lead')
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    manage boolean := public.has_permission('config.fields');
    tbl text := case p_entity when 'lead' then 'leads' when 'guardian' then 'guardians' when 'student' then 'students'
        when 'payment' then 'fee_payments' when 'referrer' then 'referrers' when 'structure_node' then 'structure_nodes' end;
    counts jsonb := '{}';
begin
    if inst is null or not public.is_active_member() then
        return '[]';
    end if;
    if tbl is null then
        raise exception 'Unknown record type.' using errcode = '22023';
    end if;
    if manage and to_regclass('public.' || tbl) is not null then
        execute format('select coalesce(jsonb_object_agg(k, n), ''{}'') from (select k, count(*) n from public.%I t, '
            || 'jsonb_object_keys(t.custom) k where t.institution_id = $1 group by k) s', tbl)
            using inst into counts;
    end if;
    return coalesce((
        select jsonb_agg(jsonb_build_object('id', d.id, 'key', d.key, 'type', d.type, 'label_en', d.label_en,
                'label_bn', d.label_bn, 'help_en', d.help_en, 'help_bn', d.help_bn, 'config', d.config,
                'searchable', d.is_searchable, 'show_on_card', d.show_on_card, 'sort', d.sort,
                'archived', d.archived_at is not null,
                'used', case when manage then coalesce((counts ->> d.key)::int, 0) end)
            order by d.archived_at is not null, d.sort, d.created_at)
        from public.custom_field_defs d
        where d.institution_id = inst and d.entity = p_entity), '[]');
end
$$;

-- New order of a record type's fields: the ids in order; fields not named keep their sort.
create or replace function public.fields_reorder(p_entity text, p_ids uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.can_write() or not public.has_permission('config.fields') then
        raise exception 'You don''t have permission to change fields.' using errcode = '42501';
    end if;
    if coalesce(array_length(p_ids, 1), 0) > 300 then
        raise exception 'At most 300 fields per record type.' using errcode = '54000';
    end if;
    update public.custom_field_defs d set sort = o.n
    from unnest(p_ids) with ordinality o(id, n)
    where d.id = o.id and d.institution_id = inst and d.entity = p_entity and d.sort is distinct from o.n::int;
    perform private.config_version(inst, 'fields', p_entity || '.order', null, to_jsonb(p_ids));
end
$$;

-- Blocked numbers, emails and words still in force (forms.block), newest first.
create or replace function public.blocks_list()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.is_active_member() or not public.has_permission('forms.block') then
        raise exception 'You don''t have permission to see the block list.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'contacts', coalesce((
            select jsonb_agg(jsonb_build_object('kind', c.kind, 'value', c.value_norm, 'reason', c.reason,
                    'expires_at', c.expires_at, 'created_at', c.created_at, 'by', p.full_name) order by c.created_at desc)
            from public.blocked_contacts c left join public.profiles p on p.id = c.added_by
            where c.institution_id = inst and c.kind in ('phone', 'email') and (c.expires_at is null or c.expires_at > now())), '[]'),
        'words', coalesce((
            select jsonb_agg(jsonb_build_object('word', w.word, 'created_at', w.created_at, 'by', p.full_name)
                order by w.created_at desc)
            from public.blocked_words w left join public.profiles p on p.id = w.added_by
            where w.institution_id = inst), '[]'));
end
$$;

revoke execute on function public.fields_list(text), public.fields_reorder(text, uuid[]), public.blocks_list()
    from public, anon;
grant execute on function public.fields_list(text), public.fields_reorder(text, uuid[]), public.blocks_list() to authenticated;
