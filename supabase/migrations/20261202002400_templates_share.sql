-- 2-M: message templates (§5.1 / 02 §7 and review additions) and sharing leads on WhatsApp (§2.20).
-- The template settings, the template table with its six seed templates, the list for the sheet and
-- the manage screen, the lead details the app fills them with (and the consent check), save and
-- delete, the "sent" log; the share fields, the people with a WhatsApp number, the share log.
-- Decisions D121–D124.

-- ---------------------------------------------------------------------------
-- Settings (§7.1)
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('message_templates',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"},
        "who": {"type": "object", "additionalProperties": false, "properties": {
            "mode": {"enum": ["all", "roles", "users"]},
            "roles": {"type": "array", "items": {"type": "string"}, "maxItems": 50},
            "user_ids": {"type": "array", "items": {"type": "string"}, "maxItems": 500}}},
        "tap": {"enum": ["sheet", "long_press"]},
        "institute": {"type": "object", "additionalProperties": false, "properties": {
            "name": {"type": "string", "maxLength": 120},
            "address": {"type": "string", "maxLength": 500},
            "map_link": {"type": "string", "maxLength": 300},
            "phone": {"type": "string", "maxLength": 30}}}}}',
     '{"enabled": true, "who": {"mode": "all", "roles": [], "user_ids": []}, "tap": "sheet",
       "institute": {"name": "", "address": "", "map_link": "", "phone": ""}}',
     'Message templates: on/off, who may use them, what the WhatsApp/SMS button does, institute details (§5.1).',
     'settings.manage');

-- ---------------------------------------------------------------------------
-- Permission leads.share, on for every role by default (§2.20 review additions, D123)
-- ---------------------------------------------------------------------------

insert into public.permissions (key, group_key, label_en, label_bn, owner_only, platform_only) values
    ('leads.share', 'leads', 'Share leads on WhatsApp', 'হোয়াটসঅ্যাপে লিড শেয়ার', false, false)
on conflict (key) do nothing;

update public.roles set permissions = permissions || array['leads.share']
where not ('leads.share' = any (permissions)) and not ('*' = any (permissions));

create or replace function private.roles_share_default()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    -- Only the roles the institution starts with; a role made later chooses for itself.
    if new.is_system or new.key in ('manager', 'accounts', 'viewer') then
        if not ('leads.share' = any (new.permissions)) and not ('*' = any (new.permissions)) then
            new.permissions := new.permissions || array['leads.share'];
        end if;
    end if;
    return new;
end
$$;
create trigger roles_share_default before insert on public.roles
    for each row execute function private.roles_share_default();

-- ---------------------------------------------------------------------------
-- Table (§7.2 and the 5.1 additions)
-- ---------------------------------------------------------------------------

create table public.message_templates (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 60),
    body text not null check (length(btrim(body)) between 1 and 2000),
    lang text not null default 'bn' check (lang in ('bn', 'en')),
    channels text[] not null default '{whatsapp,sms}'
        check (cardinality(channels) between 1 and 3 and channels <@ array['whatsapp', 'sms', 'email']),
    category text not null default 'other' check (category in ('welcome', 'fee', 'visit', 'admission', 'papers',
        'follow_up', 'event', 'greeting', 'feedback', 'other')),
    course_ids uuid[] not null default '{}',
    is_shared boolean not null default false,
    owner_id uuid references auth.users (id) on delete cascade default auth.uid(),
    sort_order integer not null default 0,
    is_active boolean not null default true,
    use_count integer not null default 0,
    last_used_at timestamptz,
    version integer not null default 1,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    check (is_shared or owner_id is not null)
);
create unique index message_templates_name_key on public.message_templates (institution_id,
    (case when is_shared then '00000000-0000-0000-0000-000000000000'::uuid else owner_id end), lower(btrim(name)));
create index message_templates_owner_idx on public.message_templates (owner_id) where not is_shared;

alter table public.message_templates enable row level security;
create policy message_templates_select on public.message_templates for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and (is_shared or owner_id = (select auth.uid())));
revoke all on public.message_templates from anon, authenticated;
grant select on public.message_templates to authenticated;

