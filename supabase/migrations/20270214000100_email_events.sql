-- D315: what became of an email: delivered, bounced or marked as spam; and one-click unsubscribe (§5.6.7).

alter table public.email_messages add column delivery text check (delivery in ('delivered', 'delayed', 'bounced', 'complained'));
alter table public.email_messages add column delivery_note text check (length(delivery_note) <= 200);
create index email_messages_ref_idx on public.email_messages (institution_id, provider_message_id) where provider_message_id is not null;

-- The address the email service sends its events to, and the key it signs them with. One per email account.
-- lint: platform-table email_hooks
create table private.email_hooks (
    provider_id uuid primary key references public.email_providers (id) on delete cascade,
    token text not null unique default private.short_token(32),
    signing_key text check (length(signing_key) between 1 and 500),
    last_event_at timestamptz
);
alter table private.email_hooks enable row level security;
insert into private.email_hooks (provider_id) select id from public.email_providers;

create or replace function private.email_hooks_add()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    insert into private.email_hooks (provider_id) values (new.id) on conflict do nothing;
    -- another service signs with another key
    if tg_op = 'UPDATE' and new.kind is distinct from old.kind then
        update private.email_hooks set signing_key = null, last_event_at = null, token = private.short_token(32) where provider_id = new.id;
    end if;
    return new;
end
$$;
create trigger email_hooks_add after insert or update of kind on public.email_providers
    for each row execute function private.email_hooks_add();

-- Events that came in, so one is never counted twice; soft bounces are counted from here.
create table public.email_events (
    id bigint generated always as identity primary key,
    institution_id uuid not null references public.institutions (id) on delete cascade,
    message_id bigint references public.email_messages (id) on delete cascade,
    email text not null check (length(email) <= 200),
    kind text not null check (kind in ('delivered', 'delayed', 'soft', 'hard', 'dropped', 'complaint')),
    event_id text check (length(event_id) <= 200),
    created_at timestamptz not null default now()
);
create unique index email_events_once on public.email_events (institution_id, event_id) where event_id is not null;
create index email_events_soft_idx on public.email_events (institution_id, email, created_at) where kind = 'soft';
create index email_events_message_idx on public.email_events (message_id);
alter table public.email_events enable row level security;
revoke all on public.email_events from public, anon, authenticated;

insert into public.notification_kinds (key, group_key, switchable, sort, title_en, title_bn) values
    ('email', 'leads', true, 125, 'Email bounced', 'ইমেইল পৌঁছায়নি')
on conflict (key) do nothing;

