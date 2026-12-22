-- D314: email through an SMTP account, files with an email, and an email to many leads (§5.6).

alter table public.email_providers drop constraint email_providers_kind_check;
alter table public.email_providers add constraint email_providers_kind_check check (kind in ('resend', 'sendgrid', 'postmark', 'smtp'));
alter table public.email_providers add column smtp_host text check (length(smtp_host) <= 200);
alter table public.email_providers add column smtp_port integer check (smtp_port in (465, 2465));
alter table public.email_providers add column smtp_user text check (length(smtp_user) <= 200);
alter table public.email_providers add constraint email_providers_smtp check (kind <> 'smtp' or (smtp_host is not null and smtp_port is not null and smtp_user is not null));

-- ---------------------------------------------------------------------------
-- Files to send: picked on the phone, kept in the private bucket email-files as <institution>/<random>.
-- ---------------------------------------------------------------------------

create table public.email_files (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    name text not null check (length(btrim(name)) between 1 and 120 and name !~ '[[:cntrl:]/\\"]'),
    mime text not null check (mime in ('image/jpeg', 'image/png', 'image/webp', 'application/pdf',
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')),
    size_bytes integer not null check (size_bytes between 1 and 10485760),
    storage_path text not null unique,
    created_by uuid references auth.users (id) on delete set null default auth.uid(),
    created_at timestamptz not null default now()
);
create index email_files_inst_idx on public.email_files (institution_id, created_at desc);
alter table public.email_files enable row level security;
revoke all on public.email_files from public, anon, authenticated;

create or replace function public.email_file_path_ok(p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(public.email_can_send() and public.can_write()
        and split_part(p_name, '/', 1) = public.current_institution_id()::text
        and p_name ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}$', false)
$$;

do $$
begin
    if to_regclass('storage.buckets') is not null then
        insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
        values ('email-files', 'email-files', false, 10485760,
            array['image/jpeg', 'image/png', 'image/webp', 'application/pdf',
                'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
                'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'])
        on conflict (id) do nothing;
        execute $p$
            create policy email_files_write on storage.objects for insert to authenticated
            with check (bucket_id = 'email-files' and (select public.email_file_path_ok(name)))
        $p$;
    end if;
end
$$;

-- Records a file the app just put in the bucket.
create or replace function public.email_file_add(p_name text, p_mime text, p_size integer, p_path text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    fid uuid;
begin
    if not public.email_file_path_ok(p_path) then
        raise exception 'Email is off, or the file is not in this institution''s folder.' using errcode = '42501';
    end if;
    if p_size > 10485760 then
        raise exception 'A file can be up to 10 MB.' using errcode = '22023';
    end if;
    insert into public.email_files (institution_id, name, mime, size_bytes, storage_path)
    values (public.current_institution_id(), left(btrim(regexp_replace(p_name, '[[:cntrl:]/\\"]+', ' ', 'g')), 120), p_mime, p_size, p_path)
    returning id into fid;
    return fid;
end
$$;

-- The files of one email: at most 5, together at most 10 MB.
create or replace function private.email_files_pick(p_institution_id uuid, p_files jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    a uuid[] := array(select distinct x::uuid from jsonb_array_elements_text(case when jsonb_typeof(p_files) = 'array' then p_files else '[]' end) x);
    picked jsonb;
    total bigint;
begin
    if cardinality(a) = 0 then
        return '[]';
    end if;
    select coalesce(jsonb_agg(jsonb_build_object('bucket', 'email-files', 'path', e.storage_path, 'name', e.name, 'mime', e.mime,
            'size', e.size_bytes) order by e.name), '[]'), coalesce(sum(e.size_bytes), 0)
    into picked, total
    from public.email_files e where e.institution_id = p_institution_id and e.id = any (a);
    if jsonb_array_length(picked) <> cardinality(a) then
        raise exception 'A file is no longer there. Pick it again.' using errcode = 'P0002';
    end if;
    if jsonb_array_length(picked) > 5 or total > 10485760 then
        raise exception 'At most 5 files, together up to 10 MB.' using errcode = '22023';
    end if;
    return picked;
end
$$;

-- ---------------------------------------------------------------------------
-- An email to many leads
-- ---------------------------------------------------------------------------

create table public.email_batches (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    group_key text not null check (group_key in ('active', 'not_now', 'admitted')),
    filter_label text check (length(filter_label) <= 200),
    subject text not null check (length(subject) between 1 and 150),
    body text not null check (length(body) between 1 and 20000),
    category text not null default 'other',
    attachments jsonb not null default '[]',
    total integer not null default 0,
    cancelled_at timestamptz,
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now()
);
create index email_batches_inst_idx on public.email_batches (institution_id, created_at desc);
alter table public.email_batches enable row level security;
revoke all on public.email_batches from public, anon, authenticated;

alter table public.email_messages add column batch_id uuid references public.email_batches (id) on delete set null;
alter table public.email_messages add column attachments jsonb not null default '[]';
-- sent by the Edge Function email-worker; worker_at: when it took the email
alter table public.email_messages add column via_worker boolean not null default false;
alter table public.email_messages add column worker_at timestamptz;
create index email_messages_batch_idx on public.email_messages (batch_id, status) where batch_id is not null;
create index email_messages_worker_idx on public.email_messages (id) where status = 'sending' and via_worker;

insert into public.permissions (key, group_key, label_en, label_bn, owner_only, platform_only) values
    ('email.bulk', 'config', 'Email to many leads', 'একসঙ্গে অনেক লিডকে ইমেইল', false, false)
on conflict (key) do nothing;
update public.roles set permissions = permissions || array['email.bulk']
where key = 'admin' and not ('email.bulk' = any (permissions));

create or replace function private.roles_email_bulk_default()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.key = 'admin' and not ('email.bulk' = any (new.permissions)) then
        new.permissions := new.permissions || array['email.bulk'];
    end if;
    return new;
end
$$;
create trigger roles_email_bulk_default before insert on public.roles
    for each row execute function private.roles_email_bulk_default();

create or replace function public.email_bulk_can()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select public.email_can_send() and public.has_permission('email.bulk')
$$;

create or replace function private.email_need_bulk()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.email_bulk_can() then
        raise exception 'Email is off, or you are not allowed to email many leads.' using errcode = '42501';
    end if;
    return public.current_institution_id();
end
$$;

-- Why an address may not get a promotional (or, for admitted students, admission) email now; null = it may.
create or replace function private.email_gate_peek(p_institution_id uuid, p_email text, p_class text)
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    pt uuid;
    g jsonb;
begin
    if exists (select 1 from public.email_suppressions s where s.institution_id = p_institution_id and s.email = p_email
               and (s.until is null or s.until > now())) then
        return 'bounced';
    end if;
    pt := private.contact_point(p_institution_id, 'email', p_email, false);
    if pt is null then
        if p_class = 'promotional'
           and coalesce((private.setting(p_institution_id, 'messaging_policy') -> 'promo_requires_opt_in' ->> 'email')::boolean, false) then
            return 'no_consent';
        end if;
        return null;
    end if;
    g := private.can_message(p_institution_id, pt, 'email', p_class, now());
    return case when coalesce((g ->> 'allow')::boolean, false) then null else coalesce(g ->> 'reason', 'blocked') end;
end
$$;

-- Fee, admission, papers and visit emails are transactional only for the admitted; to others they are promotional.
create or replace function private.email_bulk_category(p jsonb)
returns text
language sql
immutable
set search_path = ''
as $$
    select case when private.email_class(c) = 'transactional' and coalesce(p ->> 'group', 'active') <> 'admitted' then 'other' else c end
    from (select coalesce(nullif(left(p ->> 'category', 40), ''), 'other') as c) x
$$;

-- The same people as the SMS Center (group, search, filters, picked ones), with their email address.
create or replace function private.email_lead_rows(p_institution_id uuid, p jsonb)
returns table (lead_id uuid, name text, email text, visible boolean, in_group boolean, created_at timestamptz, stopped text,
    course text, stage text, student_ref text, fee_due numeric, owner text, owner_phone text)
language sql
volatile
security definer
set search_path = ''
as $$
    select r.lead_id, r.name, e.email, r.visible, r.in_group, r.created_at,
        case when r.visible and r.in_group and e.email is not null
             then private.email_gate_peek(p_institution_id, e.email, private.email_class(private.email_bulk_category(p))) end,
        r.course, r.stage, r.student_ref, r.fee_due, r.owner, r.owner_phone
    from private.sms_lead_rows(p_institution_id, p) r
    join public.leads l on l.id = r.lead_id
    cross join lateral (select private.email_norm(l.email) as email) e
$$;

create or replace function private.email_sent_today(p_institution_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
    select count(*)::int from public.email_messages m
    where m.institution_id = p_institution_id and not m.is_test and m.status in ('queued', 'sending', 'sent')
      and m.created_at >= date_trunc('day', now() at time zone private.inst_tz(p_institution_id)) at time zone private.inst_tz(p_institution_id)
$$;

create or replace function public.lead_email_preview(p jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    inst uuid := private.email_need_bulk();
    cap integer := coalesce((private.email_cfg(inst) ->> 'daily_cap')::int, 500);
    used integer := private.email_sent_today(inst);
    r jsonb;
begin
    with allr as materialized (select * from private.email_lead_rows(inst, p)),
    g as (select * from allr where visible and in_group and email is not null),
    ok as (select * from g where stopped is null),
    pick as (select distinct on (email) * from ok order by email, created_at desc)
    select jsonb_build_object(
        'selected', (select count(*) from allr where visible),
        'other_group', (select count(*) from allr where visible and not in_group),
        'no_email', (select count(*) from allr where visible and in_group and email is null),
        'same_email', (select count(*) from ok) - (select count(*) from pick),
        'stopped', (select count(*) from g where stopped is not null),
        'will_get', (select count(*) from pick),
        'left_today', greatest(cap - used, 0),
        'daily_cap', cap,
        'first', (select jsonb_build_object('lead_id', lead_id, 'name', name, 'email', email,
                'subject', private.sms_fill(coalesce(p ->> 'subject', ''), name, course, stage, student_ref, fee_due, owner, owner_phone),
                'body', private.sms_fill(coalesce(p ->> 'body', ''), name, course, stage, student_ref, fee_due, owner, owner_phone))
            from pick order by created_at desc limit 1),
        'names', (select coalesce(jsonb_agg(jsonb_build_object('lead_id', lead_id, 'name', name, 'email', email) order by created_at desc), '[]')
            from (select * from pick order by created_at desc limit 50) x)
    ) into r;
    return r;
end
$$;

-- Queues one email per address. Over the daily limit the rest goes on the following days.
create or replace function public.lead_email_bulk_send(p jsonb)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    inst uuid := private.email_need_bulk();
    cap integer := coalesce((private.email_cfg(inst) ->> 'daily_cap')::int, 500);
    used integer := private.email_sent_today(inst);
    tomorrow timestamptz := (date_trunc('day', now() at time zone private.inst_tz(inst)) + interval '1 day') at time zone private.inst_tz(inst);
    v_subject text := btrim(coalesce(p ->> 'subject', ''));
    v_body text := btrim(coalesce(p ->> 'body', ''));
    v_cat text := private.email_bulk_category(p);
    v_prov uuid := private.email_ready(inst);
    files jsonb;
    bid uuid;
    rec record;
    gate jsonb;
    wait timestamptz;
    day_no integer;
    n integer := 0;
    skipped integer := 0;
begin
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    if length(v_subject) not between 1 and 150 or length(v_body) not between 1 and 20000 then
        raise exception 'Write a subject of up to 150 letters and a message of up to 20,000.' using errcode = '22023';
    end if;
    files := private.email_files_pick(inst, p -> 'files');
    insert into public.email_batches (institution_id, group_key, filter_label, subject, body, category, attachments, created_by)
    values (inst, coalesce(p ->> 'group', 'active'), nullif(left(btrim(p ->> 'filter_label'), 200), ''), v_subject, v_body, v_cat, files, auth.uid())
    returning id into bid;
    for rec in
        select distinct on (r.email) r.* from private.email_lead_rows(inst, p) r
        where r.visible and r.in_group and r.email is not null and r.stopped is null
        order by r.email, r.created_at desc
    loop
        day_no := (used + n) / cap;
        gate := private.message_reserve(inst, private.contact_point(inst, 'email', rec.email, true), 'email', private.email_class(v_cat), 'api',
            'email_batch:' || bid, 'email', case when day_no = 0 then now() else tomorrow + make_interval(days => day_no - 1) end);
        if not coalesce((gate ->> 'allow')::boolean, false) then
            skipped := skipped + 1;
            continue;
        end if;
        wait := nullif(gate ->> 'not_before', '')::timestamptz;
        if day_no > 0 then
            wait := greatest(wait, tomorrow + make_interval(days => day_no - 1));
        end if;
        insert into public.email_messages (institution_id, lead_id, batch_id, provider_id, category, to_email, subject, body, attachments,
            ledger_id, not_before, created_by)
        values (inst, rec.lead_id, bid, v_prov, v_cat, rec.email,
            left(private.sms_fill(v_subject, rec.name, rec.course, rec.stage, rec.student_ref, rec.fee_due, rec.owner, rec.owner_phone), 150),
            left(private.sms_fill(v_body, rec.name, rec.course, rec.stage, rec.student_ref, rec.fee_due, rec.owner, rec.owner_phone), 20000),
            files, (gate ->> 'ledger_id')::bigint, wait, auth.uid());
        n := n + 1;
    end loop;
    if n = 0 then
        raise exception 'Nobody here can get an email (no address, not in this group, or asked for no emails).' using errcode = '22023';
    end if;
    update public.email_batches set total = n where id = bid;
    perform private.audit(inst, 'email.batch', 'email_batch', bid::text, null,
        jsonb_build_object('group', p ->> 'group', 'queued', n, 'files', jsonb_array_length(files)));
    return jsonb_build_object('batch_id', bid, 'queued', n, 'skipped', skipped);
end
$$;

create or replace function private.email_batch_json(b public.email_batches)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', b.id, 'group', b.group_key, 'filter_label', b.filter_label, 'subject', b.subject, 'body', left(b.body, 2000),
        'files', (select coalesce(jsonb_agg(f ->> 'name'), '[]') from jsonb_array_elements(b.attachments) f),
        'total', b.total, 'by', private.person_name(b.created_by), 'at', b.created_at, 'stopped', b.cancelled_at is not null,
        'sent', count(*) filter (where m.status = 'sent'), 'failed', count(*) filter (where m.status = 'failed'),
        'cancelled', count(*) filter (where m.status = 'cancelled'), 'waiting', count(*) filter (where m.status in ('queued', 'sending')))
    from public.email_messages m where m.batch_id = b.id
$$;

-- My own, or everybody's for an admin.
create or replace function private.email_batch_get(p_batch uuid)
returns public.email_batches
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    b public.email_batches;
begin
    select * into b from public.email_batches where id = p_batch and institution_id = public.current_institution_id();
    if b.id is null or not public.is_active_member()
       or not (public.has_permission('settings.manage') or (b.created_by = auth.uid() and public.has_permission('email.bulk'))) then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    return b;
end
$$;

create or replace function public.email_batches_list(p_limit integer default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    admin boolean := public.has_permission('settings.manage');
begin
    if not public.is_active_member() or not (admin or public.has_permission('email.bulk')) then
        raise exception 'You are not allowed to email many leads.' using errcode = '42501';
    end if;
    return (select coalesce(jsonb_agg(private.email_batch_json(b) order by b.created_at desc), '[]')
        from (select * from public.email_batches b where b.institution_id = inst and (admin or b.created_by = auth.uid())
              order by b.created_at desc limit least(greatest(coalesce(p_limit, 50), 1), 200)) b);
end
$$;

create or replace function public.email_batch_detail(p_batch uuid, p_status text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    b public.email_batches := private.email_batch_get(p_batch);
begin
    return private.email_batch_json(b) || jsonb_build_object('rows', (
        select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'lead_id', m.lead_id, 'name', (select l.name from public.leads l where l.id = m.lead_id),
            'email', m.to_email, 'status', m.status, 'error', m.error, 'at', coalesce(m.done_at, m.created_at), 'not_before', m.not_before)
            order by m.id), '[]')
        from (select * from public.email_messages m where m.batch_id = b.id
              and (p_status is null or m.status = p_status or (p_status = 'waiting' and m.status in ('queued', 'sending')))
              order by m.id limit 1000) m));
end
$$;

create or replace function public.email_batch_cancel(p_batch uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    b public.email_batches := private.email_batch_get(p_batch);
    n integer;
begin
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    update public.email_messages set status = 'cancelled', done_at = now(), error = 'Stopped.' where batch_id = b.id and status = 'queued';
    get diagnostics n = row_count;
    update public.email_batches set cancelled_at = coalesce(cancelled_at, now()) where id = b.id;
    perform private.audit(b.institution_id, 'email.batch_cancel', 'email_batch', b.id::text, null, jsonb_build_object('stopped', n));
    return n;
end
$$;

-- ---------------------------------------------------------------------------
-- Sending
-- ---------------------------------------------------------------------------

create or replace function private.email_kick()
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    url text;
    secret text;
begin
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
                 headers := jsonb_build_object(''content-type'', ''application/json'', ''x-email-secret'', $2),
                 timeout_milliseconds := 5000)'
        using rtrim(url, '/') || '/functions/v1/email-worker', secret;
    return 'kicked';
end
$$;

-- The request for one email: a web API call, or what an SMTP sender needs. It carries the key, so only for sending it.
create or replace function private.email_request(p_message bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    m public.email_messages;
    prov public.email_providers;
    v_key text;
    cfg jsonb;
    footer text;
    host text := (select value from private.platform_config where key = 'web_host');
    unsub text;
    html text;
    from_text text;
    url text;
    headers jsonb;
    body jsonb;
begin
    select * into m from public.email_messages where id = p_message;
    select * into prov from public.email_providers where id = coalesce(m.provider_id, private.email_ready(m.institution_id));
    select api_key into v_key from private.email_provider_keys where provider_id = prov.id;
    if prov.id is null or v_key is null then
        return null;
    end if;
    cfg := private.email_cfg(m.institution_id);
    -- every non-transactional email carries an unsubscribe link (§5.6.7)
    if private.email_class(m.category) = 'promotional' and host is not null then
        unsub := 'https://' || host || '/i/' || (select slug from public.institutions where id = m.institution_id) || '/stop/'
            || (select optout_token from public.contact_points c where c.id = private.contact_point(m.institution_id, 'email', m.to_email, true));
    end if;
    footer := (select replace(replace(i.name, '<', '&lt;'), '>', '&gt;') from public.institutions i where i.id = m.institution_id)
        || case when unsub is not null then ' · <a href="' || unsub || '">Unsubscribe / আর চাই না</a>' else '' end;
    html := private.email_html(m.body, cfg ->> 'signature', footer);
    from_text := prov.from_name || ' <' || prov.from_address || '>';
    if prov.kind = 'smtp' then
        return jsonb_build_object('kind', 'smtp', 'host', prov.smtp_host, 'port', prov.smtp_port, 'user', prov.smtp_user, 'password', v_key,
            'mail', jsonb_strip_nulls(jsonb_build_object('from', jsonb_build_object('name', prov.from_name, 'address', prov.from_address),
                'to', m.to_email, 'cc', m.cc_email, 'reply_to', prov.reply_to, 'subject', m.subject, 'text', m.body, 'html', html,
                'unsubscribe', unsub)));
    elsif prov.kind = 'resend' then
        url := 'https://api.resend.com/emails';
        headers := jsonb_build_object('Authorization', 'Bearer ' || v_key, 'Content-Type', 'application/json');
        body := jsonb_strip_nulls(jsonb_build_object('from', from_text, 'to', jsonb_build_array(m.to_email),
            'cc', case when m.cc_email is not null then jsonb_build_array(m.cc_email) end, 'subject', m.subject, 'html', html,
            'text', m.body, 'reply_to', prov.reply_to,
            'headers', case when unsub is not null then jsonb_build_object('List-Unsubscribe', '<' || unsub || '>',
                'List-Unsubscribe-Post', 'List-Unsubscribe=One-Click') end));
    elsif prov.kind = 'sendgrid' then
        url := 'https://api.sendgrid.com/v3/mail/send';
        headers := jsonb_build_object('Authorization', 'Bearer ' || v_key, 'Content-Type', 'application/json');
        body := jsonb_strip_nulls(jsonb_build_object(
            'personalizations', jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('to', jsonb_build_array(jsonb_build_object('email', m.to_email)),
                'cc', case when m.cc_email is not null then jsonb_build_array(jsonb_build_object('email', m.cc_email)) end))),
            'from', jsonb_build_object('email', prov.from_address, 'name', prov.from_name),
            'reply_to', case when prov.reply_to is not null then jsonb_build_object('email', prov.reply_to) end,
            'subject', m.subject,
            'content', jsonb_build_array(jsonb_build_object('type', 'text/plain', 'value', m.body), jsonb_build_object('type', 'text/html', 'value', html)),
            'headers', case when unsub is not null then jsonb_build_object('List-Unsubscribe', '<' || unsub || '>',
                'List-Unsubscribe-Post', 'List-Unsubscribe=One-Click') end));
    else
        url := 'https://api.postmarkapp.com/email';
        headers := jsonb_build_object('X-Postmark-Server-Token', v_key, 'Accept', 'application/json', 'Content-Type', 'application/json');
        body := jsonb_strip_nulls(jsonb_build_object('From', from_text, 'To', m.to_email, 'Cc', m.cc_email, 'Subject', m.subject,
            'HtmlBody', html, 'TextBody', m.body, 'ReplyTo', prov.reply_to,
            'MessageStream', case when private.email_class(m.category) = 'promotional' then 'broadcast' else 'outbound' end,
            'Headers', case when unsub is not null then jsonb_build_array(jsonb_build_object('Name', 'List-Unsubscribe', 'Value', '<' || unsub || '>'),
                jsonb_build_object('Name', 'List-Unsubscribe-Post', 'Value', 'List-Unsubscribe=One-Click')) end));
    end if;
    return jsonb_build_object('kind', prov.kind, 'url', url, 'headers', headers, 'body', body);
end
$$;

-- What came of one try. A busy service (429 / 5xx / time-out) is tried again after 1, 5 and 30 minutes.
create or replace function private.email_finish(
    p_message bigint, p_status integer, p_content text, p_error text, p_timed_out boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    m public.email_messages;
    problem text := private.email_problem(p_status, p_content, p_error, p_timed_out);
    pid text;
begin
    select * into m from public.email_messages where id = p_message and status = 'sending' for update;
    if m.id is null then
        return;
    end if;
    begin
        pid := coalesce(p_content::jsonb ->> 'id', p_content::jsonb ->> 'MessageID');
    exception when others then
        pid := null;
    end;
    if problem is not null and (p_status = 429 or p_status >= 500 or coalesce(p_timed_out, false)) and m.tries < 4 then
        update public.email_messages set status = 'queued', request_id = null, error = problem, http_status = p_status,
            not_before = now() + case m.tries when 1 then interval '1 minute' when 2 then interval '5 minutes' else interval '30 minutes' end
        where id = m.id;
    else
        update public.email_messages set status = case when problem is null then 'sent' else 'failed' end,
            http_status = p_status, response = left(regexp_replace(coalesce(p_content, ''), '\s+', ' ', 'g'), 1000),
            provider_message_id = left(pid, 200), error = problem,
            sent_at = case when problem is null then now() end, done_at = now()
        where id = m.id;
    end if;
end
$$;

create or replace function private.email_dispatch(p_message bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    m public.email_messages;
    gate jsonb;
    req jsonb;
    first_one boolean;
    rid bigint;
begin
    select * into m from public.email_messages where id = p_message and status = 'queued';
    if m.id is null then
        return;
    end if;
    req := private.email_request(m.id);
    if req is null then
        update public.email_messages set status = 'failed', done_at = now(), error = 'No email account in use.' where id = m.id;
        return;
    end if;
    if m.ledger_id is not null then
        gate := private.message_recheck(m.ledger_id);
        if not coalesce((gate ->> 'allow')::boolean, false) then
            update public.email_messages set status = 'cancelled', done_at = now(), error = 'Not sent: this address asked not to get these emails.'
            where id = m.id;
            return;
        end if;
    end if;
    -- SMTP and files are more than the database can send: the Edge Function email-worker takes those (D314)
    if req ->> 'kind' = 'smtp' or m.attachments <> '[]' then
        first_one := not exists (select 1 from public.email_messages where status = 'sending' and via_worker and worker_at is null);
        update public.email_messages set status = 'sending', via_worker = true, worker_at = null, request_id = null, tries = tries + 1,
            done_at = now()
        where id = m.id;
        if first_one then
            perform private.email_kick();
        end if;
        return;
    end if;
    rid := private.web_post_json(req ->> 'url', req -> 'headers', req -> 'body', 20000);
    if rid is null then
        update public.email_messages set status = 'failed', tries = tries + 1, done_at = now(),
            error = 'This server can''t make web requests (pg_net is off).'
        where id = m.id;
        return;
    end if;
    update public.email_messages set status = 'sending', request_id = rid, tries = tries + 1, done_at = now() where id = m.id;
end
$$;

create or replace function private.email_read_answers()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    m record;
    r record;
    n integer := 0;
begin
    for m in select id, request_id, tries from public.email_messages where status = 'sending' and request_id is not null loop
        select * into r from private.web_answer(m.request_id) a;
        if not found then
            continue;
        end if;
        perform private.email_finish(m.id, r.status_code, r.content, r.error_msg, r.timed_out);
        n := n + 1;
    end loop;
    update public.email_messages set status = 'failed', error = 'No answer from the email service.', done_at = now()
    where status = 'sending' and done_at < now() - interval '15 minutes';
    return n;
end
$$;

create or replace function private.email_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    i uuid;
    mid bigint;
    n integer := 0;
begin
    if not exists (select 1 from public.email_messages where status in ('queued', 'sending')) then
        return 0;
    end if;
    perform private.email_read_answers();
    for i in select distinct institution_id from public.email_messages where status = 'queued' loop
        if not coalesce((private.email_cfg(i) ->> 'enabled')::boolean, false) or private.email_ready(i) is null then
            continue;
        end if;
        for mid in
            select id from public.email_messages
            where institution_id = i and status = 'queued' and (not_before is null or not_before <= now())
            order by id
            limit coalesce((private.email_cfg(i) ->> 'per_minute')::int, 60)
            for update skip locked
        loop
            perform private.email_dispatch(mid);
            n := n + 1;
        end loop;
    end loop;
    -- a wake-up call that got lost is made again
    if exists (select 1 from public.email_messages where status = 'sending' and via_worker and worker_at is null) then
        perform private.email_kick();
    end if;
    return n;
end
$$;

create or replace function public.email_admin_get()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.email_admin();
begin
    return jsonb_build_object(
        'settings', private.email_cfg(inst),
        'module_on', private.module_enabled(inst, 'email'),
        'pg_net', private.web_ready(),
        'unsubscribe_link', exists (select 1 from private.platform_config where key = 'web_host'),
        'providers', coalesce((
            select jsonb_agg(jsonb_build_object('id', p.id, 'kind', p.kind, 'from_name', p.from_name, 'from_address', p.from_address,
                    'reply_to', p.reply_to, 'is_active', p.is_active,
                    'smtp_host', p.smtp_host, 'smtp_port', p.smtp_port, 'smtp_user', p.smtp_user,
                    'key_set', exists (select 1 from private.email_provider_keys k where k.provider_id = p.id), 'key_hint', p.key_hint)
                order by p.created_at)
            from public.email_providers p where p.institution_id = inst), '[]'),
        'suppressed', coalesce((
            select jsonb_agg(jsonb_build_object('email', s.email, 'reason', s.reason, 'until', s.until, 'at', s.created_at)
                order by s.created_at desc)
            from (select * from public.email_suppressions s where s.institution_id = inst order by s.created_at desc limit 200) s), '[]'),
        'sent_today', (select count(*) from public.email_messages m where m.institution_id = inst and m.status in ('sent', 'sending', 'queued')
            and m.created_at >= (date_trunc('day', now() at time zone private.inst_tz(inst)) at time zone private.inst_tz(inst))));
end
$$;

create or replace function public.email_provider_save(p_id uuid, p jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.email_admin();
    v_kind text := coalesce(p ->> 'kind', 'resend');
    v_name text := btrim(coalesce(p ->> 'from_name', ''));
    v_from text := private.email_norm(p ->> 'from_address');
    v_reply text := nullif(btrim(coalesce(p ->> 'reply_to', '')), '');
    v_key text := nullif(btrim(coalesce(p ->> 'api_key', '')), '');
    v_active boolean := coalesce((p ->> 'is_active')::boolean, false);
    v_host text := lower(btrim(coalesce(p ->> 'smtp_host', '')));
    v_port integer := case when (p ->> 'smtp_port') ~ '^[0-9]{1,5}$' then (p ->> 'smtp_port')::int else 465 end;
    v_user text := btrim(coalesce(p ->> 'smtp_user', ''));
    rid uuid;
begin
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    if v_kind not in ('resend', 'sendgrid', 'postmark', 'smtp') then
        raise exception 'Choose Resend, SendGrid, Postmark or SMTP.' using errcode = '22023';
    end if;
    if v_name = '' or length(v_name) > 60 or v_name ~ '[<>"]' then
        raise exception 'Type a From name of up to 60 letters, without < > or ".' using errcode = '22023';
    end if;
    if v_from is null then
        raise exception 'Type a valid From address.' using errcode = '22023';
    end if;
    if v_reply is not null and private.email_norm(v_reply) is null then
        raise exception 'Type a valid Reply-To address.' using errcode = '22023';
    end if;
    if v_kind = 'smtp' then
        if v_host !~ '^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z][a-z0-9-]*[a-z0-9]$' or v_host ~ '\.(local|localhost|internal|lan)$' or length(v_host) > 200 then
            raise exception 'Type the mail server''s name, like smtp.gmail.com.' using errcode = '22023';
        end if;
        if v_port not in (465, 2465) then
            raise exception 'Use port 465 (SSL). This server cannot use ports 25 and 587.' using errcode = '22023';
        end if;
        if length(v_user) not between 1 and 200 then
            raise exception 'Type the user name of the mail account.' using errcode = '22023';
        end if;
        -- a saved password must never go to another server or account
        if v_key is null and exists (select 1 from public.email_providers e where e.id = p_id and e.institution_id = inst
                and (e.kind <> 'smtp' or e.smtp_host is distinct from v_host or e.smtp_user is distinct from v_user)) then
            raise exception 'Type the password again: the server or the user name changed.' using errcode = '22023';
        end if;
    else
        v_host := null;
        v_port := null;
        v_user := null;
        if v_key is null and exists (select 1 from public.email_providers e where e.id = p_id and e.institution_id = inst and e.kind <> v_kind) then
            raise exception 'Type the key of the new email service.' using errcode = '22023';
        end if;
    end if;
    if v_active then
        update public.email_providers set is_active = false, updated_at = now()
        where institution_id = inst and is_active and id is distinct from p_id;
    end if;
    if p_id is null then
        insert into public.email_providers (institution_id, kind, from_name, from_address, reply_to, is_active, smtp_host, smtp_port, smtp_user)
        values (inst, v_kind, v_name, v_from, private.email_norm(v_reply), v_active, v_host, v_port, v_user)
        returning id into rid;
    else
        update public.email_providers set kind = v_kind, from_name = v_name, from_address = v_from, reply_to = private.email_norm(v_reply),
            is_active = v_active, smtp_host = v_host, smtp_port = v_port, smtp_user = v_user, updated_at = now()
        where id = p_id and institution_id = inst
        returning id into rid;
        if rid is null then
            raise exception 'Email account not found.' using errcode = 'P0002';
        end if;
    end if;
    if v_key is not null then
        insert into private.email_provider_keys (provider_id, api_key) values (rid, v_key)
        on conflict (provider_id) do update set api_key = excluded.api_key;
        update public.email_providers set key_hint = case when v_kind = 'smtp' then '••••' else '••••' || right(v_key, 4) end where id = rid;
    end if;
    perform private.audit(inst, 'email.provider_saved', 'email_providers', rid::text, null,
        jsonb_build_object('kind', v_kind, 'from', v_from, 'smtp_host', v_host, 'active', v_active, 'key_changed', v_key is not null));
    return rid;
end
$$;

create or replace function public.email_send(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    cfg jsonb := private.email_cfg(public.current_institution_id());
    prov uuid := private.email_ready(public.current_institution_id());
    l public.leads;
    t public.message_templates;
    v_to text;
    v_cc text;
    v_subject text := btrim(coalesce(p ->> 'subject', ''));
    v_body text := btrim(coalesce(p ->> 'body', ''));
    v_cat text;
    pt uuid;
    gate jsonb;
    wait timestamptz;
    today_start timestamptz;
    mid bigint;
    files jsonb;
begin
    if not public.email_can_send() then
        raise exception 'Email is off for this institution. An admin sets it in Settings → Email.' using errcode = '42501';
    end if;
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    select * into l from public.leads where id = nullif(p ->> 'lead_id', '')::uuid and institution_id = inst;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
       or not public.can_edit_lead(inst, l.assigned_to) then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    if nullif(p ->> 'template_id', '') is not null then
        select * into t from public.message_templates
        where id = (p ->> 'template_id')::uuid and institution_id = inst and is_active and 'email' = any (channels)
          and (is_shared or owner_id = auth.uid());
        if t.id is null then
            raise exception 'Choose an email template.' using errcode = '22023';
        end if;
    elsif not coalesce((cfg ->> 'free_text')::boolean, true) and not public.has_permission('settings.manage') then
        raise exception 'Choose a template; writing without one is off.' using errcode = '22023';
    end if;
    files := private.email_files_pick(inst, p -> 'files');
    v_to := private.email_norm(coalesce(nullif(p ->> 'to', ''), l.email));
    if v_to is null then
        raise exception 'Add a recipient.' using errcode = '22023';
    end if;
    if v_subject = '' then
        raise exception 'The subject is empty.' using errcode = '22023';
    end if;
    if length(v_subject) > 150 or length(v_body) not between 1 and 20000 then
        raise exception 'Keep the subject to 150 letters and the message to 20,000.' using errcode = '22023';
    end if;
    if exists (select 1 from public.email_suppressions s where s.institution_id = inst and s.email = v_to
               and (s.until is null or s.until > now())) then
        raise exception 'Emails to % bounced or were marked as spam, so they are stopped.', v_to using errcode = '22023';
    end if;
    if coalesce((p ->> 'cc_me')::boolean, false) then
        v_cc := private.email_norm((select u.email from auth.users u where u.id = auth.uid()));
    end if;
    v_cat := coalesce(t.category, nullif(p ->> 'category', ''), 'other');
    pt := private.contact_point(inst, 'email', v_to, true);
    gate := private.message_reserve(inst, pt, 'email', private.email_class(v_cat), case when t.id is null then 'api' else 'template' end,
        null, 'email', now());
    if not coalesce((gate ->> 'allow')::boolean, false) then
        raise exception '%', case gate ->> 'reason'
            when 'opted_out' then 'This address asked not to get these emails.'
            when 'no_consent' then 'This address has not agreed to get these emails.'
            when 'freq_cap' then 'This address got too many messages lately. Try again later.'
            else 'Emails to this address are blocked.' end using errcode = '22023';
    end if;
    wait := nullif(gate ->> 'not_before', '')::timestamptz;
    -- over the daily limit, it waits for tomorrow
    today_start := date_trunc('day', now() at time zone private.inst_tz(inst)) at time zone private.inst_tz(inst);
    if (select count(*) from public.email_messages m where m.institution_id = inst and not m.is_test
            and m.status in ('queued', 'sending', 'sent') and m.created_at >= today_start)
       >= coalesce((cfg ->> 'daily_cap')::int, 500) then
        wait := greatest(coalesce(wait, now()), today_start + interval '1 day');
    end if;
    insert into public.email_messages (institution_id, lead_id, template_id, provider_id, category, to_email, cc_email, subject, body,
        ledger_id, not_before, created_by, attachments)
    values (inst, l.id, t.id, prov, v_cat, v_to, v_cc, v_subject, v_body, (gate ->> 'ledger_id')::bigint, wait, auth.uid(), files)
    returning id into mid;
    if t.id is not null then
        update public.message_templates set use_count = use_count + 1, last_used_at = now() where id = t.id;
    end if;
    return jsonb_build_object('id', mid, 'status', 'queued', 'not_before', wait);
end
$$;

-- For the Edge Function email-worker only: emails that go through SMTP or carry files, with all that is needed to send them.
create or replace function public.email_worker_claim(p_limit integer default 10)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    m record;
    out_ jsonb := '[]';
begin
    for m in select id, attachments from public.email_messages where status = 'sending' and via_worker and worker_at is null
        order by id limit least(greatest(coalesce(p_limit, 10), 1), 20) for update skip locked
    loop
        update public.email_messages set worker_at = now(), done_at = now() where id = m.id;
        out_ := out_ || jsonb_build_array(jsonb_build_object('id', m.id, 'request', private.email_request(m.id), 'files', m.attachments));
    end loop;
    return out_;
end
$$;

create or replace function public.email_worker_done(p_id bigint, p_status integer, p_content text, p_error text default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if exists (select 1 from public.email_messages where id = p_id and via_worker) then
        perform private.email_finish(p_id, p_status, p_content, left(p_error, 300), false);
    end if;
end
$$;

revoke all on function private.email_files_pick(uuid, jsonb), private.email_need_bulk(), private.email_gate_peek(uuid, text, text),
    private.email_bulk_category(jsonb), private.email_lead_rows(uuid, jsonb), private.email_sent_today(uuid),
    private.email_batch_json(public.email_batches), private.email_batch_get(uuid), private.email_kick(), private.email_request(bigint),
    private.email_finish(bigint, integer, text, text, boolean), private.roles_email_bulk_default() from public, anon, authenticated;
revoke all on function public.email_file_path_ok(text), public.email_file_add(text, text, integer, text), public.email_bulk_can(),
    public.lead_email_preview(jsonb), public.lead_email_bulk_send(jsonb), public.email_batches_list(integer),
    public.email_batch_detail(uuid, text), public.email_batch_cancel(uuid) from public, anon;
grant execute on function public.email_file_path_ok(text), public.email_file_add(text, text, integer, text), public.email_bulk_can(),
    public.lead_email_preview(jsonb), public.lead_email_bulk_send(jsonb), public.email_batches_list(integer),
    public.email_batch_detail(uuid, text), public.email_batch_cancel(uuid) to authenticated;
revoke all on function public.email_worker_claim(integer), public.email_worker_done(bigint, integer, text, text) from public, anon, authenticated;
grant execute on function public.email_worker_claim(integer), public.email_worker_done(bigint, integer, text, text) to service_role;
