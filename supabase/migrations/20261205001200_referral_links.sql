-- 6-B: referral links and the public refer / apply pages (spec §6.3 [03 §14], decisions D201).
-- A referrer's main link is /i/<slug>/refer/<ref_code> (every open course, name shown). Extra links
-- (XXXX-XXXX, unrelated to the main code) narrow the courses or hide the name. What a friend sends
-- through a link waits in the Referral inbox as that referrer's referral, never straight as a lead.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.referral_links (
    code text primary key check (code ~ '^[A-HJ-KM-NP-Z2-9]{4}-[A-HJ-KM-NP-Z2-9]{4}$'),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    referrer_id uuid not null references public.referrers (id) on delete cascade,
    course_ids uuid[] not null default '{}',
    show_info boolean not null default true,
    hide_name boolean not null default false,
    -- the main link of a referrer merged into this one keeps working
    was_main boolean not null default false,
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now()
);
-- the same choice gives the same link
create unique index referral_links_choice_key on public.referral_links (institution_id, referrer_id, course_ids, show_info, hide_name)
    where not was_main;
create index referral_links_inst_idx on public.referral_links (institution_id);
alter table public.referral_links enable row level security;

-- Opens per link code and day (main codes too). Counted once per browser visit, at most 500 a day.
create table public.referral_link_opens (
    code text not null,
    day date not null,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    referrer_id uuid not null references public.referrers (id) on delete cascade,
    opens integer not null default 0 check (opens >= 0),
    last_at timestamptz not null default now(),
    primary key (code, day)
);
create index referral_link_opens_referrer_idx on public.referral_link_opens (referrer_id, day desc);
alter table public.referral_link_opens enable row level security;

create policy referral_links_select on public.referral_links for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select private.referrals_can('view')));
create policy referral_link_opens_select on public.referral_link_opens for select to authenticated
    using (institution_id = (select public.current_institution_id()) and (select private.referrals_can('view')));

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

create or replace function private.referral_link_code_new()
returns text
language plpgsql
volatile
set search_path = ''
as $$
declare
    abc constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
    b bytea;
    v text;
begin
    loop
        b := extensions.gen_random_bytes(8);
        v := '';
        for i in 0 .. 7 loop
            v := v || substr(abc, (get_byte(b, i) % 31) + 1, 1);
            if i = 3 then
                v := v || '-';
            end if;
        end loop;
        exit when not exists (select 1 from public.referral_links where code = v);
    end loop;
    return v;
end
$$;

