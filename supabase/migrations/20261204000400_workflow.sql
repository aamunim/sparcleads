-- 3-E: the confirmation steps after Mark admitted (§3.6) as a small generic rules module with
-- presets (§3.8: National University as one preset), the "ready" notice (§3.12), placement
-- changes and the per-course admission fee (§3.6 4.3–4.5). Steps end at "Admission confirmed"
-- (Product boundary). Decisions D140–D142.

-- ---------------------------------------------------------------------------
-- Settings → Admission steps (§3.8 6.3–6.5)
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('workflow',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"},
        "preset": {"type": "string", "maxLength": 40},
        "officer": {"type": "object"},
        "default_admission_fee": {"type": "number", "minimum": 0},
        "external_ids": {"type": "array", "maxItems": 5, "items": {"type": "object", "additionalProperties": false,
            "required": ["key", "label"], "properties": {
                "key": {"type": "string", "pattern": "^[a-z][a-z0-9_]{1,39}$"},
                "label": {"type": "string", "minLength": 1, "maxLength": 40},
                "label_bn": {"type": "string", "maxLength": 40},
                "unique": {"type": "boolean"},
                "card": {"type": "string", "maxLength": 40}}}},
        "steps": {"type": "array", "maxItems": 6, "items": {"type": "object", "additionalProperties": false,
            "required": ["key", "label"], "properties": {
                "key": {"type": "string", "pattern": "^[a-z][a-z0-9_]{1,39}$"},
                "label": {"type": "string", "minLength": 1, "maxLength": 60},
                "label_bn": {"type": "string", "maxLength": 60},
                "icon": {"type": "string", "maxLength": 8},
                "who": {"type": "object"},
                "undo_reason": {"type": "boolean"},
                "notify_when_ready": {"type": "boolean"},
                "requires": {"type": "array", "maxItems": 6, "items": {"type": "object", "required": ["kind"], "properties": {
                    "kind": {"enum": ["previous_step", "external_id", "paid_at_least", "papers_complete", "placement_complete"]},
                    "id": {"type": "string"},
                    "source": {"enum": ["course_admission_fee", "fixed", "final_fee"]},
                    "amount": {"type": "number", "minimum": 0}}}}}}}}}',
     '{"enabled": true, "preset": "generic", "officer": {"mode": "roles", "roles": ["admin"]}, "default_admission_fee": 1000,
       "external_ids": [],
       "steps": [{"key": "confirmed", "label": "Admission confirmed", "label_bn": "ভর্তি নিশ্চিত", "icon": "✅",
                  "undo_reason": true, "notify_when_ready": true,
                  "requires": [{"kind": "paid_at_least", "source": "course_admission_fee"}]}]}',
     'The steps after Mark admitted up to Admission confirmed (§3.6, §3.8).', 'settings.manage');

-- The built-in presets (§3.8 6.4): what "Use this preset" writes into the setting.
create or replace function public.workflow_presets()
returns jsonb
language sql
immutable
set search_path = ''
as $$
    select '[
      {"key": "generic", "name": "One step: Admission confirmed", "name_bn": "এক ধাপ: ভর্তি নিশ্চিত",
       "external_ids": [],
       "steps": [{"key": "confirmed", "label": "Admission confirmed", "label_bn": "ভর্তি নিশ্চিত", "icon": "✅",
                  "undo_reason": true, "notify_when_ready": true,
                  "requires": [{"kind": "paid_at_least", "source": "course_admission_fee"}]}]},
      {"key": "nu", "name": "National University (BD)", "name_bn": "জাতীয় বিশ্ববিদ্যালয় (বাংলাদেশ)",
       "external_ids": [{"key": "nu_admission_id", "label": "NU Admission ID", "label_bn": "এনইউ ভর্তি আইডি",
                         "unique": true, "card": "NU {value}"}],
       "steps": [{"key": "submitted", "label": "Submitted Online", "label_bn": "অনলাইনে জমা", "icon": "📤",
                  "undo_reason": true, "notify_when_ready": false,
                  "requires": [{"kind": "external_id", "id": "nu_admission_id"}]},
                 {"key": "received", "label": "Received by the institution", "label_bn": "প্রতিষ্ঠানে গৃহীত", "icon": "🏛",
                  "undo_reason": true, "notify_when_ready": true,
                  "requires": [{"kind": "previous_step"}, {"kind": "paid_at_least", "source": "course_admission_fee"}]}]},
      {"key": "two_approvals", "name": "Two approvals", "name_bn": "দুই ধাপের অনুমোদন",
       "external_ids": [{"key": "nu_admission_id", "label": "NU Admission ID", "label_bn": "এনইউ ভর্তি আইডি",
                         "unique": true, "card": "NU {value}"}],
       "steps": [{"key": "admission_approval", "label": "Admission approval", "label_bn": "ভর্তি অনুমোদন", "icon": "✅",
                  "undo_reason": true, "notify_when_ready": true,
                  "requires": [{"kind": "paid_at_least", "source": "fixed", "amount": 1000}, {"kind": "placement_complete"}]},
                 {"key": "registration_approval", "label": "Registration approval", "label_bn": "রেজিস্ট্রেশন অনুমোদন",
                  "icon": "🏛", "undo_reason": true, "notify_when_ready": true,
                  "requires": [{"kind": "previous_step"}, {"kind": "paid_at_least", "source": "fixed", "amount": 6000}]}]},
      {"key": "papers_and_fee", "name": "Papers and full fee", "name_bn": "কাগজ ও পুরো ফি",
       "external_ids": [],
       "steps": [{"key": "confirmed", "label": "Admission confirmed", "label_bn": "ভর্তি নিশ্চিত", "icon": "✅",
                  "undo_reason": true, "notify_when_ready": true,
                  "requires": [{"kind": "papers_complete"}, {"kind": "paid_at_least", "source": "final_fee"}]}]}
    ]'::jsonb