-- One event about one email.
create or replace function private.email_event(p_message bigint, p_kind text, p_note text, p_event text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    m public.email_messages;
    lead_name text;
    pt uuid;
    n integer;
begin
    select * into m from public.email_messages where id = p_message for update;
    if m.id is null or m.is_test and p_kind = 'delayed' then
        return false;
    end if;
    insert into public.email_events (institution_id, message_id, email, kind, event_id)
    values (m.institution_id, m.id, m.to_email, p_kind, left(p_event, 200))
    on conflict do nothing;
    get diagnostics n = row_count;
    if n = 0 then
        return false;
    end if;
    -- "delivered" can come after "delayed", but never hides a bounce or a complaint
    update public.email_messages set
        delivery = case when p_kind = 'complaint' then 'complained'
            when p_kind in ('soft', 'hard', 'dropped') and delivery is distinct from 'complained' then 'bounced'
            when p_kind = 'delivered' and coalesce(delivery, 'delayed') = 'delayed' then 'delivered'
            when p_kind = 'delayed' and delivery is null then 'delayed'
            else delivery end,
        delivery_note = case when p_kind = 'delivered' then delivery_note else coalesce(left(nullif(btrim(p_note), ''), 200), delivery_note) end
    where id = m.id;
    if p_kind in ('hard', 'complaint') then
        insert into public.email_suppressions (institution_id, email, reason)
        values (m.institution_id, m.to_email, case p_kind when 'hard' then 'hard_bounce' else 'complaint' end)
        on conflict (institution_id, email) do update set reason = excluded.reason, until = null, created_at = now()
        where public.email_suppressions.until is not null or excluded.reason = 'complaint';
    elsif p_kind = 'soft' and (select count(*) from public.email_events e where e.institution_id = m.institution_id and e.email = m.to_email
            and e.kind = 'soft' and e.created_at > now() - interval '7 days') >= 3 then
        insert into public.email_suppressions (institution_id, email, reason, until)
        values (m.institution_id, m.to_email, 'soft_bounce', now() + interval '30 days')
        on conflict (institution_id, email) do update set until = excluded.until
        where public.email_suppressions.reason = 'soft_bounce';
    end if;
    if p_kind = 'complaint' then
        pt := private.contact_point(m.institution_id, 'email', m.to_email, true);
        if pt is not null and coalesce(private.consent_status(pt, 'email'), 'unknown') not in ('opted_out', 'opted_out_all') then
            perform private.consent_apply(m.institution_id, pt, 'email', 'opt_out', 'system', p_note => 'Marked as spam.');
        end if;
    end if;
    if p_kind in ('soft', 'hard', 'complaint') and m.lead_id is not null and m.delivery is distinct from 'bounced' then
        insert into public.lead_activity (institution_id, lead_id, action, details)
        values (m.institution_id, m.lead_id, 'email_bounced', jsonb_build_object('to', m.to_email, 'kind', p_kind));
        -- an email to many leads shows its bounces in its own history
        if m.batch_id is null and m.created_by is not null and exists (select 1 from public.memberships x
                where x.institution_id = m.institution_id and x.user_id = m.created_by and x.status = 'active') then
            select l.name into lead_name from public.leads l where l.id = m.lead_id;
            perform private.notify_i18n(m.institution_id, m.created_by, 'email', jsonb_build_object(
                'en', jsonb_build_object('title', left('Email to ' || lead_name || ' did not arrive', 120), 'body', 'Check the address: ' || m.to_email),
                'bn', jsonb_build_object('title', left(lead_name || ' এর কাছে ইমেইল পৌঁছায়নি', 120), 'body', 'ঠিকানাটি দেখে নিন: ' || m.to_email)),
                jsonb_build_object('lead_id', m.lead_id), 'email_bounced:' || m.id);
        end if;
    end if;
    return true;
end
$$;

-- For the Edge Function email-events only: whose address this is, and the key to check the signature with.
create or replace function public.email_hook(p_token text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('kind', p.kind, 'signing_key', h.signing_key)
    from private.email_hooks h join public.email_providers p on p.id = h.provider_id where h.token = p_token
$$;

-- For the Edge Function email-events only. An event counts only for an email this institution sent to that address:
-- [{"id": event, "ref": the service's number of the email, "mid": our number, "email", "kind", "note"}]
create or replace function public.email_events_in(p_token text, p_events jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid;
    prov uuid;
    e jsonb;
    mid bigint;
    n integer := 0;
begin
    select p.institution_id, p.id into inst, prov from private.email_hooks h join public.email_providers p on p.id = h.provider_id where h.token = p_token;
    if inst is null then
        raise exception 'Unknown link.' using errcode = '42501';
    end if;
    update private.email_hooks set last_event_at = now() where provider_id = prov;
    for e in select value from jsonb_array_elements(case when jsonb_typeof(p_events) = 'array' then p_events else '[]' end) limit 1000 loop
        continue when coalesce(e ->> 'kind', '') not in ('delivered', 'delayed', 'soft', 'hard', 'dropped', 'complaint');
        select m.id into mid from public.email_messages m
        where m.institution_id = inst and m.to_email = private.email_norm(e ->> 'email') and m.status in ('sending', 'sent')
          and (m.id = case when (e ->> 'mid') ~ '^[0-9]{1,18}$' then (e ->> 'mid')::bigint end
               or m.provider_message_id = nullif(e ->> 'ref', ''))
        order by m.id desc limit 1;
        continue when mid is null;
        if private.email_event(mid, e ->> 'kind', e ->> 'note', nullif(e ->> 'id', '')) then
            n := n + 1;
        end if;
    end loop;
    return n;
end
$$;

-- The key the email service signs its events with; empty takes it away.
create or replace function public.email_hook_key_save(p_id uuid, p_key text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.email_admin();
    v_key text := nullif(btrim(coalesce(p_key, '')), '');
begin
    if not public.institution_writable() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    if length(v_key) > 500 then
        raise exception 'This key is too long.' using errcode = '22023';
    end if;
    update private.email_hooks set signing_key = v_key
    where provider_id = (select id from public.email_providers where id = p_id and institution_id = inst);
    if not found then
        raise exception 'Not found.' using errcode = 'P0002';
    end if;
    perform private.audit(inst, 'email.hook_key_saved', 'email_providers', p_id::text, null, jsonb_build_object('set', v_key is not null));
end
$$;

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
    one_click text;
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
        one_click := 'https://' || host || '/u/' || regexp_replace(unsub, '^.*/', '');
    end if;
    footer := (select replace(replace(i.name, '<', '&lt;'), '>', '&gt;') from public.institutions i where i.id = m.institution_id)
        || case when unsub is not null then ' · <a href="' || unsub || '">Unsubscribe / আর চাই না</a>' else '' end;
    html := private.email_html(m.body, cfg ->> 'signature', footer);
    from_text := prov.from_name || ' <' || prov.from_address || '>';
    if prov.kind = 'smtp' then
        return jsonb_build_object('kind', 'smtp', 'host', prov.smtp_host, 'port', prov.smtp_port, 'user', prov.smtp_user, 'password', v_key,
            'mail', jsonb_strip_nulls(jsonb_build_object('from', jsonb_build_object('name', prov.from_name, 'address', prov.from_address),
                'to', m.to_email, 'cc', m.cc_email, 'reply_to', prov.reply_to, 'subject', m.subject, 'text', m.body, 'html', html,
                'unsubscribe', one_click)));
    elsif prov.kind = 'resend' then
        url := 'https://api.resend.com/emails';
        headers := jsonb_build_object('Authorization', 'Bearer ' || v_key, 'Content-Type', 'application/json');
        body := jsonb_strip_nulls(jsonb_build_object('from', from_text, 'to', jsonb_build_array(m.to_email),
            'cc', case when m.cc_email is not null then jsonb_build_array(m.cc_email) end, 'subject', m.subject, 'html', html,
            'text', m.body, 'reply_to', prov.reply_to,
            'headers', case when unsub is not null then jsonb_build_object('List-Unsubscribe', '<' || one_click || '>',
                'List-Unsubscribe-Post', 'List-Unsubscribe=One-Click') end));
    elsif prov.kind = 'sendgrid' then
        url := 'https://api.sendgrid.com/v3/mail/send';
        headers := jsonb_build_object('Authorization', 'Bearer ' || v_key, 'Content-Type', 'application/json');
        body := jsonb_strip_nulls(jsonb_build_object(
            -- comes back with every event of this email
            'custom_args', jsonb_build_object('mid', m.id::text),
            'personalizations', jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('to', jsonb_build_array(jsonb_build_object('email', m.to_email)),
                'cc', case when m.cc_email is not null then jsonb_build_array(jsonb_build_object('email', m.cc_email)) end))),
            'from', jsonb_build_object('email', prov.from_address, 'name', prov.from_name),
            'reply_to', case when prov.reply_to is not null then jsonb_build_object('email', prov.reply_to) end,
            'subject', m.subject,
            'content', jsonb_build_array(jsonb_build_object('type', 'text/plain', 'value', m.body), jsonb_build_object('type', 'text/html', 'value', html)),
            'headers', case when unsub is not null then jsonb_build_object('List-Unsubscribe', '<' || one_click || '>',
                'List-Unsubscribe-Post', 'List-Unsubscribe=One-Click') end));
    else
        url := 'https://api.postmarkapp.com/email';
        headers := jsonb_build_object('X-Postmark-Server-Token', v_key, 'Accept', 'application/json', 'Content-Type', 'application/json');
        body := jsonb_strip_nulls(jsonb_build_object('From', from_text, 'To', m.to_email, 'Cc', m.cc_email, 'Subject', m.subject,
            'HtmlBody', html, 'TextBody', m.body, 'ReplyTo', prov.reply_to,
            'MessageStream', case when private.email_class(m.category) = 'promotional' then 'broadcast' else 'outbound' end,
            'Headers', case when unsub is not null then jsonb_build_array(jsonb_build_object('Name', 'List-Unsubscribe', 'Value', '<' || one_click || '>'),
                jsonb_build_object('Name', 'List-Unsubscribe-Post', 'Value', 'List-Unsubscribe=One-Click')) end));
    end if;
    return jsonb_build_object('kind', prov.kind, 'url', url, 'headers', headers, 'body', body);
end
$$;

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
        -- a mail server that says at once that there is no such mailbox
        if p_status = 400 and coalesce(p_content, '') ~* '^55[0-4] ' and coalesce(p_content, '') ~* '5\.1\.[0-3]|no such user|user unknown|unknown user|does not exist|mailbox unavailable|mailbox not found'
           and exists (select 1 from public.email_providers e where e.id = m.provider_id and e.kind = 'smtp') then
            perform private.email_event(m.id, 'hard', left(p_content, 200), null);
        end if;
    end if;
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
                    'key_set', exists (select 1 from private.email_provider_keys k where k.provider_id = p.id), 'key_hint', p.key_hint,
                    'hook_token', h.token, 'hook_signed', h.signing_key is not null, 'last_event_at', h.last_event_at)
                order by p.created_at)
            from public.email_providers p left join private.email_hooks h on h.provider_id = p.id where p.institution_id = inst), '[]'),
        'suppressed', coalesce((
            select jsonb_agg(jsonb_build_object('email', s.email, 'reason', s.reason, 'until', s.until, 'at', s.created_at)
                order by s.created_at desc)
            from (select * from public.email_suppressions s where s.institution_id = inst order by s.created_at desc limit 200) s), '[]'),
        'sent_today', (select count(*) from public.email_messages m where m.institution_id = inst and m.status in ('sent', 'sending', 'queued')
            and m.created_at >= (date_trunc('day', now() at time zone private.inst_tz(inst)) at time zone private.inst_tz(inst))));