-- Whether links work for this institution: the module is on and Settings → Referrals allows links.
create or replace function private.referral_links_on(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select private.module_enabled(p_institution_id, 'referrals')
        and coalesce((private.setting(p_institution_id, 'referrals') ->> 'links_on')::boolean, true)
$$;

-- Either kind of code → the referrer and what the link shows. Null for unknown codes and
-- deleted referrers. The main code is upper case without a dash; typed codes are cleaned up.
create or replace function private.referral_link_resolve(p_institution_id uuid, p_code text)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    c text := upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g'));
    l public.referral_links;
    r public.referrers;
begin
    if length(c) <> 8 then
        return null;
    end if;
    select * into l from public.referral_links
    where code = left(c, 4) || '-' || right(c, 4) and institution_id = p_institution_id;
    if l.code is not null then
        select * into r from public.referrers where id = l.referrer_id and deleted_at is null;
        if r.id is null then
            return null;
        end if;
        return jsonb_build_object('code', l.code, 'main', false, 'referrer_id', r.id,
            'courses', to_jsonb(l.course_ids), 'show_info', l.show_info, 'hide_name', l.hide_name);
    end if;
    select * into r from public.referrers where ref_code = c and institution_id = p_institution_id and deleted_at is null;
    if r.id is null then
        return null;
    end if;
    return jsonb_build_object('code', r.ref_code, 'main', true, 'referrer_id', r.id,
        'courses', '[]'::jsonb, 'show_info', true, 'hide_name', false);
end
$$;

-- What the page says under the inviter's name: course · session · passing year.
create or replace function private.referrer_info_line(p_referrer uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
    select nullif(concat_ws(' · ', coalesce(c.name, r.course_name_old), r.session, r.passing_year::text), '')
    from public.referrers r left join public.courses c on c.id = r.course_id
    where r.id = p_referrer
$$;

-- Links follow a merge: the kept referrer gets the dropped one's links and open counts.
create or replace function private.referrer_events_merged()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    d uuid := nullif(new.data ->> 'merged_id', '')::uuid;
    old_code text;
    dashed text;
begin
    if new.kind = 'merged' and d is not null then
        select ref_code into old_code from public.referrers where id = d;
        dashed := left(old_code, 4) || '-' || right(old_code, 4);
        insert into public.referral_links (code, institution_id, referrer_id, was_main, created_by)
        values (dashed, new.institution_id, new.referrer_id, true, new.by_user)
        on conflict (code) do nothing;
        update public.referral_link_opens set code = dashed where code = old_code;
        update public.referrals set link_code = dashed where link_code = old_code;
        -- a choice the kept referrer already has stays with the kept link
        delete from public.referral_links o where o.referrer_id = d and not o.was_main
            and exists (select 1 from public.referral_links k where k.referrer_id = new.referrer_id
                        and not k.was_main and k.course_ids = o.course_ids and k.show_info = o.show_info
                        and k.hide_name = o.hide_name);
        update public.referral_links set referrer_id = new.referrer_id where referrer_id = d;
        update public.referral_link_opens set referrer_id = new.referrer_id where referrer_id = d;
    end if;
    return null;
end
$$;
create trigger referrer_events_merged after insert on public.referrer_events
    for each row when (new.kind = 'merged') execute function private.referrer_events_merged();

-- ---------------------------------------------------------------------------
-- Staff: make links and see them
-- ---------------------------------------------------------------------------

-- p: {courses: [uuid], show_info, hide_name}. Only active courses; a choice equal to the main
-- link returns the main link; at most 50 links per referrer.
create or replace function public.referral_link_make(p_referrer uuid, p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    r public.referrers;
    v_courses uuid[];
    v_show boolean := coalesce((p ->> 'show_info')::boolean, true);
    v_hide boolean := coalesce((p ->> 'hide_name')::boolean, false);
    v_code text;
begin
    if not public.can_write() or not private.referrals_can('view') then
        raise exception 'You cannot make referral links.' using errcode = '42501';
    end if;
    if not private.referral_links_on(inst) then
        raise exception 'Referral links are switched off in Settings → Referrals.' using errcode = '22023';
    end if;
    select * into r from public.referrers where id = p_referrer and institution_id = inst and deleted_at is null;
    if r.id is null then
        raise exception 'This referrer no longer exists.' using errcode = 'P0002';
    end if;
    select coalesce(array_agg(distinct c.id order by c.id), '{}') into v_courses
    from public.courses c
    where c.institution_id = inst and c.is_active
      and c.id::text in (select jsonb_array_elements_text(coalesce(p -> 'courses', '[]')));
    if jsonb_array_length(coalesce(p -> 'courses', '[]')) > 0 and cardinality(v_courses) = 0 then
        raise exception 'Choose open courses.' using errcode = '22023';
    end if;
    if cardinality(v_courses) = 0 and v_show and not v_hide then
        return jsonb_build_object('code', r.ref_code, 'main', true);
    end if;
    select code into v_code from public.referral_links
    where referrer_id = r.id and not was_main and course_ids = v_courses and show_info = v_show and hide_name = v_hide;
    if v_code is not null then
        return jsonb_build_object('code', v_code, 'main', false);
    end if;
    if (select count(*) from public.referral_links where referrer_id = r.id and not was_main) >= 50 then
        raise exception 'This referrer already has 50 links. Use one of them.' using errcode = '54000';
    end if;
    v_code := private.referral_link_code_new();
    insert into public.referral_links (code, institution_id, referrer_id, course_ids, show_info, hide_name, created_by)
    values (v_code, inst, r.id, v_courses, v_show, v_hide, auth.uid());
    return jsonb_build_object('code', v_code, 'main', false);
end
$$;

-- Every link of a referrer, the main one first: opened, forms, admitted (each student once).
create or replace function public.referral_links_of(p_referrer uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    r public.referrers;
begin
    if not private.referrals_can('view') then
        raise exception 'You cannot see referrers.' using errcode = '42501';
    end if;
    select * into r from public.referrers where id = p_referrer and institution_id = inst and deleted_at is null;
    if r.id is null then
        raise exception 'This referrer no longer exists.' using errcode = 'P0002';
    end if;
    return jsonb_build_object(
        'on', private.referral_links_on(inst),
        'links', (
            select coalesce(jsonb_agg(x.o order by x.main desc, x.created_at desc), '[]')
            from (
                select true as main, r.created_at, jsonb_build_object('code', r.ref_code, 'main', true, 'courses', '[]'::jsonb,
                    'show_info', true, 'hide_name', false) || private.referral_link_counts(r.id, r.ref_code) as o
                union all
                select false, l.created_at, jsonb_build_object('code', l.code, 'main', false,
                    'courses', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'name_bn', c.name_bn)
                                    order by c.sort_order, c.name), '[]')
                                from public.courses c where c.id = any (l.course_ids)),
                    'show_info', l.show_info, 'hide_name', l.hide_name, 'was_main', l.was_main) || private.referral_link_counts(r.id, l.code)
                from public.referral_links l where l.referrer_id = r.id
            ) x));
