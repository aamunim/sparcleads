-- 1-I3: help centre, guided tours, tips and practice mode (§1.32). Platform-managed help content,
-- institution help notes, feedback, and a practice space per institution: a separate tenant that
-- copies the live configuration and can never send anything. Decisions D53–D56.

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('help',
     '{"type": "object", "additionalProperties": false, "properties": {
        "tours_on": {"type": "boolean"}, "practice_on": {"type": "boolean"},
        "practice_checklist_on": {"type": "boolean"}, "show_tips": {"type": "boolean"}}}',
     '{"tours_on": true, "practice_on": true, "practice_checklist_on": true, "show_tips": true}',
     'Tours, tips and practice mode for this institution (§1.32.10).', 'help.manage');

-- ---------------------------------------------------------------------------
-- Platform help content (§1.32.6)
-- ---------------------------------------------------------------------------

-- lint: platform-table help_articles
create table public.help_articles (
    key text primary key check (key ~ '^[a-z0-9-]{2,60}$'),
    title_en text not null check (length(btrim(title_en)) between 1 and 120),
    title_bn text not null check (length(btrim(title_bn)) between 1 and 120),
    body_en text not null default '' check (length(body_en) <= 20000),
    body_bn text not null default '' check (length(body_bn) <= 20000),
    category text not null check (category in ('getting_started', 'leads', 'calls', 'follow_ups', 'admission', 'fees',
        'reports', 'settings', 'troubleshooting')),
    tags text[] not null default '{}',
    roles text[] not null default '{}',
    module_key text references public.modules (key),
    min_version_code integer not null default 1,
    video_url text check (video_url is null or video_url ~ '^https://'),
    status text not null default 'draft' check (status in ('draft', 'published', 'archived')),
    version integer not null default 1,
    updated_at timestamptz not null default now()
);

-- lint: platform-table help_tips
create table public.help_tips (
    tip_key text primary key check (tip_key ~ '^[a-z0-9_.-]{2,80}$'),
    title_en text not null check (length(title_en) between 1 and 60),
    title_bn text not null check (length(title_bn) between 1 and 60),
    body_en text not null check (length(body_en) between 1 and 600),
    body_bn text not null check (length(body_bn) between 1 and 600),
    article_key text references public.help_articles (key) on delete set null,
    status text not null default 'published' check (status in ('draft', 'published', 'archived')),
    updated_at timestamptz not null default now()
);

-- Steps: [{"anchor", "title_en" (≤40), "title_bn", "body_en" (≤160), "body_bn", "module"?}], 3–8 of them.
-- lint: platform-table help_tours
create table public.help_tours (
    key text primary key check (key ~ '^[a-z0-9_.-]{2,60}$'),
    roles text[] not null default '{}' check (roles <@ array['caller', 'team_lead', 'admin', 'accounts']),
    screen text,
    steps jsonb not null check (jsonb_typeof(steps) = 'array' and jsonb_array_length(steps) between 3 and 8),
    version integer not null default 1,
    status text not null default 'published' check (status in ('draft', 'published', 'archived')),
    updated_at timestamptz not null default now()
);

alter table public.help_articles enable row level security;
alter table public.help_tips enable row level security;
alter table public.help_tours enable row level security;
revoke all on public.help_articles, public.help_tips, public.help_tours from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Institution notes, feedback, practice progress
-- ---------------------------------------------------------------------------

create table public.help_notes (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    title_en text not null check (length(btrim(title_en)) between 1 and 120),
    title_bn text not null check (length(btrim(title_bn)) between 1 and 120),
    body_en text not null default '' check (length(body_en) <= 20000),
    body_bn text not null default '' check (length(body_bn) <= 20000),
    roles text[] not null default '{}',
    status text not null default 'published' check (status in ('draft', 'published', 'archived')),
    updated_by uuid references auth.users (id),
    updated_at timestamptz not null default now()
);

create table public.help_feedback (
    id bigint generated always as identity primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    article_key text not null,
    user_id uuid references auth.users (id) on delete set null,
    helpful boolean not null,
    comment text check (length(comment) <= 200),
    created_at timestamptz not null default now(),
    unique (institution_id, article_key, user_id)
);