$$;

-- ---------------------------------------------------------------------------
-- Data
-- ---------------------------------------------------------------------------

-- §3.6 4.3: the per-course admission fee (null = the default in the setting).
alter table public.courses add column admission_fee numeric(12, 2) check (admission_fee >= 0);

create table public.lead_external_ids (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    key text not null check (key ~ '^[a-z][a-z0-9_]{1,39}$'),
    value text not null check (length(btrim(value)) between 1 and 60),
    updated_by uuid references auth.users (id) on delete set null,
    updated_at timestamptz not null default now()
);
create unique index lead_external_ids_lead_key on public.lead_external_ids (institution_id, lead_id, key);
create index lead_external_ids_value_idx on public.lead_external_ids (institution_id, key, lower(btrim(value)));

create table public.lead_workflow_steps (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    step_key text not null check (step_key ~ '^[a-z][a-z0-9_]{1,39}$'),
    done_at timestamptz not null default now(),
    done_by uuid references auth.users (id) on delete set null,
    note text check (length(note) <= 500)
);
create unique index lead_workflow_steps_key on public.lead_workflow_steps (institution_id, lead_id, step_key);

-- On the lead, for lists, chips and the Home card: the next step to do, whether it is ready, and
-- when every step was done ("Admission confirmed").
alter table public.leads
    add column wf_next text,
    add column wf_next_ready boolean not null default false,
    add column wf_confirmed_at timestamptz;
create index leads_wf_idx on public.leads (institution_id, wf_next, wf_next_ready) where admitted_at is not null;

alter table public.lead_external_ids enable row level security;
create policy lead_external_ids_select on public.lead_external_ids for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)));
alter table public.lead_workflow_steps enable row level security;
create policy lead_workflow_steps_select on public.lead_workflow_steps for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member())
           and exists (select 1 from public.leads l where l.id = lead_id
                       and public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)));
revoke all on public.lead_external_ids, public.lead_workflow_steps from anon, authenticated;
grant select on public.lead_external_ids, public.lead_workflow_steps to authenticated;

-- ---------------------------------------------------------------------------
-- Rules
-- ---------------------------------------------------------------------------