end
$$;

create or replace function private.referral_link_counts(p_referrer uuid, p_code text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object(
        'opens', (select coalesce(sum(o.opens), 0) from public.referral_link_opens o where o.code = p_code and o.referrer_id = p_referrer),
        'forms', (select count(*) from public.referrals f where f.referrer_id = p_referrer and f.link_code = p_code),
        'admitted', (select count(distinct f.lead_id) from public.referrals f join public.leads l on l.id = f.lead_id
                     where f.referrer_id = p_referrer and f.link_code = p_code and f.status in ('imported', 'credited')
                       and l.admitted_at is not null and l.deleted_at is null))
$$;

-- ---------------------------------------------------------------------------
-- Public (anon): the page load, the open counter, and accepted entries
-- ---------------------------------------------------------------------------

-- Replaces the 1-I2 form info: adds the courses, the college's phone and address, and with a
-- referral code the inviter. A refer page without a working code, or with links off, is closed.
drop function public.public_form_info(text, text);
create or replace function public.public_form_info(p_slug text, p_form_key text, p_ref text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst public.institutions;
    prot jsonb;
    payload text;
    brand jsonb;
    ref jsonb;
    r public.referrers;
    inviter jsonb;
    limit_to uuid[];
begin
    select * into inst from public.institutions where slug = lower(p_slug);
    if inst.id is null or p_form_key not in ('public_apply', 'public_refer')
       or inst.status not in ('trial', 'active', 'past_due', 'grace') then
        return jsonb_build_object('open', false);
    end if;
    if p_ref is not null and private.referral_links_on(inst.id) then
        ref := private.referral_link_resolve(inst.id, p_ref);
    end if;
    if p_form_key = 'public_refer' and ref is null then
        return jsonb_build_object('open', false);
    end if;
    if ref is not null then
        select * into r from public.referrers where id = (ref ->> 'referrer_id')::uuid;
        limit_to := array(select jsonb_array_elements_text(ref -> 'courses')::uuid);
        inviter := jsonb_build_object(
            'code', ref ->> 'code',
            'name', case when (ref ->> 'hide_name')::boolean then null else r.name end,
            'info', case when (ref ->> 'show_info')::boolean and not (ref ->> 'hide_name')::boolean
                         then private.referrer_info_line(r.id) end);
    end if;
    brand := coalesce(private.setting(inst.id, 'branding'), '{}');
    prot := private.form_protection(inst.id, p_form_key);
    payload := inst.id::text || ':' || p_form_key || ':' || extract(epoch from now())::bigint || ':' || private.short_token(12);
    return jsonb_strip_nulls(jsonb_build_object(
        'open', true,
        'institution', inst.name,
        'institution_bn', inst.name_bn,
        'short_name', nullif(brand ->> 'short_name', ''),
        'phone', nullif(brand ->> 'phone', ''),
        'address', nullif(brand ->> 'address', ''),
        'inviter', inviter,
        'courses', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'name_bn', c.name_bn)
                                    order by c.sort_order, c.name), '[]')
                    from public.courses c
                    where c.institution_id = inst.id and c.is_active
                      and (coalesce(cardinality(limit_to), 0) = 0 or c.id = any (limit_to))),
        'layout', (select l.layout - 'protection' from public.form_layouts l
                   where l.institution_id = inst.id and l.form_key = p_form_key and l.status = 'published'
                   order by l.level_id nulls first limit 1),
        'consent', (select jsonb_build_object('version_id', t.id, 'text_en', t.text_en, 'text_bn', t.text_bn, 'channels', t.channels)
                    from public.consent_texts t where t.institution_id = inst.id and t.form_key = p_form_key
                    order by t.version desc limit 1),
        'captcha', prot ->> 'captcha',
        'form_token', private.form_token_sign(payload)));
