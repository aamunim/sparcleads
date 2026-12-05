-- Stage 5-E: the email channel (§5.6) — the institution's own email API account (Resend, SendGrid or
-- Postmark), the sender identity, email templates with a subject, one-lead sends from the lead page
-- through the messaging gate, a per-minute queue sent with pg_net, suppressions and the timeline.
-- Not built yet: SMTP, the platform's default sender, bulk email, attachments, DNS checks and the
-- provider webhooks (D190).

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('email',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"},
        "per_minute": {"type": "integer", "minimum": 1, "maximum": 300},
        "daily_cap": {"type": "integer", "minimum": 1, "maximum": 50000},
        "free_text": {"type": "boolean"},
        "signature": {"type": "string", "maxLength": 1000}}}',
     '{"enabled": false, "per_minute": 60, "daily_cap": 500, "free_text": true, "signature": ""}',
     'Email (§5.6): on/off, speed, the daily limit, writing without a template, and the signature.', 'settings.manage');

alter table public.message_templates add column subject text check (length(subject) <= 150);

-- Email templates carry a subject: the row shows it, and the owner (or an admin for shared ones) sets it.
create or replace function private.template_row(t public.message_templates)
returns jsonb
language sql
stable
set search_path = ''
as $$
    select jsonb_build_object('id', t.id, 'name', t.name, 'body', t.body, 'lang', t.lang, 'channels', to_jsonb(t.channels),
        'category', t.category, 'course_ids', to_jsonb(t.course_ids), 'is_shared', t.is_shared, 'mine', t.owner_id = auth.uid(),
        'sort_order', t.sort_order, 'is_active', t.is_active, 'use_count', t.use_count, 'version', t.version, 'subject', t.subject)
$$;

