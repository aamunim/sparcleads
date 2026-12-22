-- Rollback of 20270214000100_email_events. The events so far and the signing keys are lost; addresses already stopped stay stopped.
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
    return true;
end
$$;

drop function public.email_hook_key_save(uuid, text);
drop function public.email_events_in(text, jsonb);
drop function public.email_hook(text);
drop function private.email_event(bigint, text, text, text);
delete from public.notifications where kind = 'email';
delete from public.notification_kinds where key = 'email';
drop table public.email_events;
drop trigger email_hooks_add on public.email_providers;
drop function private.email_hooks_add();
drop table private.email_hooks;
drop index public.email_messages_ref_idx;
alter table public.email_messages drop column delivery_note;
alter table public.email_messages drop column delivery;