end
$$;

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
        'items', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'to', m.to_email, 'subject', m.subject, 'status', m.status, 'delivery', m.delivery,
                'error', m.error, 'at', coalesce(m.sent_at, m.created_at), 'by', private.person_name(m.created_by)) order by m.id desc), '[]')
            from public.email_messages m where m.lead_id = p_lead));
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
        'delivered', count(*) filter (where m.delivery = 'delivered'), 'bounced', count(*) filter (where m.delivery in ('bounced', 'complained')),
        'sent', count(*) filter (where m.status = 'sent'), 'failed', count(*) filter (where m.status = 'failed'),
        'cancelled', count(*) filter (where m.status = 'cancelled'), 'waiting', count(*) filter (where m.status in ('queued', 'sending')))
    from public.email_messages m where m.batch_id = b.id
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
            'email', m.to_email, 'status', m.status, 'error', m.error, 'delivery', m.delivery, 'delivery_note', m.delivery_note, 'at', coalesce(m.done_at, m.created_at), 'not_before', m.not_before)
            order by m.id), '[]')
        from (select * from public.email_messages m where m.batch_id = b.id
              and (p_status is null or m.status = p_status or (p_status = 'bounced' and m.delivery in ('bounced', 'complained')) or (p_status = 'waiting' and m.status in ('queued', 'sending')))
              order by m.id limit 1000) m));