end
$$;

-- The page counts one open per browser visit (session storage); 500 a day per link at most.
create or replace function public.public_refer_open(p_slug text, p_code text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid;
    ref jsonb;
begin
    select id into inst from public.institutions
    where slug = lower(p_slug) and status in ('trial', 'active', 'past_due', 'grace');
    if inst is null or not private.referral_links_on(inst) then
        return;
    end if;
    ref := private.referral_link_resolve(inst, p_code);
    if ref is null then
        return;
    end if;
    insert into public.referral_link_opens as o (code, day, institution_id, referrer_id, opens)
    values (ref ->> 'code', (now() at time zone 'Asia/Dhaka')::date, inst, (ref ->> 'referrer_id')::uuid, 1)
    on conflict (code, day) do update set opens = o.opens + 1, last_at = now()
    where o.opens < 500;
end
$$;

-- An accepted public entry (§1.28, §6.3). With a working referral code (refer form, or the apply
-- form opened from a link) it waits in the Referral inbox as that referrer's referral; a number
-- already waiting changes nothing. Otherwise the apply form makes the lead as before (2-A).
create or replace function private.form_entry_accepted(p_entry_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    e public.public_form_entries;
    existing uuid;
    v_id uuid;
    course uuid;
    ref jsonb;
    limit_to uuid[];
    v_note text;
    r public.referrers;
    u uuid;
begin
    select * into e from public.public_form_entries where id = p_entry_id;
    if e.id is null or e.form_key not in ('public_apply', 'public_refer') then
        return null;
    end if;
    if nullif(e.fields ->> 'ref', '') is not null and private.referral_links_on(e.institution_id) then
        ref := private.referral_link_resolve(e.institution_id, e.fields ->> 'ref');
    end if;
    if ref is not null then
        limit_to := array(select jsonb_array_elements_text(ref -> 'courses')::uuid);
        course := (select id from public.courses where institution_id = e.institution_id and is_active
                   and id::text = e.fields ->> 'course_id'
                   and (cardinality(limit_to) = 0 or id = any (limit_to)));
        if course is null and cardinality(limit_to) = 1 then
            course := limit_to[1];
        end if;
        v_note := nullif(concat_ws(E'\n',
            nullif(btrim(coalesce(e.fields ->> 'note', '')), ''),
            case when nullif(e.fields ->> 'call_time', '') is not null then 'Call time: ' || (e.fields ->> 'call_time') end,
            case when nullif(e.fields ->> 'education', '') is not null then 'Education: ' || (e.fields ->> 'education') end), '');
        select * into r from public.referrers where id = (ref ->> 'referrer_id')::uuid;
        insert into public.referrals (institution_id, referrer_id, name, phone, course_id, area, note, channel, link_code, link_courses)
        values (e.institution_id, r.id, left(coalesce(nullif(btrim(e.fields ->> 'name'), ''), 'Web applicant'), 80), e.phone_norm,
            course, left(nullif(btrim(coalesce(e.fields ->> 'area', '')), ''), 80), left(v_note, 500), 'referrer_link',
            ref ->> 'code', limit_to)
        on conflict (institution_id, phone) where status = 'new' do nothing
        returning id into v_id;
        if v_id is not null then
            perform private.referrer_log(r.id, 'referral', left(btrim(e.fields ->> 'name'), 80),
                jsonb_build_object('referral_id', v_id, 'channel', 'referrer_link', 'code', ref ->> 'code'));
            for u in select private.referral_managers(e.institution_id) loop
                perform private.notify_i18n(e.institution_id, u, 'referral', jsonb_build_object(
                    'en', jsonb_build_object('title', '🔗 New referral through ' || r.name || '''s link', 'body', left(btrim(e.fields ->> 'name'), 80)),
                    'bn', jsonb_build_object('title', '🔗 ' || r.name || '-এর লিংকে নতুন রেফারেল', 'body', left(btrim(e.fields ->> 'name'), 80))),
                    jsonb_build_object('route', '/referrals'), 'referral:' || v_id);
            end loop;
        end if;
        return null;
    end if;
    if e.form_key <> 'public_apply' then
        return null;
    end if;
    select id into existing from public.leads
    where institution_id = e.institution_id and deleted_at is null and merged_into is null
      and (phone = e.phone_norm or alt_phone = e.phone_norm or e.phone_norm = any (extra_phones))
    order by created_at limit 1;
    if existing is not null then
        insert into public.lead_activity (institution_id, lead_id, action, details)
        values (e.institution_id, existing, 'web_form', jsonb_build_object('again', true, 'entry_id', e.id,
            'reviewed_by', e.reviewed_by, 'note', left(e.fields ->> 'note', 500)));
        return existing;
    end if;
    perform set_config('app.lead_system_write', 'on', true);
    v_id := private.lead_insert(e.institution_id, jsonb_strip_nulls(jsonb_build_object(
        'name', left(coalesce(nullif(btrim(e.fields ->> 'name'), ''), 'Web applicant'), 120),
        'phone', e.phone_norm, 'email', nullif(lower(btrim(e.fields ->> 'email')), ''),
        'area', left(e.fields ->> 'area', 120), 'notes', left(e.fields ->> 'note', 5000),
        'source_id', (select id from public.lead_sources where institution_id = e.institution_id and key = 'website'),
        'assignment_method', 'form')));
    course := (select id from public.courses where institution_id = e.institution_id and is_active
               and id::text = e.fields ->> 'course_id');
    if course is not null then
        insert into public.lead_courses (lead_id, course_id, institution_id) values (v_id, course, e.institution_id);
        update public.leads set course_ids = array[course], pipeline_course_id = course where id = v_id;
    end if;
    perform set_config('app.lead_system_write', 'off', true);
    insert into public.lead_activity (institution_id, lead_id, action, details)
    values (e.institution_id, v_id, 'web_form', jsonb_build_object('entry_id', e.id, 'reviewed_by', e.reviewed_by));
    return v_id;
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke all on function private.referral_link_code_new(), private.referral_links_on(uuid),
    private.referral_link_resolve(uuid, text), private.referrer_info_line(uuid), private.referrer_events_merged(),
    private.referral_link_counts(uuid, text), private.form_entry_accepted(uuid)
    from public, anon, authenticated;
revoke all on function public.referral_link_make(uuid, jsonb), public.referral_links_of(uuid) from public, anon;
grant execute on function public.referral_link_make(uuid, jsonb), public.referral_links_of(uuid) to authenticated;
revoke all on function public.public_form_info(text, text, text), public.public_refer_open(text, text) from public;
grant execute on function public.public_form_info(text, text, text), public.public_refer_open(text, text) to anon, authenticated;
