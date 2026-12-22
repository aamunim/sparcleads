-- D325: leads from Facebook Lead Ads (§2.36 additions). Off until the platform's Meta app keys are set.
-- Connecting: the app opens Facebook's sign-in in the browser; at the end the browser shows a six-digit code, and the person who
-- started types it in the app. So nobody can be tricked into giving their Page to another institution with a link.

-- lint: platform-table fb_connect
create table private.fb_connect (
    tenant_id uuid primary key references public.institutions (id) on delete cascade,
    state_hash text not null unique,
    started_by uuid not null references auth.users (id) on delete cascade,
    code_hash text,
    tries integer not null default 0,
    pages jsonb,
    opened boolean not null default false,
    expires_at timestamptz not null default now() + interval '15 minutes'
);

-- One Page belongs to one institution. The token stays here; no screen ever gets it.
-- lint: platform-table fb_pages
create table private.fb_pages (
    page_id text primary key check (page_id ~ '^[0-9]{3,30}$'),
    tenant_id uuid not null references public.institutions (id) on delete cascade,
    name text not null,
    token text not null,
    connected_by uuid references auth.users (id) on delete set null,
    connected_at timestamptz not null default now(),
    subscribed boolean not null default false,
    removing boolean not null default false,
    todo text[] not null default '{subscribe,forms}',
    next_at timestamptz not null default now(),
    tries integer not null default 0,
    error text,
    last_lead_at timestamptz
);
create index fb_pages_tenant on private.fb_pages (tenant_id);

-- lint: platform-table fb_forms
create table private.fb_forms (
    form_id text primary key check (form_id ~ '^[0-9]{3,30}$'),
    page_id text not null references private.fb_pages (page_id) on delete cascade,
    tenant_id uuid not null references public.institutions (id) on delete cascade,
    name text not null,
    questions jsonb not null default '[]',
    is_on boolean not null default true,
    map jsonb not null default '{}',
    course_id uuid references public.courses (id) on delete set null,
    campaign_id uuid references public.campaigns (id) on delete set null
);
create index fb_forms_page on private.fb_forms (page_id);

-- Lead numbers Facebook told us about. What the applicant wrote goes to the lead only.
-- lint: platform-table fb_leads
create table private.fb_leads (
    leadgen_id text primary key check (leadgen_id ~ '^[0-9]{3,30}$'),
    page_id text not null references private.fb_pages (page_id) on delete cascade,
    tenant_id uuid not null references public.institutions (id) on delete cascade,
    form_id text,
    status text not null default 'queued' check (status in ('queued', 'done', 'skipped', 'failed')),
    tries integer not null default 0,
    next_at timestamptz not null default now(),
    lead_id uuid references public.leads (id) on delete set null,
    error text,
    created_at timestamptz not null default now()
);
create index fb_leads_queue on private.fb_leads (next_at) where status = 'queued';
create index fb_leads_page on private.fb_leads (page_id, created_at);

alter table private.fb_connect enable row level security;
alter table private.fb_pages enable row level security;
alter table private.fb_forms enable row level security;
alter table private.fb_leads enable row level security;
revoke all on private.fb_connect, private.fb_pages, private.fb_forms, private.fb_leads from public, anon, authenticated;

create or replace function private.fb_kick(p_force boolean default false)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    url text;
    secret text;
begin
    if not p_force and not exists (select 1 from private.fb_pages where cardinality(todo) > 0 and next_at <= now())
        and not exists (select 1 from private.fb_leads where status = 'queued' and next_at <= now()) then
        return 'idle';
    end if;
    if to_regclass('vault.decrypted_secrets') is not null then
        execute 'select max(decrypted_secret) filter (where name = ''project_url''),
                        max(decrypted_secret) filter (where name = ''push_send_secret'')
                 from vault.decrypted_secrets where name in (''project_url'', ''push_send_secret'')'
            into url, secret;
    end if;
    if url is null or secret is null or to_regprocedure('net.http_post(text,jsonb,jsonb,jsonb,integer)') is null then
        return 'no_worker';
    end if;
    execute 'select net.http_post(url := $1, body := ''{}''::jsonb,
                 headers := jsonb_build_object(''content-type'', ''application/json'', ''x-worker-secret'', $2),
                 timeout_milliseconds := 5000)'
        using rtrim(url, '/') || '/functions/v1/facebook-leads/work', secret;
    return 'kicked';
