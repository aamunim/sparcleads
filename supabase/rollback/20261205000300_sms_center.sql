-- Rollback for 20261205000300_sms_center.sql
drop function if exists public.lead_sms_list(uuid), public.sms_batch_lead_ids(uuid, boolean), public.sms_batch_retry(uuid),
    public.sms_batch_cancel(uuid), public.sms_batch_detail(uuid, text), public.sms_batches_list(integer, timestamptz),
    public.lead_sms_send(jsonb), public.lead_sms_bad_numbers(jsonb), public.lead_sms_preview(jsonb);
drop function if exists private.sms_batch_json(public.sms_batches), private.sms_can_see_batch(uuid),
    private.sms_fill(text, text, text, text, text, numeric, text, text), private.sms_lead_rows(uuid, jsonb),
    private.sms_gate_peek(uuid, text), private.sms_need_sender();

-- the queue as 20261205000200 left it
create or replace function private.sms_dispatch(p_message bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    m record;
    prov public.sms_providers;
    v_key text;
    url text;
    rid bigint;
begin
    select s.id, s.institution_id, s.phone, s.body, b.sender_text into m
    from public.sms_messages s join public.sms_batches b on b.id = s.batch_id
    where s.id = p_message and s.status = 'queued';
    if m.id is null then
        return;
    end if;
    select p.* into prov from public.sms_providers p where p.id = private.sms_ready(m.institution_id);
    if prov.id is null then
        return;
    end if;
    select api_key into v_key from private.sms_provider_keys where provider_id = prov.id;
    url := replace(replace(replace(replace(prov.send_url,
        '{api_key}', private.url_encode(v_key)),
        '{sender_id}', private.url_encode(m.sender_text)),
        '{number}', private.url_encode(private.sms_number(m.phone, prov.number_format))),
        '{message}', private.url_encode(m.body));
    rid := private.web_request(prov.method, url, 20000);
    if rid is null then
        update public.sms_messages set status = 'failed', tries = tries + 1, done_at = now(),
            error = 'This server can''t make web requests (pg_net is off).'
        where id = m.id;
        return;
    end if;
    update public.sms_messages set status = 'sending', request_id = rid, tries = tries + 1, done_at = now() where id = m.id;
end
$$;

create or replace function private.sms_send_some(p_institution_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    cfg jsonb := private.sms_cfg(p_institution_id);
    mid bigint;
    n integer := 0;
begin
    if not coalesce((cfg ->> 'enabled')::boolean, false) or private.sms_ready(p_institution_id) is null then
        return 0;
    end if;
    for mid in
        select s.id from public.sms_messages s join public.sms_batches b on b.id = s.batch_id
        where s.institution_id = p_institution_id and s.status = 'queued' and b.status = 'sending'
          and (b.scheduled_at is null or b.scheduled_at <= now())
        order by s.id
        limit coalesce((cfg ->> 'per_minute')::int, 60)
        for update of s skip locked
    loop
        perform private.sms_dispatch(mid);
        n := n + 1;
    end loop;
    return n;
end
$$;

create or replace function private.sms_messages_on_sent()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.status = 'sent' and old.status is distinct from 'sent' and new.lead_id is not null then
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        select new.institution_id, new.lead_id, b.created_by, 'sms_sent',
            jsonb_build_object('body', left(new.body, 500), 'sender', b.sender_text, 'batch_id', b.id, 'name', b.name)
        from public.sms_batches b where b.id = new.batch_id;
    end if;
    return new;
end
$$;

alter table public.sms_messages drop column if exists not_before;
alter table public.sms_messages drop column if exists ledger_id;