alter table public.call_logs add constraint call_logs_template_fk
    foreign key (template_id) references public.message_templates (id) on delete set null;
create index call_logs_template_idx on public.call_logs (template_id) where template_id is not null;

-- ---------------------------------------------------------------------------
-- Seed: six shared Bangla templates per institution (§7.2, the 5.1 additions)
-- ---------------------------------------------------------------------------

create or replace function private.seed_templates(p_institution_id uuid)
returns void
language sql
security definer
set search_path = ''
as $$
    insert into public.message_templates (institution_id, name, body, lang, channels, category, is_shared, owner_id, sort_order)
    select p_institution_id, t.name, t.body, 'bn', '{whatsapp,sms}', t.category, true, null, t.sort
    from (values
        ('👋 স্বাগতম', E'আসসালামু আলাইকুম {first_name},\n{institute}-এ আগ্রহ দেখানোর জন্য ধন্যবাদ। আমি {my_name}। {course} নিয়ে যেকোনো প্রশ্নে আমাকে কল করুন: {my_phone}', 'welcome', 1),
        ('💰 ফি-র তালিকা', E'{first_name}, {course}-এর ফি:\n{fee}\nবিস্তারিত জানতে কল করুন: {my_phone}', 'fee', 2),
        ('📍 ক্যাম্পাসের ঠিকানা', E'{institute}\nঠিকানা: {address}\nম্যাপ: {map_link}\nঅফিস: {office_phone}', 'visit', 3),
        ('🏫 ভিজিটের কথা মনে করানো', E'{first_name}, আপনার ক্যাম্পাস ভিজিট {visit_time}। ঠিকানা: {address}\nম্যাপ: {map_link}', 'visit', 4),
        ('📄 যে কাগজ লাগবে', E'{first_name}, ভর্তির জন্য এই কাগজগুলো আনুন:\n{papers_missing}\nপ্রশ্ন থাকলে: {my_phone}', 'papers', 5),
        ('⏰ কল ধরতে পারেননি', E'আসসালামু আলাইকুম {first_name}, {institute} থেকে {my_name} কল করেছিলাম। সুবিধামতো সময়ে কল ব্যাক করুন: {my_phone}', 'follow_up', 6)
    ) as t(name, body, category, sort)
    on conflict do nothing
$$;

create or replace function private.seed_templates_trigger()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform private.seed_templates(new.id);
    return new;
end
$$;
create trigger institutions_seed_templates after insert on public.institutions
    for each row execute function private.seed_templates_trigger();
do $$
begin
    perform private.seed_templates(id) from public.institutions i where i.status <> 'deleted'
        and not exists (select 1 from public.message_templates t where t.institution_id = i.id);
end
$$;

-- ---------------------------------------------------------------------------
-- Who may use them (§7.1 can_use_templates)
-- ---------------------------------------------------------------------------