create or replace function private.wf_cfg(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(private.setting(p_institution_id, 'workflow'), '{}')
$$;

create or replace function private.wf_steps(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select case when coalesce((c ->> 'enabled')::boolean, true) then coalesce(c -> 'steps', '[]') else '[]' end
    from (select private.wf_cfg(p_institution_id) as c) x
$$;

-- The Admission Officer (§3.6 4.2): admins always, others by the officer who-rule (or a step's own).
create or replace function private.wf_actor(p_institution_id uuid, p_user uuid, p_step jsonb default null)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select private.fee_admin(p_institution_id, p_user)
        or private.who_rule_allows(p_institution_id, p_user,
               coalesce(p_step -> 'who', private.wf_cfg(p_institution_id) -> 'officer', '{"mode": "roles", "roles": ["admin"]}'))
$$;

create or replace function public.can_officer()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.current_institution_id() is not null and public.can_write()
       and private.wf_actor(public.current_institution_id(), auth.uid())
$$;

-- What a lead must have paid for "paid_at_least".
create or replace function private.wf_paid_need(l public.leads, r jsonb)
returns numeric
language sql
stable
security definer
set search_path = ''
as $$
    select case coalesce(r ->> 'source', 'course_admission_fee')
        when 'fixed' then coalesce((r ->> 'amount')::numeric, 0)
        when 'final_fee' then coalesce(l.fee_final, 0)
        else coalesce((select c.admission_fee from public.courses c where c.id = l.admitted_course_id),
                      (private.wf_cfg(l.institution_id) ->> 'default_admission_fee')::numeric, 0)
    end
$$;

-- Each requirement of a step: met or not, with the words that say what is missing (§3.8 6.3 item 2).
create or replace function private.wf_check(p_lead uuid, p_step jsonb, p_steps jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    l public.leads;
    r jsonb;
    out jsonb := '[]';
    v_need numeric;
    v_n integer;
    v_label text;
    prev jsonb;
begin
    select * into l from public.leads where id = p_lead;
    for r in select * from jsonb_array_elements(coalesce(p_step -> 'requires', '[]')) loop
        case r ->> 'kind'
        when 'previous_step' then
            for prev in select s from jsonb_array_elements(p_steps) with ordinality e(s, i)
                        where i < (select i2 from jsonb_array_elements(p_steps) with ordinality e2(s2, i2)
                                   where s2 ->> 'key' = p_step ->> 'key')
            loop
                if not exists (select 1 from public.lead_workflow_steps w where w.lead_id = l.id and w.step_key = prev ->> 'key') then
                    out := out || jsonb_build_object('kind', 'previous_step', 'ok', false, 'step', prev ->> 'key',
                        'en', '"' || (prev ->> 'label') || '" first.', 'bn', '"' || coalesce(prev ->> 'label_bn', prev ->> 'label') || '" আগে।');
                end if;
            end loop;
        when 'external_id' then
            select coalesce(e ->> 'label', r ->> 'id') into v_label
            from jsonb_array_elements(coalesce(private.wf_cfg(l.institution_id) -> 'external_ids', '[]')) e
            where e ->> 'key' = r ->> 'id';
            if not exists (select 1 from public.lead_external_ids x where x.lead_id = l.id and x.key = r ->> 'id') then
                out := out || jsonb_build_object('kind', 'external_id', 'ok', false, 'id', r ->> 'id',
                    'en', 'The ' || coalesce(v_label, r ->> 'id') || ' is needed.', 'bn', coalesce(v_label, r ->> 'id') || ' লাগবে।');
            end if;
        when 'paid_at_least' then
            v_need := private.wf_paid_need(l, r);
            if coalesce(l.fee_paid, 0) < v_need then
                out := out || jsonb_build_object('kind', 'paid_at_least', 'ok', false, 'need', v_need, 'paid', coalesce(l.fee_paid, 0),
                    'en', 'The admission fee is ৳' || v_need || ' (paid ৳' || coalesce(l.fee_paid, 0) || '): ৳'
                          || (v_need - coalesce(l.fee_paid, 0)) || ' more is needed.',
                    'bn', 'ভর্তি ফি ৳' || v_need || ' (দেওয়া ৳' || coalesce(l.fee_paid, 0) || '): আরও ৳'
                          || (v_need - coalesce(l.fee_paid, 0)) || ' লাগবে।');
            end if;
        when 'papers_complete' then
            v_n := private.papers_missing(l.id, l.admitted_course_id);
            if v_n > 0 then
                out := out || jsonb_build_object('kind', 'papers_complete', 'ok', false, 'missing', v_n,
                    'en', v_n || ' required papers are missing.', 'bn', v_n || 'টি দরকারি কাগজ বাকি।');
            end if;
        when 'placement_complete' then
            if l.admitted_batch_id is null
               or l.admitted_section_id is null and exists (select 1 from public.batch_sections x
                                                           where x.batch_id = l.admitted_batch_id and x.is_active) then
                out := out || jsonb_build_object('kind', 'placement_complete', 'ok', false,
                    'en', 'Choose the batch and section first.', 'bn', 'আগে ব্যাচ ও সেকশন বেছে নিন।');
            end if;
        else
            null;
        end case;
    end loop;
    return out;
end
$$;

-- Keep wf_next / wf_next_ready / wf_confirmed_at, and tell the officers once when a step becomes ready (§3.12).
create or replace function private.refresh_workflow(p_lead uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads;
    steps jsonb;
    s jsonb;
    v_next jsonb;
    v_ready boolean := false;
    v_confirmed timestamptz;
    v_undos integer;
    who uuid;
    was text := coalesce(current_setting('app.lead_system_write', true), 'off');
begin
    select * into l from public.leads where id = p_lead;
    if l.id is null then
        return;
    end if;
    steps := private.wf_steps(l.institution_id);
    if l.admitted_at is not null and jsonb_array_length(steps) > 0 then
        for s in select x from jsonb_array_elements(steps) x loop
            if not exists (select 1 from public.lead_workflow_steps w where w.lead_id = l.id and w.step_key = s ->> 'key') then
                v_next := s;
                exit;
            end if;
        end loop;
        if v_next is null then
            select max(w.done_at) into v_confirmed from public.lead_workflow_steps w where w.lead_id = l.id;
        else
            v_ready := jsonb_array_length(private.wf_check(l.id, v_next, steps)) = 0;
        end if;
    end if;
    if (l.wf_next, l.wf_next_ready, l.wf_confirmed_at) is distinct from (v_next ->> 'key', v_ready, v_confirmed) then
        perform set_config('app.lead_system_write', 'on', true);
        update public.leads set wf_next = v_next ->> 'key', wf_next_ready = v_ready, wf_confirmed_at = v_confirmed where id = l.id;
        perform set_config('app.lead_system_write', case when was = 'on' then 'on' else 'off' end, true);
    end if;
    -- "Ready" notice once per (lead, step, undo round)
    if v_ready and not (l.wf_next_ready and l.wf_next is not distinct from v_next ->> 'key')
       and coalesce((v_next ->> 'notify_when_ready')::boolean, false) then
        select count(*) into v_undos from public.lead_activity a
        where a.lead_id = l.id and a.action = 'workflow_undone' and a.details ->> 'step' = v_next ->> 'key';
        for who in
            select m.user_id from public.memberships m
            where m.institution_id = l.institution_id and m.status = 'active'
              and private.wf_actor(l.institution_id, m.user_id, v_next)
              and m.user_id is distinct from auth.uid()
        loop
            perform private.notify_i18n(l.institution_id, who, 'admission_to_check',
                jsonb_build_object(
                    'en', jsonb_build_object('title', coalesce(v_next ->> 'icon', '✅') || ' Ready: ' || l.name,
                        'body', 'Everything is in for "' || (v_next ->> 'label') || '". Mark it when done.'),
                    'bn', jsonb_build_object('title', coalesce(v_next ->> 'icon', '✅') || ' প্রস্তুত: ' || l.name,
                        'body', '"' || coalesce(v_next ->> 'label_bn', v_next ->> 'label') || '"-এর সব শর্ত পূরণ হয়েছে। হয়ে গেলে চিহ্ন দিন।')),
                jsonb_build_object('lead_id', l.id), 'wf-ready:' || l.id || ':' || (v_next ->> 'key') || ':' || v_undos, false);
        end loop;
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- The steps card (§3.6 4.4)
-- ---------------------------------------------------------------------------

create or replace function public.workflow_card(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    steps jsonb;
    cfg jsonb;
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    cfg := private.wf_cfg(inst);
    steps := private.wf_steps(inst);
    return jsonb_build_object(
        'enabled', jsonb_array_length(steps) > 0,
        'admitted', l.admitted_at is not null,
        'confirmed_at', l.wf_confirmed_at,
        'can_act', public.can_officer(),
        'external_ids', coalesce((
            select jsonb_agg(jsonb_build_object('key', e ->> 'key', 'label', e ->> 'label', 'label_bn', e ->> 'label_bn',
                    'value', (select x.value from public.lead_external_ids x where x.lead_id = l.id and x.key = e ->> 'key')))
            from jsonb_array_elements(coalesce(cfg -> 'external_ids', '[]')) e), '[]'),
        'steps', coalesce((
            select jsonb_agg(jsonb_build_object('key', s ->> 'key', 'label', s ->> 'label', 'label_bn', s ->> 'label_bn',
                    'icon', s ->> 'icon', 'undo_reason', coalesce((s ->> 'undo_reason')::boolean, true),
                    'needs_ids', coalesce((select jsonb_agg(r ->> 'id') from jsonb_array_elements(coalesce(s -> 'requires', '[]')) r
                                           where r ->> 'kind' = 'external_id'), '[]'),
                    'done_at', w.done_at, 'done_by', p.full_name, 'note', w.note,
                    'missing', case when w.id is null then private.wf_check(l.id, s, steps) else '[]' end,
                    'can_act', private.wf_actor(inst, auth.uid(), s) and public.can_write())
                order by i)
            from jsonb_array_elements(steps) with ordinality e(s, i)
            left join public.lead_workflow_steps w on w.lead_id = l.id and w.step_key = s ->> 'key'
            left join public.profiles p on p.id = w.done_by), '[]'));
end
$$;

-- Set or clear an external ID (§3.6 4.5 set_nu_admission_id): officers; unique when the type says so.
create or replace function private.wf_set_id(l public.leads, p_key text, p_value text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    def jsonb;
    v_value text := nullif(left(btrim(coalesce(p_value, '')), 60), '');
    v_old text;
    other text;
    s jsonb;
begin
    select e into def from jsonb_array_elements(coalesce(private.wf_cfg(l.institution_id) -> 'external_ids', '[]')) e
    where e ->> 'key' = p_key;
    if def is null then
        raise exception 'Unknown ID.' using errcode = '22023';
    end if;
    select value into v_old from public.lead_external_ids where lead_id = l.id and key = p_key;
    if v_value is not distinct from v_old then
        return;
    end if;
    if v_value is null then
        -- not while a done step depends on it
        for s in select x from jsonb_array_elements(private.wf_steps(l.institution_id)) x loop
            if exists (select 1 from jsonb_array_elements(coalesce(s -> 'requires', '[]')) r
                       where r ->> 'kind' = 'external_id' and r ->> 'id' = p_key)
               and exists (select 1 from public.lead_workflow_steps w where w.lead_id = l.id and w.step_key = s ->> 'key') then
                raise exception 'Undo "%" first.', s ->> 'label' using errcode = '55000';
            end if;
        end loop;
        delete from public.lead_external_ids where lead_id = l.id and key = p_key;
    else
        if coalesce((def ->> 'unique')::boolean, true) then
            select x.name into other from public.lead_external_ids e
            join public.leads x on x.id = e.lead_id and x.deleted_at is null and x.merged_into is null
            where e.institution_id = l.institution_id and e.key = p_key and lower(btrim(e.value)) = lower(v_value) and e.lead_id <> l.id
            limit 1;
            if other is not null then
                raise exception 'This % is already given to %.', def ->> 'label', other using errcode = '23505';
            end if;
        end if;
        insert into public.lead_external_ids (institution_id, lead_id, key, value, updated_by)
        values (l.institution_id, l.id, p_key, v_value, auth.uid())
        on conflict (institution_id, lead_id, key) do update set value = excluded.value, updated_by = excluded.updated_by,
            updated_at = now();
    end if;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (l.institution_id, l.id, auth.uid(), 'external_id_set', jsonb_build_object('key', p_key, 'label', def ->> 'label',
        'from', v_old, 'to', v_value));
end
$$;

create or replace function public.set_external_id(p_lead_id uuid, p_key text, p_value text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads;
begin
    if not public.can_officer() then
        raise exception 'The Admission Officer does these steps.' using errcode = '42501';
    end if;
    l := private.fee_lead(p_lead_id);
    if l.admitted_at is null then
        raise exception 'Only an admitted student has these steps.' using errcode = '55000';
    end if;
    perform private.wf_set_id(l, p_key, p_value);
    perform private.refresh_workflow(l.id);
end
$$;

-- Do a step; p_ids sets external IDs in the same go (e.g. Submitted Online with the NU Admission ID).
create or replace function public.workflow_do(p_lead_id uuid, p_step text, p_note text default null, p_ids jsonb default '{}')
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    steps jsonb := private.wf_steps(inst);
    s jsonb;
    k text;
    miss jsonb;
    v_note text := nullif(left(btrim(coalesce(p_note, '')), 500), '');
    by_name text := coalesce((select full_name from public.profiles where id = auth.uid()), '—');
    who uuid;
begin
    select x into s from jsonb_array_elements(steps) x where x ->> 'key' = p_step;
    if s is null then
        raise exception 'Unknown step.' using errcode = '22023';
    end if;
    if not public.can_write() or not private.wf_actor(inst, auth.uid(), s) then
        raise exception 'The Admission Officer does these steps.' using errcode = '42501';
    end if;
    l := private.fee_lead(p_lead_id);
    if l.admitted_at is null or private.stage_kind(l.stage_id) <> 'won' then
        raise exception 'Only an admitted student has these steps.' using errcode = '55000';
    end if;
    if exists (select 1 from public.lead_workflow_steps w where w.lead_id = l.id and w.step_key = p_step) then
        -- doing it again only changes the IDs given
        for k in select jsonb_object_keys(coalesce(p_ids, '{}')) loop
            perform private.wf_set_id(l, k, p_ids ->> k);
        end loop;
        perform private.refresh_workflow(l.id);
        return jsonb_build_object('done', true, 'again', true);
    end if;
    for k in select jsonb_object_keys(coalesce(p_ids, '{}')) loop
        perform private.wf_set_id(l, k, p_ids ->> k);
    end loop;
    select * into l from public.leads where id = l.id;
    miss := private.wf_check(l.id, s, steps);
    if jsonb_array_length(miss) > 0 then
        raise exception '%', miss -> 0 ->> 'en' using errcode = '55000';
    end if;
    insert into public.lead_workflow_steps (institution_id, lead_id, step_key, done_by, note)
    values (inst, l.id, p_step, auth.uid(), v_note);
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'workflow_done', jsonb_build_object('step', p_step, 'label', s ->> 'label', 'note', v_note,
        'paid', l.fee_paid));
    perform private.refresh_workflow(l.id);
    -- the admitter and the assigned person hear about it (not oneself)
    for who in
        select distinct u from unnest(array[l.admitted_by, l.assigned_to]) u where u is not null and u <> auth.uid()
    loop
        perform private.notify_i18n(inst, who, 'admission_steps',
            jsonb_build_object(
                'en', jsonb_build_object('title', coalesce(s ->> 'icon', '✅') || ' ' || (s ->> 'label') || ': ' || l.name, 'body', 'by ' || by_name),
                'bn', jsonb_build_object('title', coalesce(s ->> 'icon', '✅') || ' ' || coalesce(s ->> 'label_bn', s ->> 'label') || ': ' || l.name,
                                         'body', by_name)),
            jsonb_build_object('lead_id', l.id), 'wf-done:' || l.id || ':' || p_step || ':' || extract(epoch from now())::bigint, false);
    end loop;
    return jsonb_build_object('done', true, 'confirmed', (select wf_confirmed_at is not null from public.leads where id = l.id));
end
$$;

-- Undo the last done step (§3.8 6.3 item 4: reverse order only).
create or replace function public.workflow_undo(p_lead_id uuid, p_step text, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    steps jsonb := private.wf_steps(inst);
    s jsonb;
    v_reason text := nullif(left(btrim(coalesce(p_reason, '')), 300), '');
    later text;
    who uuid;
begin
    select x into s from jsonb_array_elements(steps) x where x ->> 'key' = p_step;
    if s is null then
        raise exception 'Unknown step.' using errcode = '22023';
    end if;
    if not public.can_write() or not private.wf_actor(inst, auth.uid(), s) then
        raise exception 'The Admission Officer does these steps.' using errcode = '42501';
    end if;
    l := private.fee_lead(p_lead_id);
    if not exists (select 1 from public.lead_workflow_steps w where w.lead_id = l.id and w.step_key = p_step) then
        raise exception 'This step is not done.' using errcode = '55000';
    end if;
    select x ->> 'label' into later from jsonb_array_elements(steps) with ordinality e(x, i)
    where i > (select i2 from jsonb_array_elements(steps) with ordinality e2(x2, i2) where x2 ->> 'key' = p_step)
      and exists (select 1 from public.lead_workflow_steps w where w.lead_id = l.id and w.step_key = x ->> 'key')
    limit 1;
    if later is not null then
        raise exception 'Undo "%" first.', later using errcode = '55000';
    end if;
    if v_reason is null and coalesce((s ->> 'undo_reason')::boolean, true) then
        raise exception 'Please write why.' using errcode = '22023';
    end if;
    delete from public.lead_workflow_steps where lead_id = l.id and step_key = p_step;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'workflow_undone', jsonb_build_object('step', p_step, 'label', s ->> 'label', 'reason', v_reason));
    perform private.refresh_workflow(l.id);
    for who in
        select distinct u from unnest(array[l.admitted_by, l.assigned_to]) u where u is not null and u <> auth.uid()
    loop
        perform private.notify_i18n(inst, who, 'admission_steps',
            jsonb_build_object(
                'en', jsonb_build_object('title', '↩ ' || (s ->> 'label') || ' undone: ' || l.name, 'body', coalesce(v_reason, '')),
                'bn', jsonb_build_object('title', '↩ ' || coalesce(s ->> 'label_bn', s ->> 'label') || ' বাতিল: ' || l.name,
                                         'body', coalesce(v_reason, ''))),
            jsonb_build_object('lead_id', l.id), 'wf-undo:' || l.id || ':' || p_step || ':' || extract(epoch from now())::bigint, true);
    end loop;
end
$$;

-- §3.6 4.5 bulk_mark_received, for any step: dry run counts, then marks only the ready ones.
create or replace function public.workflow_bulk(p_ids uuid[], p_step text, p_dry boolean default true)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    steps jsonb := private.wf_steps(inst);
    s jsonb;
    l public.leads;
    miss jsonb;
    ready uuid[] := '{}';
    n_already integer := 0;
    n_skipped integer := 0;
    reasons jsonb := '{}';
    k text;
    v_id uuid;
begin
    select x into s from jsonb_array_elements(steps) x where x ->> 'key' = p_step;
    if s is null then
        raise exception 'Unknown step.' using errcode = '22023';
    end if;
    if not public.can_write() or not private.wf_actor(inst, auth.uid(), s) then
        raise exception 'The Admission Officer does these steps.' using errcode = '42501';
    end if;
    if cardinality(coalesce(p_ids, '{}')) > 500 then
        raise exception 'At most 500 at a time.' using errcode = '22023';
    end if;
    foreach v_id in array coalesce(p_ids, '{}') loop
        select * into l from public.leads where id = v_id and institution_id = inst;
        if l.id is null or l.deleted_at is not null or l.merged_into is not null or l.admitted_at is null
           or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
            n_skipped := n_skipped + 1;
        elsif exists (select 1 from public.lead_workflow_steps w where w.lead_id = l.id and w.step_key = p_step) then
            n_already := n_already + 1;
        else
            miss := private.wf_check(l.id, s, steps);
            if jsonb_array_length(miss) = 0 then
                ready := ready || l.id;
            else
                k := miss -> 0 ->> 'kind';
                reasons := reasons || jsonb_build_object(k, coalesce((reasons ->> k)::int, 0) + 1);
            end if;
        end if;
    end loop;
    if not p_dry then
        foreach v_id in array ready loop
            perform public.workflow_do(v_id, p_step, null, '{}');
        end loop;
    end if;
    return jsonb_build_object('ready', cardinality(ready), 'already', n_already, 'skipped', n_skipped, 'blocked', reasons,
        'applied', not p_dry);
end
$$;

-- ---------------------------------------------------------------------------
-- Placement and the admission fee (§3.6 4.3, 4.5)
-- ---------------------------------------------------------------------------

create or replace function public.set_admission_placement(p_lead_id uuid, p_course_id uuid, p_batch_id uuid, p_section_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    c public.courses;
    b public.batches;
    s public.batch_sections;
    cfg jsonb := coalesce(private.setting(inst, 'admission'), '{}');
    taken integer;
    v_from text;
    v_to text;
begin
    if not public.can_officer() then
        raise exception 'The Admission Officer does these steps.' using errcode = '42501';
    end if;
    l := private.fee_lead(p_lead_id);
    if l.admitted_at is null or private.stage_kind(l.stage_id) <> 'won' then
        raise exception 'Only an admitted student can be moved.' using errcode = '55000';
    end if;
    select * into c from public.courses where id = p_course_id and institution_id = inst and is_active;
    if c.id is null then
        raise exception 'Please choose a course.' using errcode = '22023';
    end if;
    select * into b from public.batches where id = p_batch_id and institution_id = inst and course_id = c.id and is_active;
    if b.id is null then
        raise exception 'This course has no open batch. Please choose a batch.' using errcode = '22023';
    end if;
    if p_section_id is not null then
        select * into s from public.batch_sections where id = p_section_id and batch_id = b.id and is_active;
        if s.id is null then
            raise exception 'This section is not part of the batch.' using errcode = '22023';
        end if;
    elsif exists (select 1 from public.batch_sections x where x.batch_id = b.id and x.is_active) then
        raise exception 'Please choose a section.' using errcode = '22023';
    end if;
    if b.id is distinct from l.admitted_batch_id then
        perform pg_advisory_xact_lock(hashtextextended('batch-seat:' || b.id::text, 0));
        taken := private.batch_taken(b.id);
        if b.seat_capacity is not null and taken >= b.seat_capacity
           and not coalesce((cfg ->> 'allow_overbooking')::boolean, false) then
            raise exception '% is full (% of % seats).', b.name, taken, b.seat_capacity using errcode = '55000';
        end if;
    end if;
    select concat_ws(' · ', oc.name, ob.name, os.name) into v_from
    from (select 1) one
    left join public.courses oc on oc.id = l.admitted_course_id
    left join public.batches ob on ob.id = l.admitted_batch_id
    left join public.batch_sections os on os.id = l.admitted_section_id;
    v_to := concat_ws(' · ', c.name, b.name, s.name);
    perform set_config('app.pipeline_action', 'on', true);
    update public.leads set admitted_course_id = c.id, admitted_batch_id = b.id, admitted_section_id = s.id,
        course_ids = case when c.id = any (course_ids) then course_ids else course_ids || c.id end
    where id = l.id;
    perform set_config('app.pipeline_action', 'off', true);
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (inst, l.id, auth.uid(), 'placement_changed', jsonb_build_object('from', v_from, 'to', v_to,
        'course_changed', c.id is distinct from l.admitted_course_id));
    perform private.refresh_workflow(l.id);
    return jsonb_build_object('place', v_to);
end
$$;

create or replace function public.set_course_admission_fee(p_course_id uuid, p_amount numeric)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_lead uuid;
begin
    if not (public.can_officer() or public.can_write() and public.has_permission('settings.manage')) then
        raise exception 'You can''t change the admission fee.' using errcode = '42501';
    end if;
    if p_amount is not null and p_amount < 0 then
        raise exception 'The fee cannot be negative.' using errcode = '22023';
    end if;
    update public.courses set admission_fee = p_amount where id = p_course_id and institution_id = inst;
    if not found then
        raise exception 'Course not found.' using errcode = 'P0002';
    end if;
    perform private.config_version(inst, 'lookups', 'courses:' || p_course_id, null, null);
    for v_lead in
        select id from public.leads where institution_id = inst and admitted_course_id = p_course_id and admitted_at is not null
          and wf_confirmed_at is null
    loop
        perform private.refresh_workflow(v_lead);
    end loop;
end
$$;

-- Apply a preset: steps and external IDs come from it; who and the default fee stay.
create or replace function public.workflow_use_preset(p_key text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    pr jsonb;
    cur jsonb;
    ver integer;
begin
    if inst is null or not public.can_write() or not public.has_permission('settings.manage') then
        raise exception 'You don''t have permission to change settings.' using errcode = '42501';
    end if;
    select x into pr from jsonb_array_elements(public.workflow_presets()) x where x ->> 'key' = p_key;
    if pr is null then
        raise exception 'Unknown preset.' using errcode = '22023';
    end if;
    cur := private.wf_cfg(inst);
    select version into ver from public.app_settings where institution_id = inst and key = 'workflow';
    perform public.set_setting('workflow', cur || jsonb_build_object('preset', p_key, 'steps', pr -> 'steps',
        'external_ids', pr -> 'external_ids'), coalesce(ver, 0));
end
$$;

-- ---------------------------------------------------------------------------
-- Keeping it in step
-- ---------------------------------------------------------------------------

-- A new admission starts the steps afresh; a cancelled one clears them and logs what they were (§3.6 4.5 guard).
create or replace function private.leads_workflow_admission()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    old_steps jsonb;
begin
    if old.admitted_at is distinct from new.admitted_at then
        select jsonb_agg(jsonb_build_object('step', w.step_key, 'done_at', w.done_at)) into old_steps
        from public.lead_workflow_steps w where w.lead_id = new.id;
        if old_steps is not null then
            delete from public.lead_workflow_steps where lead_id = new.id;
            insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
            values (new.institution_id, new.id, auth.uid(), 'admission_approval_cleared', jsonb_build_object('steps', old_steps,
                'ids', (select jsonb_object_agg(x.key, x.value) from public.lead_external_ids x where x.lead_id = new.id)));
        end if;
        if new.admitted_at is null then
            delete from public.lead_external_ids where lead_id = new.id;
        end if;
    end if;
    perform private.refresh_workflow(new.id);
    return null;
end
$$;
create trigger leads_9_workflow_admission after update of admitted_at, admitted_course_id, admitted_batch_id, admitted_section_id
    on public.leads for each row
    when (old.admitted_at is distinct from new.admitted_at or old.admitted_course_id is distinct from new.admitted_course_id
          or old.admitted_batch_id is distinct from new.admitted_batch_id
          or old.admitted_section_id is distinct from new.admitted_section_id)
    execute function private.leads_workflow_admission();

-- §3.12: money in or out can make a step ready.
create or replace function private.leads_workflow_money()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform private.refresh_workflow(new.id);
    return null;
end
$$;
create trigger leads_9_workflow_money after update of fee_paid, fee_final on public.leads
    for each row when (new.admitted_at is not null
                       and (old.fee_paid is distinct from new.fee_paid or old.fee_final is distinct from new.fee_final))
    execute function private.leads_workflow_money();

-- Papers ticked or unticked.
create or replace function private.lead_papers_workflow()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if exists (select 1 from public.leads l where l.id = coalesce(new.lead_id, old.lead_id) and l.admitted_at is not null) then
        perform private.refresh_workflow(coalesce(new.lead_id, old.lead_id));
    end if;
    return null;
end
$$;
create trigger lead_papers_workflow after insert or update or delete on public.lead_papers
    for each row execute function private.lead_papers_workflow();

-- A changed workflow setting re-reads every student still in the steps (batches are small per institution).
create or replace function private.app_settings_workflow()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_lead uuid;
begin
    if new.key = 'workflow' then
        for v_lead in
            select id from public.leads where institution_id = new.institution_id and admitted_at is not null
              and deleted_at is null and merged_into is null and wf_confirmed_at is null
        loop
            perform private.refresh_workflow(v_lead);
        end loop;
    end if;
    return null;
end
$$;
create trigger app_settings_workflow after insert or update of value on public.app_settings
    for each row execute function private.app_settings_workflow();

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.workflow_presets(), public.can_officer(), public.workflow_card(uuid),
    public.set_external_id(uuid, text, text), public.workflow_do(uuid, text, text, jsonb), public.workflow_undo(uuid, text, text),
    public.workflow_bulk(uuid[], text, boolean), public.set_admission_placement(uuid, uuid, uuid, uuid),
    public.set_course_admission_fee(uuid, numeric), public.workflow_use_preset(text)
    from public, anon;
grant execute on function public.workflow_presets(), public.can_officer(), public.workflow_card(uuid),
    public.set_external_id(uuid, text, text), public.workflow_do(uuid, text, text, jsonb), public.workflow_undo(uuid, text, text),
    public.workflow_bulk(uuid[], text, boolean), public.set_admission_placement(uuid, uuid, uuid, uuid),
    public.set_course_admission_fee(uuid, numeric), public.workflow_use_preset(text)
    to authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
