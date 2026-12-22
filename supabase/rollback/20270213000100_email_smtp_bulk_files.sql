-- Rollback of 20270213000100_email_smtp_bulk_files. SMTP accounts and the list of bulk emails are lost; the bucket email-files stays.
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

drop function public.email_worker_done(bigint, integer, text, text);
drop function public.email_worker_claim(integer);
drop function private.email_finish(bigint, integer, text, text, boolean);
drop function private.email_request(bigint);
drop function private.email_kick();
drop function public.email_batch_cancel(uuid);
drop function public.email_batch_detail(uuid, text);
drop function public.email_batches_list(integer);
drop function private.email_batch_get(uuid);
drop function private.email_batch_json(public.email_batches);
drop function public.lead_email_bulk_send(jsonb);
drop function public.lead_email_preview(jsonb);
drop function private.email_sent_today(uuid);
drop function private.email_lead_rows(uuid, jsonb);
drop function private.email_bulk_category(jsonb);
drop function private.email_gate_peek(uuid, text, text);
drop function private.email_need_bulk();
drop function public.email_bulk_can();
drop trigger roles_email_bulk_default on public.roles;
drop function private.roles_email_bulk_default();
update public.roles set permissions = array_remove(permissions, 'email.bulk') where 'email.bulk' = any (permissions);
delete from public.permissions where key = 'email.bulk';
drop index public.email_messages_worker_idx;
drop index public.email_messages_batch_idx;
alter table public.email_messages drop column worker_at;
alter table public.email_messages drop column via_worker;
alter table public.email_messages drop column attachments;
alter table public.email_messages drop column batch_id;
drop table public.email_batches;
drop function private.email_files_pick(uuid, jsonb);
drop function public.email_file_add(text, text, integer, text);
do $$
begin
    if to_regclass('storage.objects') is not null then
        execute 'drop policy if exists email_files_write on storage.objects';
    end if;
end
$$;
drop function public.email_file_path_ok(text);
drop table public.email_files;
delete from public.email_providers where kind = 'smtp';
alter table public.email_providers drop constraint email_providers_smtp;
alter table public.email_providers drop column smtp_user;
alter table public.email_providers drop column smtp_port;
alter table public.email_providers drop column smtp_host;
alter table public.email_providers drop constraint email_providers_kind_check;
alter table public.email_providers add constraint email_providers_kind_check check (kind in ('resend', 'sendgrid', 'postmark'));