create or replace function private.can_use_templates(p_institution_id uuid, p_user uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    cfg jsonb := private.setting(p_institution_id, 'message_templates');
    mode text := coalesce(cfg #>> '{who,mode}', 'all');
begin
    if not exists (select 1 from public.memberships m where m.institution_id = p_institution_id and m.user_id = p_user
                   and m.status = 'active') then
        return false;
    end if;
    if not coalesce((cfg ->> 'enabled')::boolean, true) then
        return false;
    end if;
    if private.user_has_permission(p_institution_id, p_user, 'settings.manage') or mode = 'all' then
        return true;
    end if;
    if mode = 'users' then
        return coalesce(cfg #> '{who,user_ids}', '[]') ? p_user::text;
    end if;
    return exists (select 1 from public.memberships m join public.roles r on r.id = m.role_id
                   where m.institution_id = p_institution_id and m.user_id = p_user
                     and coalesce(cfg #> '{who,roles}', '[]') ? r.key);
end
$$;

create or replace function private.template_row(t public.message_templates)
returns jsonb
language sql
stable
set search_path = ''
as $$
    select jsonb_build_object('id', t.id, 'name', t.name, 'body', t.body, 'lang', t.lang, 'channels', to_jsonb(t.channels),
        'category', t.category, 'course_ids', to_jsonb(t.course_ids), 'is_shared', t.is_shared, 'mine', t.owner_id = auth.uid(),
        'sort_order', t.sort_order, 'is_active', t.is_active, 'use_count', t.use_count, 'version', t.version)
$$;

-- The sheet (p_lead_id set: active ones for that channel and the lead's courses) or the manage
-- screen (p_lead_id null: every visible one), with the settings the app needs.
create or replace function public.templates_list(p_channel text default null, p_lead_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    me uuid := auth.uid();
    cfg jsonb;
    courses uuid[];
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    cfg := private.setting(inst, 'message_templates');
    if p_lead_id is not null then
        select l.course_ids || coalesce(array[l.pipeline_course_id], '{}') into courses from public.leads l
        where l.id = p_lead_id and l.institution_id = inst
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at);
        if not found then
            raise exception 'Lead not found.' using errcode = 'P0002';
        end if;
    end if;
    return jsonb_build_object(
        'enabled', coalesce((cfg ->> 'enabled')::boolean, true),
        'tap', coalesce(cfg ->> 'tap', 'sheet'),
        'can_use', private.can_use_templates(inst, me),
        'can_manage', public.has_permission('settings.manage'),
        'settings', case when public.has_permission('settings.manage') then cfg end,
        'templates', case when private.can_use_templates(inst, me) or public.has_permission('settings.manage') then
            coalesce((select jsonb_agg(private.template_row(t) order by
                    case when p_lead_id is null then 0 else -t.use_count end, not t.is_shared, t.sort_order, lower(t.name))
                from public.message_templates t
                where t.institution_id = inst and (t.is_shared or t.owner_id = me)
                  and (p_lead_id is null or (t.is_active
                       and (p_channel is null or p_channel = any (t.channels))
                       and (cardinality(t.course_ids) = 0 or t.course_ids && courses)))), '[]')
            else '[]' end);
end
$$;

-- What the app fills a template with for this lead (§7.3), and the consent answer for WhatsApp and
-- SMS (§1.25.6). Values the system does not keep yet (fee, batch, papers) come back empty, so the
-- sheet lists them under "Not known for this lead" (D122).
create or replace function public.template_context(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    cfg jsonb;
    ins jsonb;
    me public.profiles;
    inst_name text;
    pt uuid;
    gate_wa jsonb := '{"allow": true}';
    gate_sms jsonb := '{"allow": true}';
    course record;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    select * into l from public.leads x where x.id = p_lead_id and x.institution_id = inst and x.deleted_at is null
        and x.merged_into is null
        and public.lead_visible(inst, x.assigned_to, x.created_by, x.course_ids, x.deleted_at, x.merged_into, x.banked_at);
    if l.id is null then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    cfg := private.setting(inst, 'message_templates');
    ins := coalesce(cfg -> 'institute', '{}');
    select * into me from public.profiles where id = auth.uid();
    select coalesce(nullif(btrim(i.name), ''), '') into inst_name from public.institutions i where i.id = inst;
    select c.name, c.name_bn into course from public.courses c
    where c.id = coalesce(l.pipeline_course_id, l.course_ids[1]) and c.institution_id = inst;
    if l.phone is not null then
        pt := private.contact_point(inst, 'phone', l.phone, false);
        if pt is not null then
            gate_wa := private.can_message(inst, pt, 'whatsapp', 'transactional', now());
            gate_sms := private.can_message(inst, pt, 'sms', 'transactional', now());
        end if;
    end if;
    return jsonb_build_object(
        'lead', jsonb_build_object('id', l.id, 'name', l.name, 'phone', l.phone, 'whatsapp_number', l.whatsapp_number,
            'whatsapp_username', l.whatsapp_username),
        'values', jsonb_build_object(
            'name', l.name,
            'first_name', split_part(btrim(l.name), ' ', 1),
            'course', course.name,
            'course_bn', coalesce(course.name_bn, course.name),
            'visit_at', (select v.planned_at from public.lead_visits v where v.lead_id = l.id and v.status = 'planned'
                         order by v.planned_at limit 1),
            'next_call_at', l.next_follow_up_at,
            'my_name', coalesce(nullif(btrim(me.full_name), ''), ''),
            'my_phone', coalesce(me.whatsapp_number, ''),
            'institute', coalesce(nullif(btrim(ins ->> 'name'), ''), inst_name),
            'address', coalesce(ins ->> 'address', ''),
            'map_link', coalesce(ins ->> 'map_link', ''),
            'office_phone', coalesce(ins ->> 'phone', ''),
            'time_zone', (select i.time_zone from public.institutions i where i.id = inst)),
        'consent', jsonb_build_object('whatsapp', gate_wa, 'sms', gate_sms));
end
$$;

-- Save one template. Shared ones need settings.manage; others only their own (§7.2 RLS rules).
create or replace function public.template_save(p_id uuid, p_row jsonb, p_version integer default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    me uuid := auth.uid();
    admin boolean := public.has_permission('settings.manage');
    old public.message_templates;
    v_name text := btrim(coalesce(p_row ->> 'name', ''));
    v_body text := btrim(coalesce(p_row ->> 'body', ''));
    v_channels text[];
    v_courses uuid[];
    v_shared boolean;
    v_id uuid;
begin
    if inst is null or not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if not admin and not private.can_use_templates(inst, me) then
        raise exception 'Message templates are turned off for you. Ask an admin.' using errcode = '42501';
    end if;
    if p_id is not null then
        select * into old from public.message_templates where id = p_id and institution_id = inst for update;
        if old.id is null or not (old.is_shared or old.owner_id = me) then
            raise exception 'Template not found.' using errcode = 'P0002';
        end if;
        if (old.is_shared and not admin) or (not old.is_shared and old.owner_id <> me) then
            raise exception 'You can change only your own templates.' using errcode = '42501';
        end if;
        if p_version is not null and p_version <> old.version then
            raise exception 'Someone else changed this template. Open it again.' using errcode = '40001';
        end if;
    end if;
    if v_name = '' or length(v_name) > 60 then
        raise exception 'Please give the template a name.' using errcode = '22023';
    end if;
    if v_body = '' then
        raise exception 'Please write the message.' using errcode = '22023';
    end if;
    if v_body ~ '\{[a-z_]*($|[^a-z_}])' then
        raise exception 'Close the detail: %', substring(v_body from '\{[a-z_]*') using errcode = '22023';
    end if;
    v_channels := coalesce((select array_agg(distinct x) from jsonb_array_elements_text(coalesce(p_row -> 'channels', '["whatsapp","sms"]')) x),
                           '{}');
    if cardinality(v_channels) = 0 or not v_channels <@ array['whatsapp', 'sms', 'email'] then
        raise exception 'Choose WhatsApp, SMS or both.' using errcode = '22023';
    end if;
    if length(v_body) > (case when 'sms' = any (v_channels) then 1000 else 2000 end) then
        raise exception 'The message is too long (SMS up to 1,000 characters, WhatsApp up to 2,000).' using errcode = '22023';
    end if;
    v_courses := coalesce((select array_agg(c.id) from public.courses c
                           where c.institution_id = inst and c.id::text in (select jsonb_array_elements_text(coalesce(p_row -> 'course_ids', '[]')))), '{}');
    v_shared := case when p_id is not null then old.is_shared else coalesce((p_row ->> 'is_shared')::boolean, admin) end;
    if v_shared and not admin then
        raise exception 'Only an admin can add a shared template.' using errcode = '42501';
    end if;
    if p_id is not null and (p_row ? 'is_shared') and (p_row ->> 'is_shared')::boolean <> old.is_shared then
        if not admin then
            raise exception 'Only an admin can add a shared template.' using errcode = '42501';
        end if;
        v_shared := (p_row ->> 'is_shared')::boolean;
    end if;
    if p_id is null and v_shared and (select count(*) from public.message_templates where institution_id = inst and is_shared) >= 300 then
        raise exception 'At most 300 shared templates.' using errcode = '54000';
    end if;
    if p_id is null and not v_shared
       and (select count(*) from public.message_templates where institution_id = inst and not is_shared and owner_id = me) >= 50 then
        raise exception 'At most 50 of your own templates.' using errcode = '54000';
    end if;
    begin
        if p_id is null then
            insert into public.message_templates (institution_id, name, body, lang, channels, category, course_ids, is_shared, owner_id,
                sort_order, is_active)
            values (inst, v_name, v_body, coalesce(p_row ->> 'lang', 'bn'), v_channels, coalesce(p_row ->> 'category', 'other'), v_courses,
                v_shared, case when v_shared then null else me end, coalesce((p_row ->> 'sort_order')::int, 0),
                coalesce((p_row ->> 'is_active')::boolean, true))
            returning id into v_id;
        else
            update public.message_templates set name = v_name, body = v_body, lang = coalesce(p_row ->> 'lang', lang), channels = v_channels,
                category = coalesce(p_row ->> 'category', category), course_ids = v_courses, is_shared = v_shared,
                owner_id = case when v_shared then null else coalesce(owner_id, me) end,
                sort_order = coalesce((p_row ->> 'sort_order')::int, sort_order),
                is_active = coalesce((p_row ->> 'is_active')::boolean, is_active),
                version = version + 1, updated_at = now()
            where id = p_id
            returning id into v_id;
        end if;
    exception when unique_violation then
        raise exception 'A template with this name already exists.' using errcode = '23505';
    end;
    if v_shared or old.is_shared then
        insert into public.audit_log (institution_id, actor_id, action, object_kind, object_id, before, after)
        values (inst, me, case when p_id is null then 'template.create' else 'template.update' end, 'message_template', v_id,
            case when old.id is not null then private.template_row(old) end,
            (select private.template_row(t) from public.message_templates t where t.id = v_id));
    end if;
    return v_id;
end
$$;

create or replace function public.template_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    me uuid := auth.uid();
    old public.message_templates;
begin
    if inst is null or not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    select * into old from public.message_templates where id = p_id and institution_id = inst;
    if old.id is null or not (old.is_shared or old.owner_id = me) then
        raise exception 'Template not found.' using errcode = 'P0002';
    end if;
    if (old.is_shared and not public.has_permission('settings.manage')) or (not old.is_shared and old.owner_id <> me) then
        raise exception 'You can change only your own templates.' using errcode = '42501';
    end if;
    delete from public.message_templates where id = p_id;
    if old.is_shared then
        insert into public.audit_log (institution_id, actor_id, action, object_kind, object_id, before)
        values (inst, me, 'template.delete', 'message_template', old.id, private.template_row(old));
    end if;
end
$$;

-- "Sent" (§7.4): one call_logs row (outcome message, outgoing), use_count + 1. p_at is the real open
-- time from a queued op, clamped to the last 7 days (D122).
create or replace function public.log_template_sent(p_lead_id uuid, p_template_id uuid, p_channel text,
    p_edited boolean default false, p_at timestamptz default null)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.call_lead(p_lead_id);
    t public.message_templates;
    v_id uuid;
begin
    if p_channel not in ('whatsapp', 'sms') then
        raise exception 'Unknown channel.' using errcode = '22023';
    end if;
    select * into t from public.message_templates where id = p_template_id and institution_id = l.institution_id
        and (is_shared or owner_id = auth.uid());
    if t.id is null then
        raise exception 'Template not found.' using errcode = 'P0002';
    end if;
    insert into public.call_logs (institution_id, lead_id, user_id, called_at, outcome, notes, direction, source, channel, media, template_id)
    values (l.institution_id, l.id, auth.uid(), least(greatest(coalesce(p_at, now()), now() - interval '7 days'), now()),
        'message', 'Template: ' || t.name || case when coalesce(p_edited, false) then ' (edited)' else '' end,
        'outgoing', 'app', p_channel, 'message', t.id)
    returning id into v_id;
    update public.message_templates set use_count = use_count + 1, last_used_at = now() where id = t.id;
    return v_id;
end
$$;

-- ---------------------------------------------------------------------------
-- Share leads on WhatsApp (§2.20)
-- ---------------------------------------------------------------------------

create or replace function private.share_check(p_ids uuid[])
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if not public.has_permission('leads.share') then
        raise exception 'Sharing leads is turned off for your role.' using errcode = '42501';
    end if;
    if cardinality(coalesce(p_ids, '{}')) > 50 then
        raise exception 'Share at most 50 leads at a time.' using errcode = '54000';
    end if;
    return inst;
end
$$;

-- The share fields of the visible leads, in the order asked (D123).
create or replace function public.lead_share_info(p_ids uuid[])
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.share_check(p_ids);
begin
    return coalesce((select jsonb_agg(jsonb_build_object(
            'id', l.id, 'name', l.name,
            'phones', (select coalesce(jsonb_agg(distinct p), '[]') from unnest(array[l.phone, l.alt_phone] || l.extra_phones) p where p is not null),
            'whatsapp', nullif(l.whatsapp_number, l.phone),
            'whatsapp_username', l.whatsapp_username,
            'course', (select c.name from public.courses c where c.id = coalesce(l.pipeline_course_id, l.course_ids[1])),
            'stage', (select s.name from public.pipeline_stages s where s.id = l.stage_id),
            'stage_bn', (select coalesce(s.name_bn, s.name) from public.pipeline_stages s where s.id = l.stage_id),
            'source', (select s.name from public.lead_sources s where s.id = l.source_id),
            'area', l.area,
            'guardian', nullif(concat_ws(' · ', l.guardian_name, l.guardian_relation, l.guardian_phone), ''),
            'next_call_at', l.next_follow_up_at,
            'last_note', left(btrim(regexp_replace(l.notes, '\s+', ' ', 'g')), 200),
            'assigned_to', private.person_name(l.assigned_to))
            order by array_position(p_ids, l.id))
        from public.leads l
        where l.institution_id = inst and l.id = any (p_ids) and l.deleted_at is null and l.merged_into is null
          and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)), '[]');
end
$$;

-- Team members with a WhatsApp number on their profile ("💬 Send to X").
create or replace function public.share_people()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    return coalesce((select jsonb_agg(jsonb_build_object('user_id', m.user_id,
            'name', coalesce(nullif(btrim(p.full_name), ''), 'Member'), 'whatsapp', p.whatsapp_number) order by p.full_name)
        from public.memberships m join public.profiles p on p.id = m.user_id
        where m.institution_id = inst and m.status = 'active' and p.whatsapp_number is not null and m.user_id <> auth.uid()), '[]');
end
$$;

-- One shared_whatsapp timeline line per visible lead (§20.2). Returns how many were written.
create or replace function public.log_lead_share(p_ids uuid[], p_to_user uuid default null, p_fields text[] default '{}')
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.share_check(p_ids);
    n integer;
    total integer := cardinality(coalesce(p_ids, '{}'));
begin
    if not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    select inst, l.id, auth.uid(), 'shared_whatsapp', jsonb_build_object(
        'to_user', p_to_user, 'to_name', private.person_name(p_to_user), 'fields', to_jsonb(coalesce(p_fields, '{}')), 'count', total)
    from public.leads l
    where l.institution_id = inst and l.id = any (p_ids) and l.deleted_at is null and l.merged_into is null
      and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at);
    get diagnostics n = row_count;
    return n;
end
$$;

revoke execute on function private.roles_share_default(), private.seed_templates(uuid), private.seed_templates_trigger(),
    private.can_use_templates(uuid, uuid), private.template_row(public.message_templates), private.share_check(uuid[])
    from public, anon, authenticated;
revoke execute on function public.templates_list(text, uuid), public.template_context(uuid), public.template_save(uuid, jsonb, integer),
    public.template_delete(uuid), public.log_template_sent(uuid, uuid, text, boolean, timestamptz),
    public.lead_share_info(uuid[]), public.share_people(), public.log_lead_share(uuid[], uuid, text[]) from public, anon;
grant execute on function public.templates_list(text, uuid), public.template_context(uuid), public.template_save(uuid, jsonb, integer),
    public.template_delete(uuid), public.log_template_sent(uuid, uuid, text, boolean, timestamptz),
    public.lead_share_info(uuid[]), public.share_people(), public.log_lead_share(uuid[], uuid, text[]) to authenticated;