-- Practice checklist per person, kept on the live institution (§1.32.7).
create table public.practice_progress (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    task text not null check (task in ('call_new_lead', 'set_next_call', 'move_to_visit', 'mark_not_now')),
    done_at timestamptz not null default now(),
    primary key (institution_id, user_id, task)
);

alter table public.help_notes enable row level security;
alter table public.help_feedback enable row level security;
alter table public.practice_progress enable row level security;
create policy help_notes_select on public.help_notes for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select public.is_active_member()));
-- feedback stays anonymous: nobody in the institution reads it; the platform sees counts
create policy practice_progress_select on public.practice_progress for select to authenticated
    using (institution_id = (select public.current_institution_id())
           and (user_id = (select auth.uid()) or (select public.has_permission('training.view'))));
revoke all on public.help_notes, public.help_feedback, public.practice_progress from anon, authenticated;
grant select on public.help_notes, public.practice_progress to authenticated;

-- ---------------------------------------------------------------------------
-- Help RPCs (§1.32.11)
-- ---------------------------------------------------------------------------

-- Everything the app caches: articles, tips and tours changed since p_since, for this person's role
-- and the institution's modules, plus the institution's notes and the tours already seen.
create or replace function public.help_bundle(p_version_code integer, p_since timestamptz default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    acts text := (select r.acts_as from public.memberships m join public.roles r
                  on r.institution_id = m.institution_id and r.key = m.role_key
                  where m.institution_id = inst and m.user_id = auth.uid());
    role_key text := public.current_role_key();
    help jsonb := private.setting(inst, 'help');
begin
    if not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'settings', help,
        'articles', coalesce((select jsonb_agg(to_jsonb(a) order by a.category, a.key) from public.help_articles a
            where a.status = 'published' and a.min_version_code <= p_version_code
              and (cardinality(a.roles) = 0 or acts = any (a.roles) or role_key = any (a.roles))
              and (a.module_key is null or public.module_on(a.module_key))
              and (p_since is null or a.updated_at > p_since)), '[]'),
        'tips', case when coalesce((help ->> 'show_tips')::boolean, true) then
            coalesce((select jsonb_agg(to_jsonb(t)) from public.help_tips t
                      where t.status = 'published' and (p_since is null or t.updated_at > p_since)), '[]') else '[]' end,
        'tours', case when coalesce((help ->> 'tours_on')::boolean, true) then
            coalesce((select jsonb_agg(jsonb_build_object('key', t.key, 'screen', t.screen, 'version', t.version,
                          -- steps of modules that are off are left out; a tour with none left is not sent
                          'steps', (select jsonb_agg(s) from jsonb_array_elements(t.steps) s
                                    where s ->> 'module' is null or public.module_on(s ->> 'module'))))
                      from public.help_tours t
                      where t.status = 'published' and (cardinality(t.roles) = 0 or acts = any (t.roles))
                        and exists (select 1 from jsonb_array_elements(t.steps) s
                                    where s ->> 'module' is null or public.module_on(s ->> 'module'))), '[]') else '[]' end,
        'notes', coalesce((select jsonb_agg(to_jsonb(n) - 'institution_id' order by n.title_en) from public.help_notes n
            where n.institution_id = inst and n.status = 'published'
              and (cardinality(n.roles) = 0 or role_key = any (n.roles))), '[]'),
        'seen', coalesce((select jsonb_agg(s.key) from public.user_help_state s
            where s.user_id = auth.uid() and s.key like 'tour:%'), '[]'),
        'as_of', now());
end
$$;

-- A tour counts as seen per version; Skip counts as seen (§1.32.3).
create or replace function public.mark_tour_seen(p_key text, p_version integer)
returns void
language sql
security definer
set search_path = ''
as $$
    insert into public.user_help_state (user_id, key) values (auth.uid(), 'tour:' || p_key || ':' || p_version)
    on conflict do nothing
$$;