end
$$;

do $$
begin
    if to_regnamespace('cron') is not null then
        perform cron.schedule('facebook-leads', '* * * * *', 'select private.fb_kick()');
    end if;
end
$$;

create or replace function private.fb_admin()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.has_permission('settings.manage') or not public.can_write() then
        raise exception 'You don''t have permission to change this setting.' using errcode = '42501';
    end if;
    return public.current_institution_id();
end
$$;

-- Settings → Facebook: what is connected and what came in.
create or replace function public.facebook_get()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if not public.has_permission('settings.manage') then
        raise exception 'You don''t have permission to see this setting.' using errcode = '42501';
    end if;
    return jsonb_build_object(
        'pages', (select coalesce(jsonb_agg(jsonb_build_object('id', p.page_id, 'name', p.name, 'subscribed', p.subscribed,
                'working', cardinality(p.todo) > 0, 'removing', p.removing, 'error', p.error, 'connected_at', p.connected_at,
                'last_lead_at', p.last_lead_at,
                'failed', (select count(*) from private.fb_leads l where l.page_id = p.page_id and l.status = 'failed'),
                'forms', (select coalesce(jsonb_agg(jsonb_build_object('id', f.form_id, 'name', f.name, 'on', f.is_on, 'questions', f.questions,
                        'map', f.map, 'course_id', f.course_id, 'campaign_id', f.campaign_id,
                        'leads_7d', (select count(*) from private.fb_leads l where l.form_id = f.form_id and l.status = 'done'
                            and l.created_at > now() - interval '7 days')) order by f.name), '[]')
                    from private.fb_forms f where f.page_id = p.page_id)) order by p.name), '[]')
            from private.fb_pages p where p.tenant_id = inst),
        'courses', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name), '[]')
            from public.courses where institution_id = inst and is_active),
        'campaigns', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name), '[]')
            from public.campaigns where institution_id = inst and is_active));
end
$$;

-- Returns the word for the browser link; it works once, for 15 minutes.
create or replace function public.facebook_connect_start()
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.fb_admin();
    state text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
    insert into private.fb_connect (tenant_id, state_hash, started_by) values (inst, private.sha256_hex(state), auth.uid())
    on conflict (tenant_id) do update set state_hash = excluded.state_hash, started_by = excluded.started_by, code_hash = null,
        tries = 0, pages = null, opened = false, expires_at = now() + interval '15 minutes';
    return state;
end
$$;

-- The browser is about to go to Facebook.
create or replace function public.facebook_connect_open(p_state text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
    update private.fb_connect set opened = true
    where state_hash = private.sha256_hex(coalesce(p_state, '')) and expires_at > now() and pages is null and not opened;
    return found;
end
$$;

-- Facebook sent the browser back: keep the Pages and give the code to show.
create or replace function public.facebook_connect_back(p_state text, p_pages jsonb)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    -- six digits from random bytes
    code text := lpad((('x' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 7))::bit(28)::int % 1000000)::text, 6, '0');
begin
    if jsonb_typeof(p_pages) is distinct from 'array' then
        raise exception 'No Pages.' using errcode = '22023';
    end if;
    update private.fb_connect set pages = p_pages, code_hash = private.sha256_hex(state_hash || code), expires_at = now() + interval '15 minutes'
    where state_hash = private.sha256_hex(coalesce(p_state, '')) and expires_at > now() and pages is null and opened;
    if not found then
        raise exception 'This link has expired.' using errcode = 'P0002';
    end if;
    return code;
end
$$;

