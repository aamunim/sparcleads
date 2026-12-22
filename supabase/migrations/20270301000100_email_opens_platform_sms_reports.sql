-- D331: who opened an email to many leads (off until an institution turns it on, §5.6), and delivery reports for the
-- platform's own SMS (the rest of D321).

update public.setting_definitions set schema = jsonb_set(schema, '{properties,open_tracking}', '{"type": "boolean"}'),
    default_value = default_value || '{"open_tracking": false}'
where key = 'email';

alter table public.email_messages add column opened_at timestamptz;
alter table public.email_messages add column clicked_at timestamptz;
alter table public.email_events drop constraint email_events_kind_check;
alter table public.email_events add constraint email_events_kind_check
    check (kind in ('delivered', 'delayed', 'soft', 'hard', 'dropped', 'complaint', 'opened', 'clicked'));
create unique index email_events_first on public.email_events (institution_id, message_id, kind) where kind in ('opened', 'clicked');

create function private.email_tracks(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((private.email_cfg(p_institution_id) ->> 'open_tracking')::boolean, false)
$$;
revoke all on function private.email_tracks(uuid) from public, anon, authenticated;

alter table private.platform_service add column report_token text not null default replace(gen_random_uuid()::text, '-', '');
alter table private.platform_service add column last_report_at timestamptz;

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
    -- opens and clicks (D331): only for an email to many leads while tracking is on; the first of each counts
    if p_kind in ('opened', 'clicked') then
        if m.batch_id is null or not private.email_tracks(m.institution_id) then
            return false;
        end if;
        insert into public.email_events (institution_id, message_id, email, kind, event_id)
        values (m.institution_id, m.id, m.to_email, p_kind, left(p_event, 200)) on conflict do nothing;
        get diagnostics n = row_count;
        if n > 0 then
            -- a click means it was opened, also where pictures are off
            update public.email_messages set opened_at = coalesce(opened_at, now()),
                clicked_at = case when p_kind = 'clicked' then coalesce(clicked_at, now()) else clicked_at end,
                delivery = case when coalesce(delivery, 'delayed') = 'delayed' then 'delivered' else delivery end
            where id = m.id;
        end if;
        return n > 0;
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
        continue when coalesce(e ->> 'kind', '') not in ('delivered', 'delayed', 'soft', 'hard', 'dropped', 'complaint', 'opened', 'clicked');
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
    track boolean;
begin
    select * into m from public.email_messages where id = p_message;
    select * into prov from public.email_providers where id = coalesce(m.provider_id, private.email_ready(m.institution_id));
    select api_key into v_key from private.email_provider_keys where provider_id = prov.id;
    if prov.id is null or v_key is null then
        return null;
    end if;
    cfg := private.email_cfg(m.institution_id);
    -- said both ways: some accounts track by themselves
    track := m.batch_id is not null and private.email_tracks(m.institution_id);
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
            'tracking_settings', jsonb_build_object('open_tracking', jsonb_build_object('enable', track),
                'click_tracking', jsonb_build_object('enable', track, 'enable_text', false)),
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
            'TrackOpens', track, 'TrackLinks', case when track then 'HtmlOnly' else 'None' end,
            'MessageStream', case when private.email_class(m.category) = 'promotional' then 'broadcast' else 'outbound' end,
            'Headers', case when unsub is not null then jsonb_build_array(jsonb_build_object('Name', 'List-Unsubscribe', 'Value', '<' || one_click || '>'),
                jsonb_build_object('Name', 'List-Unsubscribe-Post', 'Value', 'List-Unsubscribe=One-Click')) end));
    end if;
    return jsonb_build_object('kind', prov.kind, 'url', url, 'headers', headers, 'body', body);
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
        'opened', count(*) filter (where m.opened_at is not null), 'clicked', count(*) filter (where m.clicked_at is not null),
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
            'email', m.to_email, 'status', m.status, 'error', m.error, 'delivery', m.delivery, 'delivery_note', m.delivery_note, 'opened_at', m.opened_at, 'clicked_at', m.clicked_at, 'at', coalesce(m.done_at, m.created_at), 'not_before', m.not_before)
            order by m.id), '[]')
        from (select * from public.email_messages m where m.batch_id = b.id
              and (p_status is null or m.status = p_status or (p_status = 'bounced' and m.delivery in ('bounced', 'complained')) or (p_status = 'opened' and m.opened_at is not null)
                   or (p_status = 'clicked' and m.clicked_at is not null) or (p_status = 'waiting' and m.status in ('queued', 'sending')))
              order by m.id limit 1000) m));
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
                'opened_at', m.opened_at, 'clicked_at', m.clicked_at,
                'error', m.error, 'at', coalesce(m.sent_at, m.created_at), 'by', private.person_name(m.created_by)) order by m.id desc), '[]')
            from public.email_messages m where m.lead_id = p_lead));
end
$$;

create or replace function public.sms_delivery_report(p_token text, p_ref text, p_status text, p_phone text default null)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid;
    state text := private.sms_delivery_state(p_status);
    ref text := nullif(btrim(coalesce(p_ref, '')), '');
    num text := public.bd_mobile(p_phone);
    n integer;
    shared boolean := false;
begin
    select institution_id into inst from public.inbound_channels where token = p_token and channel = 'sms';
    if inst is null then
        -- the platform's own SMS company (D331): one address for the SMS of every institution that uses it
        update private.platform_service set last_report_at = now() where report_token = p_token;
        if not found then
            raise exception 'Unknown link.' using errcode = '42501';
        end if;
        shared := true;
    else
        update public.inbound_channels set last_report_at = now() where institution_id = inst and channel = 'sms';
    end if;
    if ref is null or state is null then
        return false;
    end if;
    update public.sms_messages m set delivery = state, delivery_note = left(btrim(p_status), 100),
        delivered_at = case when state = 'delivered' then now() end
    where (case when shared then exists (select 1 from public.sms_batches b join public.sms_providers p on p.id = b.provider_id where b.id = m.batch_id and p.is_platform)
                else m.institution_id = inst end)
      and (not shared or m.institution_id in (select p.institution_id from public.sms_providers p where p.is_platform)) and m.provider_ref = left(ref, 100) and m.created_at > now() - interval '7 days'
      and m.status in ('sending', 'sent') and (num is null or m.phone = num) and m.delivery is distinct from 'delivered';
    get diagnostics n = row_count;
    return n > 0;
end
$$;

create or replace function public.platform_service_get()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    if not public.is_platform_admin() then
        raise exception 'Platform access only.' using errcode = '42501';
    end if;
    return (select jsonb_build_object('sms', ps.sms, 'sms_key_set', ps.sms_key is not null, 'ai', ps.ai,
        'sms_users', (select count(*) from public.sms_providers where is_platform and is_active),
        -- only for those who set it up: whoever has the address can report deliveries
        'report_token', case when public.has_platform_permission('platform.billing') then ps.report_token end, 'last_report_at', ps.last_report_at,
        'can_change', public.has_platform_permission('platform.billing')) from private.platform_service ps);
end
$$;