-- 👍 / 👎 once per person and article (changeable); a 👎 may carry a 200-character comment.
create or replace function public.help_vote(p_article_key text, p_helpful boolean, p_comment text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    insert into public.help_feedback (institution_id, article_key, user_id, helpful, comment)
    values (public.current_institution_id(), p_article_key, auth.uid(), p_helpful,
        case when not p_helpful then left(nullif(btrim(p_comment), ''), 200) end)
    on conflict (institution_id, article_key, user_id) do update
        set helpful = excluded.helpful, comment = excluded.comment, created_at = now();
end
$$;

-- Institution notes ("Our fee rules"), help.manage.
create or replace function public.help_note_save(p_id uuid, p_note jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v_id uuid;
begin
    if not public.can_write() or not public.has_permission('help.manage') then
        raise exception 'You don''t have permission to change help notes.' using errcode = '42501';
    end if;
    if p_id is null then
        insert into public.help_notes (institution_id, title_en, title_bn, body_en, body_bn, roles, status, updated_by)
        values (inst, p_note ->> 'title_en', p_note ->> 'title_bn', coalesce(p_note ->> 'body_en', ''), coalesce(p_note ->> 'body_bn', ''),
            coalesce(array(select jsonb_array_elements_text(p_note -> 'roles')), '{}'), coalesce(p_note ->> 'status', 'published'), auth.uid())
        returning id into v_id;
    else
        update public.help_notes set title_en = p_note ->> 'title_en', title_bn = p_note ->> 'title_bn',
            body_en = coalesce(p_note ->> 'body_en', ''), body_bn = coalesce(p_note ->> 'body_bn', ''),
            roles = coalesce(array(select jsonb_array_elements_text(p_note -> 'roles')), '{}'),
            status = coalesce(p_note ->> 'status', status), updated_by = auth.uid(), updated_at = now()
        where id = p_id and institution_id = inst
        returning id into v_id;
        if v_id is null then
            raise exception 'This note no longer exists.' using errcode = 'P0002';
        end if;
    end if;
    return v_id;
end
$$;

-- The console's help editor (platform.help). Publishing needs both languages.
create or replace function public.platform_help_save(p_kind text, p_row jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.help') then
        raise exception 'Platform access only.' using errcode = '42501';
    end if;
    if p_kind = 'article' then
        insert into public.help_articles as a (key, title_en, title_bn, body_en, body_bn, category, tags, roles, module_key,
            min_version_code, video_url, status)
        select r.key, r.title_en, r.title_bn, coalesce(r.body_en, ''), coalesce(r.body_bn, ''), r.category,
            coalesce(r.tags, '{}'), coalesce(r.roles, '{}'), r.module_key, coalesce(r.min_version_code, 1), r.video_url,
            coalesce(r.status, 'draft')
        from jsonb_populate_record(null::public.help_articles, p_row) r
        on conflict (key) do update set title_en = excluded.title_en, title_bn = excluded.title_bn, body_en = excluded.body_en,
            body_bn = excluded.body_bn, category = excluded.category, tags = excluded.tags, roles = excluded.roles,
            module_key = excluded.module_key, min_version_code = excluded.min_version_code, video_url = excluded.video_url,
            status = excluded.status, version = a.version + 1, updated_at = now();
        if (p_row ->> 'status') = 'published' and (coalesce(p_row ->> 'body_en', '') = '' or coalesce(p_row ->> 'body_bn', '') = '') then
            raise exception 'Write the article in English and Bangla before publishing.' using errcode = '22023';
        end if;
    elsif p_kind = 'tip' then
        insert into public.help_tips as t (tip_key, title_en, title_bn, body_en, body_bn, article_key, status)
        select r.tip_key, r.title_en, r.title_bn, r.body_en, r.body_bn, r.article_key, coalesce(r.status, 'published')
        from jsonb_populate_record(null::public.help_tips, p_row) r
        on conflict (tip_key) do update set title_en = excluded.title_en, title_bn = excluded.title_bn, body_en = excluded.body_en,
            body_bn = excluded.body_bn, article_key = excluded.article_key, status = excluded.status, updated_at = now();
    elsif p_kind = 'tour' then
        if exists (select 1 from jsonb_array_elements(p_row -> 'steps') s
                   where length(coalesce(s ->> 'title_en', '')) not between 1 and 40 or length(coalesce(s ->> 'title_bn', '')) not between 1 and 40
                      or length(coalesce(s ->> 'body_en', '')) not between 1 and 160 or length(coalesce(s ->> 'body_bn', '')) not between 1 and 160
                      or coalesce(s ->> 'anchor', '') = '') then
            raise exception 'Each step needs an anchor, a title (≤40) and a text (≤160) in both languages.' using errcode = '22023';
        end if;
        -- saving a tour bumps its version, so everyone sees it again
        insert into public.help_tours as t (key, roles, screen, steps, status)
        select r.key, coalesce(r.roles, '{}'), r.screen, r.steps, coalesce(r.status, 'published')
        from jsonb_populate_record(null::public.help_tours, p_row) r
        on conflict (key) do update set roles = excluded.roles, screen = excluded.screen, steps = excluded.steps,
            status = excluded.status, version = t.version + 1, updated_at = now();
    else
        raise exception 'Unknown kind.' using errcode = '22023';
    end if;
    insert into public.platform_audit (actor_id, action, reason, after)
    values (auth.uid(), 'help.saved', p_kind || ' ' || coalesce(p_row ->> 'key', p_row ->> 'tip_key'), p_row);
end
$$;

-- Counts for the console; comments without names or institutions (§1.32.13).
create or replace function public.platform_help_feedback(p_article_key text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.help') then
        raise exception 'Platform access only.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'up', (select count(*) from public.help_feedback where article_key = p_article_key and helpful),
        'down', (select count(*) from public.help_feedback where article_key = p_article_key and not helpful),
        'comments', coalesce((select jsonb_agg(jsonb_build_object('comment', comment, 'at', created_at) order by created_at desc)
                              from (select comment, created_at from public.help_feedback
                                    where article_key = p_article_key and comment is not null
                                    order by created_at desc limit 100) c), '[]'));
end
$$;

-- ---------------------------------------------------------------------------
-- Practice spaces (§1.32.7)
-- ---------------------------------------------------------------------------

alter table public.institutions
    add column practice_of uuid references public.institutions (id) on delete cascade,
    add column last_used_at timestamptz;
-- lint: global-unique institutions_practice_of_key
create unique index institutions_practice_of_key on public.institutions (practice_of) where practice_of is not null;

-- A practice space follows its live institution: read-only or suspended there, unavailable here.
create or replace function public.institution_status()
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select case when i.practice_of is null then i.status
                else (select case when l.status in ('trial', 'active', 'past_due', 'grace') then i.status else l.status end
                      from public.institutions l where l.id = i.practice_of) end
    from public.institutions i where i.id = public.current_institution_id()
$$;

create or replace function public.institution_readable()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1 from public.institutions i
        where i.id = public.current_institution_id()
          and (public.institution_status() in ('trial', 'active', 'past_due', 'grace', 'read_only', 'closing')
               or (i.status = 'pending_deletion' and i.account_owner_id = auth.uid()))
    )
$$;

-- Copies the live configuration into the practice space (never people, numbers or records).
create or replace function private.practice_copy_config(p_live uuid, p_practice uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    -- roles: same keys and rights (the owner role stays as the seed made it)
    insert into public.roles (institution_id, key, name_en, name_bn, description, rank, permissions, is_system, acts_as)
    select p_practice, r.key, r.name_en, r.name_bn, r.description, r.rank, r.permissions, r.is_system, r.acts_as
    from public.roles r where r.institution_id = p_live and r.key <> 'owner'
    on conflict (institution_id, key) do update
        set name_en = excluded.name_en, name_bn = excluded.name_bn, rank = excluded.rank,
            permissions = excluded.permissions, acts_as = excluded.acts_as;
    -- settings, but never inbound links or anything that reaches outside
    insert into public.app_settings (institution_id, key, value)
    select p_practice, s.key, s.value from public.app_settings s where s.institution_id = p_live
    on conflict (institution_id, key) do update set value = excluded.value;
    insert into public.institution_modules (institution_id, module_key, enabled, plan_allowed)
    select p_practice, m.module_key, m.enabled, m.plan_allowed from public.institution_modules m where m.institution_id = p_live
    on conflict (institution_id, module_key) do update set enabled = excluded.enabled, plan_allowed = excluded.plan_allowed;
    insert into public.terminology (institution_id, key, en, en_plural, bn)
    select p_practice, t.key, t.en, t.en_plural, t.bn from public.terminology t where t.institution_id = p_live
    on conflict (institution_id, key) do update set en = excluded.en, en_plural = excluded.en_plural, bn = excluded.bn;
    insert into public.institution_levels (institution_id, key, name, institution_type, pack_id, pack_version, pack_applied_at, sort)
    select p_practice, l.key, l.name, l.institution_type, l.pack_id, l.pack_version, l.pack_applied_at, l.sort
    from public.institution_levels l where l.institution_id = p_live
    on conflict do nothing;
    delete from public.custom_field_defs where institution_id = p_practice;
    insert into public.custom_field_defs (institution_id, entity, key, type, label_en, label_bn, help_en, help_bn, config,
        is_unique, is_searchable, is_sensitive, show_on_card, applies_to, sort, archived_at)
    select p_practice, f.entity, f.key, f.type, f.label_en, f.label_bn, f.help_en, f.help_bn, f.config,
        f.is_unique, f.is_searchable, f.is_sensitive, f.show_on_card, null, f.sort, f.archived_at
    from public.custom_field_defs f where f.institution_id = p_live;
    delete from public.form_layouts where institution_id = p_practice;
    insert into public.form_layouts (institution_id, form_key, level_id, version, status, layout)
    select p_practice, f.form_key, null, f.version, f.status, f.layout
    from public.form_layouts f where f.institution_id = p_live and f.status = 'published' and f.level_id is null;
    -- Stage 2 adds stages, courses and ~60 synthetic leads here (Edge Function practice-seed)
end
$$;

-- Enter practice: creates the space on first use, mirrors the person's live role, returns its id;
-- the app then calls switch_institution(id). Needs the live institution's two-step sign-in.
create or replace function public.practice_enter()
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    live public.institutions;
    m public.memberships;
    space uuid;
begin
    select * into live from public.institutions where id = public.current_institution_id();
    if live.id is null or not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    if live.practice_of is not null then
        return live.id;
    end if;
    if not public.mfa_satisfied() then
        raise exception 'Finish two-step sign-in first.' using errcode = '42501';
    end if;
    if not public.institution_writable() then
        raise exception 'Practice is not available while the institution is read-only.' using errcode = '42501';
    end if;
    if not coalesce((private.setting(live.id, 'help') ->> 'practice_on')::boolean, true) or not public.module_on('practice') then
        raise exception 'Practice mode is off for this institution.' using errcode = '55000';
    end if;
    select * into m from public.memberships where institution_id = live.id and user_id = auth.uid();
    select id into space from public.institutions where practice_of = live.id;
    if space is null then
        insert into public.institutions (slug, name, name_bn, status, time_zone, is_practice, practice_of, account_owner_id)
        values ('practice-' || lower(private.short_token(12)), left('Practice: ' || live.name, 120),
            case when live.name_bn is not null then left('প্র্যাকটিস: ' || live.name_bn, 120) end,
            'active', live.time_zone, true, live.id, live.account_owner_id)
        returning id into space;
        perform private.practice_copy_config(live.id, space);
    end if;
    -- the practice membership is made by the server, outside the person's current institution
    perform set_config('app.bypass_membership_guard', 'on', true);
    insert into public.memberships (institution_id, user_id, role_key, status, joined_at)
    values (space, auth.uid(), m.role_key, 'active', now())
    on conflict (institution_id, user_id) do update set role_key = excluded.role_key, status = 'active';
    perform set_config('app.bypass_membership_guard', 'off', true);
    update public.institutions set last_used_at = now() where id = space;
    return space;
end
$$;

-- Reset: re-copies the live configuration (scope 'all' needs practice.reset_all); Stage 2 adds the
-- rebuild of synthetic records (own actions only for scope 'mine').
create or replace function public.practice_reset(p_scope text default 'mine')
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    space public.institutions;
begin
    select * into space from public.institutions where id = public.current_institution_id();
    if space.practice_of is null or not public.is_active_member() then
        raise exception 'Only inside practice mode.' using errcode = '42501';
    end if;
    if p_scope = 'all' then
        if not public.has_permission('practice.reset_all') then
            raise exception 'You don''t have permission to reset practice for everyone.' using errcode = '42501';
        end if;
        perform private.practice_copy_config(space.practice_of, space.id);
    elsif p_scope <> 'mine' then
        raise exception 'Unknown scope.' using errcode = '22023';
    end if;
    update public.institutions set last_used_at = now() where id = space.id;
end
$$;

-- Ticks a checklist task (the server ticks them itself once leads exist; Stage 2).
create or replace function private.practice_task_done(p_practice uuid, p_user uuid, p_task text)
returns void
language sql
security definer
set search_path = ''
as $$
    insert into public.practice_progress (institution_id, user_id, task)
    select i.practice_of, p_user, p_task from public.institutions i where i.id = p_practice and i.practice_of is not null
    on conflict do nothing
$$;

-- Users → [user] → Training.
create or replace function public.practice_progress_of(p_user_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    who uuid := coalesce(p_user_id, auth.uid());
begin
    if who <> auth.uid() and not public.has_permission('training.view') then
        raise exception 'You don''t have permission to see training progress.' using errcode = '42501';
    end if;
    return coalesce((select jsonb_object_agg(task, done_at) from public.practice_progress
                     where institution_id = public.current_institution_id() and user_id = who), '{}');
end
$$;

-- The practice membership ends with the live one.
create or replace function private.practice_follow_membership()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    perform set_config('app.bypass_membership_guard', 'on', true);
    if tg_op = 'DELETE' then
        delete from public.memberships p using public.institutions i
        where i.practice_of = old.institution_id and p.institution_id = i.id and p.user_id = old.user_id;
        perform set_config('app.bypass_membership_guard', 'off', true);
        return old;
    end if;
    if new.status <> 'active' or new.role_key is distinct from old.role_key then
        update public.memberships p set status = case when new.status = 'active' then 'active' else 'removed' end,
            role_key = new.role_key
        from public.institutions i
        where i.practice_of = new.institution_id and p.institution_id = i.id and p.user_id = new.user_id;
    end if;
    perform set_config('app.bypass_membership_guard', 'off', true);
    return new;
end
$$;
create trigger memberships_practice_follow after update of status, role_key or delete on public.memberships
    for each row execute function private.practice_follow_membership();

-- Practice spaces idle 90 days are deleted; they are made again on demand.
create or replace function private.practice_cleanup()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    r record;
    n integer := 0;
begin
    for r in select id from public.institutions where practice_of is not null and status <> 'deleted'
             and coalesce(last_used_at, created_at) < now() - interval '90 days' loop
        perform private.tenant_delete(r.id, null);
        -- the row itself goes too, so the live institution can start a fresh space
        delete from public.deletion_certificates where deleted_institution_id = r.id;
        delete from public.institutions where id = r.id;
        n := n + 1;
    end loop;
    return n;
end
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('practice-cleanup', '40 21 * * *', 'select private.practice_cleanup()');
    end if;
end
$$;

-- The platform console lists live institutions only.
create or replace function public.platform_list_institutions(p_search text default null, p_status text default null)
returns table (
    id uuid, slug text, name text, status text, created_at timestamptz,
    account_owner_email text, active_members integer, pending_invites integer)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_platform_permission('platform.institutions.read') then
        raise exception 'Platform access only.' using errcode = '42501';
    end if;
    return query
    select i.id, i.slug, i.name, i.status, i.created_at,
           (select u.email::text from auth.users u where u.id = i.account_owner_id),
           (select count(*)::int from public.memberships m where m.institution_id = i.id and m.status = 'active'),
           (select count(*)::int from public.invitations v
            where v.institution_id = i.id and v.status = 'pending' and v.expires_at > now())
    from public.institutions i
    where i.practice_of is null
      and (p_status is null or i.status = p_status)
      and (p_search is null or p_search = ''
           or i.name ilike '%' || p_search || '%' or i.slug ilike '%' || p_search || '%'
           or i.id::text = p_search)
    order by i.created_at desc
    limit 200;
end
$$;

revoke execute on function public.help_bundle(integer, timestamptz), public.mark_tour_seen(text, integer),
    public.help_vote(text, boolean, text), public.help_note_save(uuid, jsonb), public.platform_help_save(text, jsonb),
    public.platform_help_feedback(text), public.practice_enter(), public.practice_reset(text),
    public.practice_progress_of(uuid)
    from public, anon;
grant execute on function public.help_bundle(integer, timestamptz), public.mark_tour_seen(text, integer),
    public.help_vote(text, boolean, text), public.help_note_save(uuid, jsonb), public.platform_help_save(text, jsonb),
    public.platform_help_feedback(text), public.practice_enter(), public.practice_reset(text),
    public.practice_progress_of(uuid)
    to authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