create or replace function public.template_set_subject(p_id uuid, p_subject text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    t public.message_templates;
    v text := nullif(btrim(coalesce(p_subject, '')), '');
begin
    if inst is null or not public.can_write() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    select * into t from public.message_templates where id = p_id and institution_id = inst for update;
    if t.id is null or not (t.is_shared or t.owner_id = auth.uid()) then
        raise exception 'Template not found.' using errcode = 'P0002';
    end if;
    if (t.is_shared and not public.has_permission('settings.manage')) or (not t.is_shared and t.owner_id <> auth.uid()) then
        raise exception 'You can change only your own templates.' using errcode = '42501';
    end if;
    if length(v) > 150 then
        raise exception 'Keep the subject to 150 letters.' using errcode = '22023';
    end if;
    update public.message_templates set subject = v, updated_at = now() where id = p_id;
end
$$;

-- Where the public pages live (set once per deployment; used for the unsubscribe link).
-- lint: platform-table platform_config
create table private.platform_config (
    key text primary key check (key ~ '^[a-z_]{2,40}$'),
    value text not null check (length(value) <= 500)
);
alter table private.platform_config enable row level security;

-- ---------------------------------------------------------------------------
-- The email account (server only; the key never reaches the app)
-- ---------------------------------------------------------------------------

create table public.email_providers (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    kind text not null check (kind in ('resend', 'sendgrid', 'postmark')),
    from_name text not null check (length(btrim(from_name)) between 1 and 60 and from_name !~ '[<>"]'),
    from_address text not null check (from_address ~ '^[^@\s<>"]+@[^@\s<>"]+\.[^@\s<>"]+$' and length(from_address) <= 200),
    reply_to text check (reply_to ~ '^[^@\s<>"]+@[^@\s<>"]+\.[^@\s<>"]+$' and length(reply_to) <= 200),
    is_active boolean not null default false,
    key_hint text check (length(key_hint) <= 20),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);
create unique index email_providers_one_active on public.email_providers (institution_id) where is_active;
create index email_providers_inst_idx on public.email_providers (institution_id);
alter table public.email_providers enable row level security;
revoke all on public.email_providers from anon, authenticated;

-- lint: platform-table email_provider_keys
create table private.email_provider_keys (
    provider_id uuid primary key references public.email_providers (id) on delete cascade,
    api_key text not null check (length(api_key) between 1 and 500)
);
alter table private.email_provider_keys enable row level security;

create table public.email_messages (
    id bigint generated always as identity primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid references public.leads (id) on delete set null,
    template_id uuid references public.message_templates (id) on delete set null,
    provider_id uuid references public.email_providers (id) on delete set null,
    category text not null default 'other',
    is_test boolean not null default false,
    to_email text not null check (length(to_email) <= 200),
    cc_email text check (length(cc_email) <= 200),
    subject text not null check (length(subject) between 1 and 150),
    body text not null check (length(body) between 1 and 20000),
    status text not null default 'queued' check (status in ('queued', 'sending', 'sent', 'failed', 'cancelled')),
    ledger_id bigint references public.message_ledger (id) on delete set null,
    not_before timestamptz,
    request_id bigint,
    http_status integer,
    response text check (length(response) <= 1000),
    provider_message_id text check (length(provider_message_id) <= 200),
    error text check (length(error) <= 300),
    tries integer not null default 0,
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    sent_at timestamptz,
    done_at timestamptz
);
create index email_messages_open_idx on public.email_messages (institution_id, status) where status in ('queued', 'sending');
create index email_messages_lead_idx on public.email_messages (lead_id) where lead_id is not null;
create index email_messages_day_idx on public.email_messages (institution_id, created_at);
alter table public.email_messages enable row level security;
revoke all on public.email_messages from anon, authenticated;

create table public.email_suppressions (
    institution_id uuid not null references public.institutions (id) on delete cascade,
    email text not null check (length(email) <= 200),
    reason text not null check (reason in ('hard_bounce', 'complaint', 'soft_bounce', 'manual')),
    until timestamptz,
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    primary key (institution_id, email)
);
alter table public.email_suppressions enable row level security;
revoke all on public.email_suppressions from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

-- A JSON POST through pg_net (tests put a stand-in here, like web_request).
create or replace function private.web_post_json(p_url text, p_headers jsonb, p_body jsonb, p_timeout_ms integer)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
    rid bigint;
begin
    if not private.web_ready() then
        return null;
    end if;
    execute 'select net.http_post(url := $1, body := $2, headers := $3, timeout_milliseconds := $4)'
        into rid using p_url, p_body, p_headers, p_timeout_ms;
    return rid;
end
$$;

create or replace function private.email_norm(p text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case when lower(btrim(p)) ~ '^[^@\s<>"]+@[^@\s<>"]+\.[^@\s<>"]+$' then lower(btrim(p)) end
$$;

create or replace function private.email_cfg(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(private.setting(p_institution_id, 'email'), '{}')
$$;

create or replace function private.email_ready(p_institution_id uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
    select p.id from public.email_providers p join private.email_provider_keys k on k.provider_id = p.id
    where p.institution_id = p_institution_id and p.is_active
$$;

-- Fee, admission, papers and visit templates are about the person's own admission (transactional);
-- the rest are promotional and need consent where the policy asks for it (§1.25).
create or replace function private.email_class(p_category text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case when p_category in ('fee', 'admission', 'papers', 'visit', 'transactional') then 'transactional' else 'promotional' end
$$;

create or replace function public.email_can_send()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(public.is_active_member()
        and private.module_enabled(public.current_institution_id(), 'email')
        and coalesce((private.email_cfg(public.current_institution_id()) ->> 'enabled')::boolean, false)
        and private.email_ready(public.current_institution_id()) is not null, false)
$$;

create or replace function private.email_admin()
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
begin
    if inst is null or not public.is_active_member() or not public.has_permission('settings.manage') then
        raise exception 'Only admins can change email settings.' using errcode = '42501';
    end if;
    return inst;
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
    rid uuid;
begin
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    if v_kind not in ('resend', 'sendgrid', 'postmark') then
        raise exception 'Choose Resend, SendGrid or Postmark.' using errcode = '22023';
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
    if v_active then
        update public.email_providers set is_active = false, updated_at = now()
        where institution_id = inst and is_active and id is distinct from p_id;
    end if;
    if p_id is null then
        insert into public.email_providers (institution_id, kind, from_name, from_address, reply_to, is_active)
        values (inst, v_kind, v_name, v_from, private.email_norm(v_reply), v_active)
        returning id into rid;
    else
        update public.email_providers set kind = v_kind, from_name = v_name, from_address = v_from, reply_to = private.email_norm(v_reply),
            is_active = v_active, updated_at = now()
        where id = p_id and institution_id = inst
        returning id into rid;
        if rid is null then
            raise exception 'Email account not found.' using errcode = 'P0002';
        end if;
    end if;
    if v_key is not null then
        insert into private.email_provider_keys (provider_id, api_key) values (rid, v_key)
        on conflict (provider_id) do update set api_key = excluded.api_key;
        update public.email_providers set key_hint = '••••' || right(v_key, 4) where id = rid;
    end if;
    perform private.audit(inst, 'email.provider_saved', 'email_providers', rid::text, null,
        jsonb_build_object('kind', v_kind, 'from', v_from, 'active', v_active, 'key_changed', v_key is not null));
    return rid;
end
$$;

create or replace function public.email_provider_delete(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.email_admin();
begin
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    delete from public.email_providers where id = p_id and institution_id = inst;
    perform private.audit(inst, 'email.provider_deleted', 'email_providers', p_id::text, null, null);
end
$$;

create or replace function public.email_unsuppress(p_email text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.email_admin();
begin
    delete from public.email_suppressions where institution_id = inst and email = private.email_norm(p_email);
    perform private.audit(inst, 'email.unsuppressed', 'email_suppressions', private.email_norm(p_email), null, null);
end
$$;

-- ---------------------------------------------------------------------------
-- Queue an email
-- ---------------------------------------------------------------------------

-- The HTML body: the text escaped, line breaks kept, then the signature and the footer.
create or replace function private.email_html(p_body text, p_signature text, p_footer text)
returns text
language sql
immutable
set search_path = ''
as $$
    select '<div style="font-family:sans-serif;font-size:15px;line-height:1.5">'
        || replace(replace(replace(replace(p_body, '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), E'\n', '<br>')
        || case when coalesce(btrim(p_signature), '') <> '' then '<br><br>'
            || replace(replace(replace(replace(p_signature, '&', '&amp;'), '<', '&lt;'), '>', '&gt;'), E'\n', '<br>') else '' end
        || case when p_footer is not null then '<hr style="border:0;border-top:1px solid #ddd;margin-top:24px">'
            || '<div style="color:#777;font-size:12px">' || p_footer || '</div>' else '' end
        || '</div>'
$$;

-- One email to one lead (§5.6.5–5.6.6). p: lead_id, to (optional, else the lead's email), cc_me, template_id,
-- subject, body, category. Returns {id, status, not_before}.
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
        ledger_id, not_before, created_by)
    values (inst, l.id, t.id, prov, v_cat, v_to, v_cc, v_subject, v_body, (gate ->> 'ledger_id')::bigint, wait, auth.uid())
    returning id into mid;
    if t.id is not null then
        update public.message_templates set use_count = use_count + 1, last_used_at = now() where id = t.id;
    end if;
    return jsonb_build_object('id', mid, 'status', 'queued', 'not_before', wait);
end
$$;

-- A test email to the admin's own address (§5.6.3 Test connection), sent at once.
create or replace function public.email_send_test()
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.email_admin();
    prov uuid := private.email_ready(inst);
    v_to text := private.email_norm((select u.email from auth.users u where u.id = auth.uid()));
    mid bigint;
begin
    if prov is null then
        raise exception 'Choose an email account in use and save its API key first.' using errcode = '22023';
    end if;
    if v_to is null then
        raise exception 'Your account has no email address.' using errcode = '22023';
    end if;
    insert into public.email_messages (institution_id, provider_id, category, is_test, to_email, subject, body, created_by)
    values (inst, prov, 'transactional', true, v_to, 'Test email', 'This is a test email from your admission app. It works!', auth.uid())
    returning id into mid;
    perform private.email_dispatch(mid);
    return mid;
end
$$;

-- ---------------------------------------------------------------------------
-- Sending (cron email-tick)
-- ---------------------------------------------------------------------------

create or replace function private.email_problem(p_status integer, p_body text, p_error text, p_timed_out boolean)
returns text
language sql
immutable
set search_path = ''
as $$
    select case
        when p_error is not null and p_error <> '' then left(p_error, 300)
        when coalesce(p_timed_out, false) then 'No answer from the email service (timed out).'
        when p_status in (401, 403) then 'The email service did not accept the API key. Check the key.'
        when p_status = 422 or p_status = 400 then left('The email service refused this email: ' || coalesce(p_body, ''), 300)
        when p_status >= 500 then 'The email service had a problem. Try again later.'
        when p_status is null or p_status < 200 or p_status >= 300 then left('HTTP ' || coalesce(p_status::text, '?') || ': ' || coalesce(p_body, ''), 300)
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
    prov public.email_providers;
    v_key text;
    gate jsonb;
    cfg jsonb;
    footer text;
    host text := (select value from private.platform_config where key = 'web_host');
    unsub text;
    html text;
    from_text text;
    url text;
    headers jsonb;
    body jsonb;
    rid bigint;
begin
    select * into m from public.email_messages where id = p_message and status = 'queued';
    if m.id is null then
        return;
    end if;
    select * into prov from public.email_providers where id = coalesce(m.provider_id, private.email_ready(m.institution_id));
    select api_key into v_key from private.email_provider_keys where provider_id = prov.id;
    if prov.id is null or v_key is null then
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
    if prov.kind = 'resend' then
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
    rid := private.web_post_json(url, headers, body, 20000);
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
    problem text;
    pid text;
    n integer := 0;
begin
    for m in select id, request_id, tries from public.email_messages where status = 'sending' and request_id is not null loop
        select * into r from private.web_answer(m.request_id) a;
        if not found then
            continue;
        end if;
        problem := private.email_problem(r.status_code, r.content, r.error_msg, r.timed_out);
        begin
            pid := coalesce(r.content::jsonb ->> 'id', r.content::jsonb ->> 'MessageID');
        exception when others then
            pid := null;
        end;
        -- a busy service (429 / 5xx / time-out) is tried again after 1, 5 and 30 minutes
        if problem is not null and (r.status_code = 429 or r.status_code >= 500 or coalesce(r.timed_out, false)) and m.tries < 4 then
            update public.email_messages set status = 'queued', request_id = null, error = problem, http_status = r.status_code,
                not_before = now() + case m.tries when 1 then interval '1 minute' when 2 then interval '5 minutes' else interval '30 minutes' end
            where id = m.id;
        else
            update public.email_messages set status = case when problem is null then 'sent' else 'failed' end,
                http_status = r.status_code, response = left(regexp_replace(coalesce(r.content, ''), '\s+', ' ', 'g'), 1000),
                provider_message_id = left(pid, 200), error = problem,
                sent_at = case when problem is null then now() end, done_at = now()
            where id = m.id;
        end if;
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
    return n;
end
$$;

-- The timeline, and the ledger row follows the email.
create or replace function private.email_messages_on_done()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.status = 'sent' and old.status is distinct from 'sent' and new.lead_id is not null then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (new.institution_id, new.lead_id, new.created_by, 'email_sent',
            jsonb_build_object('subject', new.subject, 'to', new.to_email, 'template_id', new.template_id));
    end if;
    if new.ledger_id is not null and new.status is distinct from old.status then
        update public.message_ledger set status = case new.status
                when 'sent' then 'sent' when 'failed' then 'failed' when 'cancelled' then 'cancelled' else 'queued' end
        where id = new.ledger_id and status <> 'suppressed';
    end if;
    return new;
end
$$;
create trigger email_messages_on_done after update of status on public.email_messages
    for each row execute function private.email_messages_on_done();

-- The state of one email (the screens poll this while it goes).
create or replace function public.email_status(p_id bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    m public.email_messages;
begin
    if not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    perform private.email_read_answers();
    select * into m from public.email_messages where id = p_id and institution_id = public.current_institution_id()
        and (created_by = auth.uid() or public.has_permission('settings.manage'));
    if m.id is null then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object('id', m.id, 'status', m.status, 'error', m.error, 'http_status', m.http_status, 'not_before', m.not_before);
end
$$;

-- Emails to one lead (lead page).
create or replace function public.lead_emails(p_lead uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    l public.leads;
begin
    select * into l from public.leads where id = p_lead and institution_id = public.current_institution_id();
    if l.id is null or not public.lead_visible(l.institution_id, l.assigned_to, l.created_by, l.course_ids, l.deleted_at,
            l.merged_into, l.banked_at) then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object(
        'suppressed', exists (select 1 from public.email_suppressions s where s.institution_id = l.institution_id
            and s.email = private.email_norm(l.email) and (s.until is null or s.until > now())),
        'items', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'to', m.to_email, 'subject', m.subject, 'status', m.status,
                'error', m.error, 'at', coalesce(m.sent_at, m.created_at), 'by', private.person_name(m.created_by)) order by m.id desc), '[]')
            from public.email_messages m where m.lead_id = p_lead));
end
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('email-tick', '* * * * *', 'select private.email_tick()');
    end if;
end
$$;

revoke all on function private.web_post_json(text, jsonb, jsonb, integer), private.email_cfg(uuid), private.email_ready(uuid),
    private.email_admin(), private.email_dispatch(bigint), private.email_read_answers(), private.email_tick()
    from public, anon, authenticated;
revoke all on function public.email_can_send(), public.email_admin_get(), public.email_provider_save(uuid, jsonb),
    public.email_provider_delete(uuid), public.email_unsuppress(text), public.email_send(jsonb), public.email_send_test(),
    public.email_status(bigint), public.lead_emails(uuid), public.template_set_subject(uuid, text) from public, anon;
grant execute on function public.email_can_send(), public.email_admin_get(), public.email_provider_save(uuid, jsonb),
    public.email_provider_delete(uuid), public.email_unsuppress(text), public.email_send(jsonb), public.email_send_test(),
    public.email_status(bigint), public.lead_emails(uuid), public.template_set_subject(uuid, text) to authenticated;