-- The code from the browser. Gives the Pages to choose from (never a token), or null for a wrong code.
create or replace function public.facebook_connect_code(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.fb_admin();
    k private.fb_connect;
begin
    select * into k from private.fb_connect where tenant_id = inst for update;
    if k.tenant_id is null or k.started_by <> auth.uid() or k.expires_at < now() or k.pages is null or k.tries >= 5 then
        raise exception 'Start again: open Facebook and use the new code.' using errcode = '22023';
    end if;
    if k.code_hash is distinct from private.sha256_hex(k.state_hash || btrim(coalesce(p_code, ''))) then
        update private.fb_connect set tries = tries + 1 where tenant_id = inst;
        return null;
    end if;
    update private.fb_connect set tries = 0 where tenant_id = inst;
    return (select coalesce(jsonb_agg(jsonb_build_object('id', x ->> 'id', 'name', x ->> 'name',
            'taken', exists (select 1 from private.fb_pages p where p.page_id = x ->> 'id' and p.tenant_id <> inst)) order by x ->> 'name'), '[]')
        from jsonb_array_elements(k.pages) x);
end
$$;

create or replace function public.facebook_page_connect(p_code text, p_page text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.fb_admin();
    k private.fb_connect;
    x jsonb;
begin
    select * into k from private.fb_connect where tenant_id = inst for update;
    if k.tenant_id is null or k.started_by <> auth.uid() or k.expires_at < now() or k.pages is null or k.tries >= 5
        or k.code_hash is distinct from private.sha256_hex(k.state_hash || btrim(coalesce(p_code, ''))) then
        raise exception 'Start again: open Facebook and use the new code.' using errcode = '22023';
    end if;
    select e into x from jsonb_array_elements(k.pages) e where e ->> 'id' = p_page;
    if x is null then
        raise exception 'This Page is not on the list.' using errcode = '22023';
    end if;
    if exists (select 1 from private.fb_pages where page_id = p_page and tenant_id <> inst) then
        raise exception 'This Page is connected to another institution.' using errcode = '22023';
    end if;
    if not exists (select 1 from private.fb_pages where page_id = p_page) and (select count(*) from private.fb_pages where tenant_id = inst) >= 10 then
        raise exception 'At most 10 Pages.' using errcode = '22023';
    end if;
    insert into private.fb_pages (page_id, tenant_id, name, token, connected_by)
    values (p_page, inst, left(x ->> 'name', 80), x ->> 'token', auth.uid())
    on conflict (page_id) do update set name = excluded.name, token = excluded.token, connected_by = excluded.connected_by, connected_at = now(),
        removing = false, error = null, tries = 0, next_at = now(), todo = '{subscribe,forms}';
    -- leads that failed while the old sign-in was broken get another try
    update private.fb_leads set status = 'queued', tries = 0, next_at = now() where page_id = p_page and status = 'failed';
    perform private.audit(inst, 'facebook.connected', 'facebook', null, null, jsonb_build_object('page', x ->> 'name'));
    perform private.fb_kick(true);
end
$$;

-- "forms": read the forms again; "missed": read the last 90 days again; "remove": disconnect.
create or replace function public.facebook_page_do(p_page text, p_do text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.fb_admin();
begin
    if p_do not in ('forms', 'missed', 'remove') then
        raise exception 'Unknown action.' using errcode = '22023';
    end if;
    update private.fb_pages set removing = removing or p_do = 'remove', tries = 0, next_at = now(), error = null,
        todo = case p_do when 'remove' then '{remove}' when 'missed' then '{subscribe,forms,missed}' else '{subscribe,forms}' end::text[]
    where page_id = p_page and tenant_id = inst and not removing;
    if not found then
        raise exception 'This Page is not connected.' using errcode = 'P0002';
    end if;
    perform private.audit(inst, 'facebook.' || p_do, 'facebook', null, null, jsonb_build_object('page', p_page));
    perform private.fb_kick(true);
end
$$;

create or replace function public.facebook_form_save(p_form text, p jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.fb_admin();
    m jsonb := coalesce(p -> 'map', '{}');
    v_course uuid := nullif(p ->> 'course_id', '')::uuid;
    v_campaign uuid := nullif(p ->> 'campaign_id', '')::uuid;
begin
    if jsonb_typeof(m) <> 'object' or exists (select 1 from jsonb_each_text(m) e
            where e.value not in ('name', 'phone', 'alt_phone', 'email', 'area', 'guardian_name', 'guardian_phone', 'note', 'skip')) then
        raise exception 'Unknown field.' using errcode = '22023';
    end if;
    if v_course is not null and not exists (select 1 from public.courses where id = v_course and institution_id = inst)
        or v_campaign is not null and not exists (select 1 from public.campaigns where id = v_campaign and institution_id = inst) then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    update private.fb_forms set is_on = coalesce((p ->> 'on')::boolean, is_on), map = m, course_id = v_course, campaign_id = v_campaign
    where form_id = p_form and tenant_id = inst;
    if not found then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    perform private.audit(inst, 'facebook.form', 'facebook', null, null, p || jsonb_build_object('form', p_form));
end
$$;

-- The webhook: only numbers, and only of Pages we know. Returns how many are new.
create or replace function public.facebook_events(p_events jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    n integer;
begin
    insert into private.fb_leads (leadgen_id, page_id, tenant_id, form_id)
    select distinct on (e ->> 'leadgen_id') e ->> 'leadgen_id', p.page_id, p.tenant_id, e ->> 'form_id'
    from jsonb_array_elements(p_events) e join private.fb_pages p on p.page_id = e ->> 'page_id' and not p.removing
    where e ->> 'leadgen_id' ~ '^[0-9]{3,30}$'
    on conflict (leadgen_id) do nothing;
    get diagnostics n = row_count;
    if n > 0 then
        perform private.fb_kick(true);
    end if;
    return n;
end
$$;

-- Work for the function. What is handed out comes back by itself after some minutes if no answer comes.
create or replace function public.facebook_claim()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v_pages jsonb;
    v_leads jsonb;
begin
    delete from private.fb_connect where expires_at < now() - interval '1 day';
    with c as (
        update private.fb_pages set next_at = now() + interval '10 minutes', tries = tries + 1
        where page_id in (select page_id from private.fb_pages where cardinality(todo) > 0 and next_at <= now()
                          order by next_at limit 3 for update skip locked)
        returning page_id, token, todo)
    select coalesce(jsonb_agg(to_jsonb(c)), '[]') into v_pages from c;
    with c as (
        update private.fb_leads set next_at = now() + interval '5 minutes', tries = tries + 1
        where leadgen_id in (select l.leadgen_id from private.fb_leads l where l.status = 'queued' and l.next_at <= now()
                             order by l.next_at limit 20 for update skip locked)
        returning leadgen_id, page_id)
    select coalesce(jsonb_agg(jsonb_build_object('leadgen_id', c.leadgen_id, 'page_id', c.page_id, 'token', p.token)), '[]') into v_leads
    from c join private.fb_pages p on p.page_id = c.page_id;
    return jsonb_build_object('pages', v_pages, 'leads', v_leads);
end
$$;

create or replace function private.fb_broken(p_page text, p_error text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    p private.fb_pages;
    who uuid;
begin
    update private.fb_pages set error = left(p_error, 300) where page_id = p_page returning * into p;
    for who in
        select m.user_id from public.memberships m join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
        where m.institution_id = p.tenant_id and m.status = 'active' and r.acts_as = 'admin'
    loop
        perform private.notify_i18n(p.tenant_id, who, 'webhook_failing',
            jsonb_build_object(
                'en', jsonb_build_object('title', '⚠ Facebook leads have stopped: ' || p.name,
                    'body', 'Open Settings → Facebook leads and connect the Page again. Leads of the last 90 days can still be read.'),
                'bn', jsonb_build_object('title', '⚠ ফেসবুকের লিড আসা বন্ধ: ' || p.name,
                    'body', 'সেটিংস → ফেসবুক লিড থেকে পেজটা আবার যুক্ত করুন। শেষ ৯০ দিনের লিড তখনও আনা যাবে।')),
            jsonb_build_object('route', '/facebook'), 'facebook-broken:' || p.page_id || ':' || p.connected_at::text, true);
    end loop;
end
$$;

-- How the work on a Page went. p_error null = one thing is done; the forms come with "forms".
create or replace function public.facebook_page_done(p_page text, p_do text, p_error text default null, p_auth boolean default false,
    p_forms jsonb default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    p private.fb_pages;
begin
    select * into p from private.fb_pages where page_id = p_page for update;
    if p.page_id is null or not (p_do = any (p.todo)) then
        return;
    end if;
    if p_do = 'remove' then
        -- gone here even when Facebook did not listen: without the Page row nothing is taken any more
        delete from private.fb_pages where page_id = p_page;
        return;
    end if;
    if p_error is not null then
        if p_auth then
            update private.fb_pages set todo = '{}' where page_id = p_page;
            perform private.fb_broken(p_page, p_error);
        else
            update private.fb_pages set error = left(p_error, 300), todo = case when tries >= 5 then '{}' else todo end,
                next_at = now() + make_interval(mins => least(60, 2 ^ tries)::int) where page_id = p_page;
        end if;
        return;
    end if;
    if p_do = 'forms' and jsonb_typeof(p_forms) = 'array' then
        insert into private.fb_forms (form_id, page_id, tenant_id, name, questions)
        select x ->> 'id', p.page_id, p.tenant_id, left(coalesce(x ->> 'name', x ->> 'id'), 200), coalesce(x -> 'questions', '[]')
        from jsonb_array_elements(p_forms) x where x ->> 'id' ~ '^[0-9]{3,30}$'
        on conflict (form_id) do update set name = excluded.name, questions = excluded.questions where private.fb_forms.page_id = excluded.page_id;
    end if;
    update private.fb_pages set todo = array_remove(todo, p_do), subscribed = subscribed or p_do = 'subscribe', error = null, tries = 0,
        next_at = now() where page_id = p_page;
end
$$;

create or replace function public.facebook_lead_failed(p_leadgen text, p_error text, p_auth boolean default false)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    l private.fb_leads;
begin
    update private.fb_leads set error = left(p_error, 300), status = case when p_auth or tries >= 6 then 'failed' else 'queued' end,
        next_at = now() + make_interval(mins => (2 ^ least(tries, 10))::int)
    where leadgen_id = p_leadgen and status = 'queued' returning * into l;
    if l.status = 'failed' then
        perform private.fb_broken(l.page_id, p_error);
    end if;
end
$$;

create or replace function private.leads_before_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    mobiles text[];
    extra text[];
    e text;
    other_numbers text[] := '{}';
    pol jsonb;
    st public.pipeline_stages;
    system_write boolean := auth.uid() is null or current_setting('app.lead_system_write', true) = 'on';
begin
    -- 1. split phones: the Phone box keeps the first mobile, the next goes to Alt, more to extra
    if new.phone is not null and new.phone !~ '^01[3-9][0-9]{8}$' then
        mobiles := public.bd_mobiles(new.phone);
        if cardinality(mobiles) > 0 then
            new.phone := mobiles[1];
            if cardinality(mobiles) > 1 then
                if new.alt_phone is null or btrim(new.alt_phone) = '' then
                    new.alt_phone := mobiles[2];
                    new.extra_phones := new.extra_phones || mobiles[3:];
                else
                    new.extra_phones := new.extra_phones || mobiles[2:];
                end if;
            end if;
        else
            other_numbers := other_numbers || new.phone;
            new.phone := null;
        end if;
    end if;
    -- 2. clean everything
    new.name := regexp_replace(btrim(new.name), '\s+', ' ', 'g');
    if new.name = '' then
        raise exception 'Lead name is required' using errcode = '23514';
    end if;
    new.phone := nullif(public.normalize_bd_phone(new.phone), '');
    new.alt_phone := nullif(public.normalize_bd_phone(new.alt_phone), '');
    new.guardian_phone := nullif(public.normalize_bd_phone(new.guardian_phone), '');
    new.whatsapp_number := public.normalize_wa_number(new.whatsapp_number);
    new.whatsapp_username := nullif(lower(regexp_replace(btrim(coalesce(new.whatsapp_username, '')), '^@', '')), '');
    new.email := nullif(lower(btrim(coalesce(new.email, ''))), '');
    if new.whatsapp_number is not null and new.whatsapp_number !~ '^(01[3-9][0-9]{8}|\+[1-9][0-9]{7,14})$' then
        raise exception 'Not a valid WhatsApp number. Other countries: start with + and the country code.' using errcode = '22023';
    end if;
    if new.whatsapp_username is not null and new.whatsapp_username !~ '^(?=.*[a-z])[a-z0-9._]{3,35}$' then
        raise exception '3–35 letters, numbers, "." or "_".' using errcode = '22023';
    end if;
    extra := '{}';
    foreach e in array coalesce(new.extra_phones, '{}') loop
        e := public.bd_mobile(e);
        if e is not null and e is distinct from new.phone and e is distinct from new.alt_phone and not e = any (extra) then
            extra := extra || e;
        end if;
    end loop;
    new.extra_phones := extra;
    new.extra_phones_text := nullif(array_to_string(extra, ' '), '');
    if cardinality(other_numbers) > 0 then
        new.notes := concat_ws(E'\n\n', new.notes, 'Other number: ' || array_to_string(other_numbers, ', '));
    end if;
    -- a lead from a Facebook form may come with a number that is not one (D325); it asks for a look instead of being lost
    if new.phone is null and new.whatsapp_number is null and new.whatsapp_username is null
        and coalesce(current_setting('app.lead_without_number', true), '') <> 'on'
        and (tg_op = 'INSERT' or old.phone is not null or old.whatsapp_number is not null or old.whatsapp_username is not null) then
        raise exception 'A phone number, WhatsApp number or WhatsApp username is required' using errcode = '23514';
    end if;
    -- 3. hashes for the caller card and call-log matching
    new.phone_hash := case when new.phone is not null then private.sha256_hex(new.phone) end;
    new.alt_phone_hash := case when new.alt_phone is not null then private.sha256_hex(new.alt_phone) end;
    new.extra_phone_hashes := array(select private.sha256_hex(x) from unnest(new.extra_phones) x);
    -- 4. custom values follow the field definitions (§1.10)
    if tg_op = 'INSERT' or new.custom is distinct from old.custom then
        perform private.check_custom_values(new.institution_id, 'lead', new.custom);
    end if;
    -- 5. stage: default, must be this institution's and fit the pipeline course
    if new.stage_id is null then
        select id into new.stage_id from public.pipeline_stages
        where institution_id = new.institution_id and is_active and kind = 'open'
          and (course_ids is null or new.pipeline_course_id = any (course_ids))
        order by (key = 'new') desc, sort_order limit 1;
    end if;
    select * into st from public.pipeline_stages where id = new.stage_id and institution_id = new.institution_id;
    if st.id is null then
        raise exception 'Unknown stage.' using errcode = '22023';
    end if;
    if st.course_ids is not null and new.pipeline_course_id is not null and not new.pipeline_course_id = any (st.course_ids) then
        raise exception 'This stage is not part of the lead''s course pipeline.' using errcode = '22023';
    end if;
    if st.kind <> 'open' then
        new.closed_at := coalesce(case when tg_op = 'UPDATE' and old.stage_id = new.stage_id then old.closed_at end, now());
    else
        new.closed_at := null;
    end if;
    if tg_op = 'INSERT' then
        new.created_by := case when system_write then new.created_by else auth.uid() end;
        new.created_at := now();
        new.version := 1;
    else
        -- 6. what never changes, and the source lock
        if new.created_by is distinct from old.created_by or new.created_at <> old.created_at
           or new.institution_id <> old.institution_id then
            raise exception 'Who added a lead and when cannot change.' using errcode = '42501';
        end if;
        if old.source_id is not null and new.source_id is distinct from old.source_id and not system_write
           and not public.has_permission('leads.edit_all') then
            raise exception 'The original source of a lead cannot be changed' using errcode = '42501';
        end if;
        if (new.deleted_at is distinct from old.deleted_at) and not system_write and not public.has_permission('leads.delete') then
            raise exception 'You do not have permission to delete or restore leads.' using errcode = '42501';
        end if;
        -- a score-only write does not count as a change
        if (to_jsonb(new) - array['score', 'score_reasons', 'score_at', 'updated_at', 'version'])
           is distinct from (to_jsonb(old) - array['score', 'score_reasons', 'score_at', 'updated_at', 'version']) then
            new.updated_at := now();
            new.version := old.version + 1;
        end if;
    end if;
    return new;
end
$$;

-- A lead that comes from outside (Facebook, a Google sheet). v: name, first, last, phone, alt_phone, email, area, guardian_name, guardian_phone.
-- Null when there is no number at all. The same number again adds a line to the lead that is there.
create or replace function private.outside_lead_save(p_inst uuid, p_v jsonb, p_note text, p_source uuid, p_campaign uuid, p_campaign_name text,
    p_course uuid, p_label text, p_ext text, out lead_id uuid, out again boolean)
language plpgsql
security definer
set search_path = ''
as $$
declare
    v jsonb := p_v;
    note text := coalesce(p_note, '');
    raw_phone text := nullif(btrim(p_v ->> 'phone'), '');
    v_phone text;
    v_wa text;
    v_campaign uuid := p_campaign;
begin
    if raw_phone is null then
        return;
    end if;
    v_phone := public.bd_mobile(raw_phone);
    if v_phone is null then
        note := 'Number needs checking: ' || raw_phone || E'\n' || note;
        -- a number of another country can still be written to on WhatsApp
        v_wa := '+' || regexp_replace(regexp_replace(raw_phone, '[^0-9+]', '', 'g'), '^(\+|00)', '');
        if raw_phone !~ '^\s*(\+|00)' or v_wa !~ '^\+[1-9][0-9]{9,14}$' or v_wa like '+880%' then
            v_wa := null;
        end if;
    end if;
    if v ->> 'email' is not null and lower(v ->> 'email') !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
        note := note || 'Email: ' || (v ->> 'email') || E'\n';
        v := v - 'email';
    end if;
    if v ->> 'alt_phone' is not null and public.bd_mobile(v ->> 'alt_phone') is null then
        note := note || 'Phone: ' || (v ->> 'alt_phone') || E'\n';
    end if;
    if v ->> 'guardian_phone' is not null and public.bd_mobile(v ->> 'guardian_phone') is null then
        note := note || 'Guardian: ' || (v ->> 'guardian_phone') || E'\n';
    end if;
    select l.id into lead_id from public.leads l
    where l.institution_id = p_inst and l.deleted_at is null and l.merged_into is null
      and (l.phone = v_phone or l.alt_phone = v_phone or v_phone = any (l.extra_phones) or l.whatsapp_number = v_wa)
    order by l.created_at limit 1;
    again := lead_id is not null;
    if not again then
        if v_campaign is null and btrim(coalesce(p_campaign_name, '')) <> '' then
            select id into v_campaign from public.campaigns
            where institution_id = p_inst and lower(name) = lower(btrim(left(btrim(p_campaign_name), 80))) limit 1;
            if v_campaign is null then
                insert into public.campaigns (institution_id, source_id, name) values (p_inst, p_source, btrim(left(btrim(p_campaign_name), 80)))
                returning id into v_campaign;
            end if;
        end if;
        perform set_config('app.lead_system_write', 'on', true), set_config('app.lead_without_number', 'on', true);
        lead_id := private.lead_insert(p_inst, jsonb_strip_nulls(jsonb_build_object(
            'name', left(coalesce(v ->> 'name', nullif(concat_ws(' ', v ->> 'first', v ->> 'last'), ''), 'New lead'), 120),
            'phone', v_phone, 'whatsapp_number', v_wa, 'alt_phone', public.bd_mobile(v ->> 'alt_phone'), 'email', lower(v ->> 'email'),
            'area', left(v ->> 'area', 120), 'guardian_name', left(v ->> 'guardian_name', 120),
            'guardian_phone', public.bd_mobile(v ->> 'guardian_phone'), 'notes', nullif(left(btrim(note, E'\n'), 5000), ''),
            'campaign_id', v_campaign, 'assignment_method', 'form', 'source_id', p_source)));
        if p_course is not null then
            insert into public.lead_courses (lead_id, course_id, institution_id) values (outside_lead_save.lead_id, p_course, p_inst);
            update public.leads set course_ids = array[p_course], pipeline_course_id = p_course where id = outside_lead_save.lead_id;
        end if;
        perform set_config('app.lead_system_write', 'off', true), set_config('app.lead_without_number', 'off', true);
    end if;
    insert into public.lead_activity (institution_id, lead_id, action, details)
    values (p_inst, outside_lead_save.lead_id, 'api', jsonb_strip_nulls(jsonb_build_object('key', p_label,
        'again', case when again then true end, 'external_id', left(p_ext, 100), 'note', case when again then left(btrim(note, E'\n'), 500) end)));
end
$$;

-- One lead as Facebook gives it: {id, form_id, created_time, campaign_name, ad_name, field_data: [{name, values: []}]}.
create or replace function public.facebook_lead_save(p_page text, p_lead jsonb)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    p private.fb_pages;
    f private.fb_forms;
    q record;
    v jsonb := '{}';
    note text := '';
    v_id uuid;
    again boolean;
begin
    select * into p from private.fb_pages where page_id = p_page and not removing;
    if p.page_id is null then
        return 'unknown';
    end if;
    insert into private.fb_leads (leadgen_id, page_id, tenant_id, form_id) values (p_lead ->> 'id', p.page_id, p.tenant_id, p_lead ->> 'form_id')
    on conflict (leadgen_id) do nothing;
    perform 1 from private.fb_leads where leadgen_id = p_lead ->> 'id' and page_id = p.page_id and status in ('queued', 'failed') for update;
    if not found then
        return 'known';
    end if;
    if not exists (select 1 from public.institutions where id = p.tenant_id and status in ('active', 'trial')) then
        raise exception 'This institution is not active.' using errcode = 'P0001';
    end if;
    select * into f from private.fb_forms where form_id = p_lead ->> 'form_id' and page_id = p.page_id;
    if f.form_id is not null and not f.is_on then
        update private.fb_leads set status = 'skipped', form_id = f.form_id, error = null where leadgen_id = p_lead ->> 'id';
        return 'skipped';
    end if;
    -- each answer goes to its field; what has no field becomes a line of the note
    for q in
        select x ->> 'name' as key, left(btrim((select string_agg(y, ', ') from jsonb_array_elements_text(x -> 'values') y)), 500) as answer,
            coalesce(f.map ->> (x ->> 'name'), case lower(x ->> 'name')
                when 'full_name' then 'name' when 'phone_number' then 'phone' when 'phone' then 'phone' when 'email' then 'email'
                when 'city' then 'area' when 'first_name' then 'first' when 'last_name' then 'last' else 'note' end) as field,
            (select s ->> 'label' from jsonb_array_elements(f.questions) s where s ->> 'key' = x ->> 'name' limit 1) as label
        from jsonb_array_elements(p_lead -> 'field_data') x
    loop
        continue when q.answer is null or q.answer = '' or q.field = 'skip';
        if q.field = 'note' or v ? q.field then
            note := note || left(coalesce(q.label, replace(q.key, '_', ' ')), 200) || ': ' || q.answer || E'\n';
        else
            v := v || jsonb_build_object(q.field, q.answer);
        end if;
    end loop;
    select x.lead_id, x.again into v_id, again from private.outside_lead_save(p.tenant_id, v, note,
        (select id from public.lead_sources where institution_id = p.tenant_id and key = 'facebook'), f.campaign_id, p_lead ->> 'campaign_name',
        f.course_id, 'Facebook · ' || coalesce(f.name, p.name), p_lead ->> 'id') x;
    if v_id is null then
        -- a lead needs a number to be called; staff see the count next to the Page
        update private.fb_leads set status = 'failed', error = 'The form has no phone number.', form_id = f.form_id
        where leadgen_id = p_lead ->> 'id';
        return 'no_phone';
    end if;
    update private.fb_leads set status = 'done', lead_id = v_id, error = null, form_id = p_lead ->> 'form_id' where leadgen_id = p_lead ->> 'id';
    update private.fb_pages set last_lead_at = now() where page_id = p.page_id;
    return case when again then 'again' else 'new' end;
end
$$;

revoke execute on function private.outside_lead_save(uuid, jsonb, text, uuid, uuid, text, uuid, text, text) from public, anon, authenticated;
revoke execute on function private.fb_kick(boolean), private.fb_admin(), private.fb_broken(text, text) from public, anon, authenticated;
revoke execute on function public.facebook_get(), public.facebook_connect_start(), public.facebook_connect_code(text),
    public.facebook_page_connect(text, text), public.facebook_page_do(text, text), public.facebook_form_save(text, jsonb) from public, anon;
grant execute on function public.facebook_get(), public.facebook_connect_start(), public.facebook_connect_code(text),
    public.facebook_page_connect(text, text), public.facebook_page_do(text, text), public.facebook_form_save(text, jsonb) to authenticated;
revoke execute on function public.facebook_connect_open(text), public.facebook_connect_back(text, jsonb), public.facebook_events(jsonb),
    public.facebook_claim(), public.facebook_page_done(text, text, text, boolean, jsonb), public.facebook_lead_failed(text, text, boolean),
    public.facebook_lead_save(text, jsonb) from public, anon, authenticated;
grant execute on function public.facebook_connect_open(text), public.facebook_connect_back(text, jsonb), public.facebook_events(jsonb),
    public.facebook_claim(), public.facebook_page_done(text, text, text, boolean, jsonb), public.facebook_lead_failed(text, text, boolean),
    public.facebook_lead_save(text, jsonb) to service_role;
