-- Lead card designer (D307, §2.31): which facts, badges and buttons a card of the Leads list shows.
-- Its own setting, so an older app that saves `lead_cards` does not wipe it.

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('lead_card_design',
     '{"type": "object", "additionalProperties": false, "required": ["facts", "badges", "actions"], "properties": {
        "facts": {"type": "array", "maxItems": 4, "uniqueItems": true, "items": {"type": "string",
            "pattern": "^(course|source|phone|assigned_to|guardian|stage_days|fee|added|field:[a-z][a-z0-9_]{1,39})$"}},
        "badges": {"type": "array", "maxItems": 5, "items": {"type": "object", "additionalProperties": false,
            "required": ["when", "is", "color", "text"], "properties": {
                "when": {"type": "string", "pattern": "^(rating|source|course|fee|stage_days|not_called|field:[a-z][a-z0-9_]{1,39})$"},
                "is": {"type": "string", "maxLength": 80},
                "color": {"type": "string", "enum": ["red", "amber", "green", "blue", "purple", "grey"]},
                "text": {"type": "string", "minLength": 1, "maxLength": 20}}}},
        "actions": {"type": "array", "maxItems": 3, "uniqueItems": true, "items": {"type": "string",
            "enum": ["call", "whatsapp", "sms", "note", "next_call"]}}}}',
     '{"facts": ["course", "source"], "badges": [], "actions": ["whatsapp", "call"]}',
     'Lead card design: up to 4 facts under the name, up to 5 badge rules (condition, colour, text) and up to 3 buttons.',
     'settings.manage');

-- What the design needs and `leads_list` does not carry, for the leads on screen. Only leads this person can
-- see; own fields only when they are in the design, marked "show on card" and not sensitive.
create or replace function public.lead_card_facts(p_lead_ids uuid[])
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    design jsonb;
    wanted text[];
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    design := private.setting(inst, 'lead_card_design');
    select coalesce(array_agg(d.key), '{}') into wanted
    from public.custom_field_defs d
    where d.institution_id = inst and d.entity = 'lead' and d.show_on_card and not d.is_sensitive and d.archived_at is null
      and 'field:' || d.key in (
          select jsonb_array_elements_text(design -> 'facts')
          union all
          select b ->> 'when' from jsonb_array_elements(design -> 'badges') b);
    return coalesce((
        select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
            'lead_id', l.id,
            'assignee', p.full_name,
            'guardian', (select coalesce(g.name, g.phone) from public.lead_guardians g
                         where g.lead_id = l.id and g.institution_id = inst
                         order by g.is_primary desc, g.sort_order, g.created_at limit 1),
            'fee', case when l.fee_paid > 0 and l.fee_due is not null and l.fee_due <= 0 then 'paid' else l.fee_status end,
            'custom', (select jsonb_object_agg(c.key, c.value) from jsonb_each(l.custom) c where c.key = any (wanted)))))
        from public.leads l
        left join public.profiles p on p.id = l.assigned_to
        where l.institution_id = inst and l.id = any (p_lead_ids[1:300])
          and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
    ), '[]'::jsonb);
end
$$;
revoke execute on function public.lead_card_facts(uuid[]) from public, anon;
grant execute on function public.lead_card_facts(uuid[]) to authenticated;