end
$$;

create or replace function public.optout_page_submit(p_token text, p_all boolean, p_ip_hash text default null, p_user_agent text default null)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    pt public.contact_points;
    wa uuid;
    main text;
    ch text;
begin
    select p.* into pt from public.contact_points p join public.institutions i on i.id = p.institution_id
    where p.optout_token = p_token and i.status not in ('deleting', 'deleted');
    if pt.id is null then
        return false;
    end if;
    -- at most 10 page events per contact per hour
    if (select count(*) from public.consent_events where contact_point_id = pt.id and method = 'optout_page'
        and created_at > now() - interval '1 hour') >= 10 then
        raise exception 'Too many tries. Try again later.' using errcode = '54000';
    end if;
    main := case pt.kind when 'email' then 'email' when 'wa' then 'whatsapp' else 'sms' end;
    foreach ch in array case when p_all and pt.kind = 'phone' then array['sms', 'whatsapp'] else array[main] end loop
        perform private.consent_apply(pt.institution_id, pt.id, ch, case when p_all then 'opt_out_all' else 'opt_out' end,
            'optout_page', null, null, null, p_ip_hash, p_user_agent);
    end loop;
    if p_all and pt.kind = 'phone' and pt.value_norm is not null then
        wa := private.contact_point(pt.institution_id, 'wa', pt.value_norm, false);
        if wa is not null then
            perform private.consent_apply(pt.institution_id, wa, 'whatsapp', 'opt_out_all', 'optout_page', null, null, null,
                p_ip_hash, p_user_agent);
        end if;
    end if;
    if pt.kind = 'email' then
        insert into public.lead_activity (institution_id, lead_id, action, details)
        select l.institution_id, l.id, 'email_unsubscribed', jsonb_build_object('all', p_all)
        from public.leads l where l.institution_id = pt.institution_id and private.email_norm(l.email) = pt.value_norm
          and l.deleted_at is null and l.merged_into is null
          and not exists (select 1 from public.lead_activity a where a.lead_id = l.id and a.action = 'email_unsubscribed'
              and a.created_at > now() - interval '1 day')
        limit 5;
    end if;
    return true;
end
$$;

revoke all on function private.email_hooks_add(), private.email_event(bigint, text, text, text) from public, anon, authenticated;
revoke all on function public.email_hook(text), public.email_events_in(text, jsonb) from public, anon, authenticated;
grant execute on function public.email_hook(text), public.email_events_in(text, jsonb) to service_role;
revoke all on function public.email_hook_key_save(uuid, text) from public, anon;
grant execute on function public.email_hook_key_save(uuid, text) to authenticated;
