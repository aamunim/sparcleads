-- Applicant feedback (§2.59 D, E, 7, 8; decisions D241). After a campus visit is marked Visited,
-- the applicant gets one SMS with a link to a short public page: five stars, an optional comment and
-- "may we contact you?". Answers land on the lead's timeline; low ratings notify the Team Lead and admins.
-- Transactional class: it passes the messaging gate (opt-out, sending hours, caps) like every SMS.

-- ---------------------------------------------------------------------------
-- Setting
-- ---------------------------------------------------------------------------

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('applicant_feedback',
     '{"type": "object", "additionalProperties": false, "properties": {
        "enabled": {"type": "boolean"},
        "ask_after": {"type": "array", "maxItems": 4, "uniqueItems": true,
            "items": {"type": "string", "enum": ["visit", "counselling", "tour", "test"]}},
        "delay": {"type": "string", "enum": ["1h", "3h", "next_morning"]},
        "channel": {"type": "string", "enum": ["sms"]},
        "message_en": {"type": "string", "minLength": 1, "maxLength": 300},
        "message_bn": {"type": "string", "minLength": 1, "maxLength": 300},
        "question_en": {"type": "string", "minLength": 1, "maxLength": 120},
        "question_bn": {"type": "string", "minLength": 1, "maxLength": 120},
        "ask_comment": {"type": "boolean"},
        "low_alert": {"type": "integer", "enum": [0, 1, 2]},
        "cap_days": {"type": "integer", "minimum": 1, "maximum": 365}}}',
     '{"enabled": false, "ask_after": ["visit", "counselling"], "delay": "3h", "channel": "sms",
       "message_en": "Thank you for visiting {institution_name}. Please tell us how it went: {feedback_link}",
       "message_bn": "{institution_name}-এ আসার জন্য ধন্যবাদ। আপনার অভিজ্ঞতা জানান: {feedback_link}",
       "question_en": "How was your visit to {institution_name}?",
       "question_bn": "{institution_name}-এ আপনার ভিজিট কেমন ছিল?",
       "ask_comment": true, "low_alert": 2, "cap_days": 30}',
     'Applicant feedback (§2.59): on/off, when to ask, delay, the SMS text with {feedback_link}, the question, comment, low-rating alert and how often.',
     'settings.manage');

insert into public.notification_kinds (key, group_key, switchable, sort, title_en, title_bn) values
    ('applicant_feedback', 'leads', true, 66, 'Low applicant feedback', 'আবেদনকারীর কম রেটিং');

alter table public.sms_batches drop constraint sms_batches_audience_check;
alter table public.sms_batches add constraint sms_batches_audience_check check (audience in ('leads', 'test', 'otp', 'rule', 'feedback'));

-- ---------------------------------------------------------------------------
-- Requests
-- ---------------------------------------------------------------------------

create table public.applicant_feedback_requests (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    kind text not null check (kind in ('visit', 'counselling', 'tour', 'test')),
    source_id uuid not null,
    host_user_id uuid references auth.users (id) on delete set null,
    status text not null default 'waiting' check (status in ('waiting', 'sent', 'answered', 'skipped')),
    skip_reason text check (length(skip_reason) <= 40),
    deliver_after timestamptz not null,
    token_hash text unique,
    lang text check (lang in ('bn', 'en')),
    channel text check (channel in ('sms')),
    message_id bigint references public.sms_messages (id) on delete set null,
    sent_at timestamptz,
    opened_at timestamptz,
    expires_at timestamptz,
    rating smallint check (rating between 1 and 5),
    comment text check (length(comment) <= 500),
    contact_ok boolean,
    submitted_at timestamptz,
    created_at timestamptz not null default now(),
    unique (institution_id, kind, source_id)
);
create index applicant_feedback_due_idx on public.applicant_feedback_requests (deliver_after) where status = 'waiting';
create index applicant_feedback_lead_idx on public.applicant_feedback_requests (lead_id, created_at desc);
create index applicant_feedback_inst_idx on public.applicant_feedback_requests (institution_id, created_at desc);
alter table public.applicant_feedback_requests enable row level security;
revoke all on public.applicant_feedback_requests from anon, authenticated;

-- When the request goes out: 1 h or 3 h later, or 10:00 the next morning (institution time).
create or replace function private.feedback_due(p_institution_id uuid, p_delay text, p_at timestamptz)
returns timestamptz
language sql
stable
security definer
set search_path = ''
as $$
    select case p_delay
        when '1h' then p_at + interval '1 hour'
        when 'next_morning' then
            ((((p_at at time zone private.inst_tz(p_institution_id))::date + 1)::timestamp + time '10:00')
             at time zone private.inst_tz(p_institution_id))
        else p_at + interval '3 hours'
    end
$$;

-- A visit marked Visited queues one request (one per visit; none if the lead had one within the cap).
create or replace function private.feedback_on_visit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    cfg jsonb;
begin
    if new.status <> 'visited' or (tg_op = 'UPDATE' and old.status = 'visited') then
        return new;
    end if;
    cfg := private.setting(new.institution_id, 'applicant_feedback');
    if not coalesce((cfg ->> 'enabled')::boolean, false) or not coalesce(cfg -> 'ask_after' ? 'visit', false) then
        return new;
    end if;
    if exists (select 1 from public.applicant_feedback_requests r
               where r.institution_id = new.institution_id and r.lead_id = new.lead_id and r.status <> 'skipped'
                 and r.created_at > now() - make_interval(days => coalesce((cfg ->> 'cap_days')::int, 30))) then
        return new;
    end if;
    insert into public.applicant_feedback_requests (institution_id, lead_id, kind, source_id, host_user_id, deliver_after)
    values (new.institution_id, new.lead_id, 'visit', new.id,
        coalesce(new.updated_by, new.created_by, (select assigned_to from public.leads where id = new.lead_id)),
        private.feedback_due(new.institution_id, cfg ->> 'delay', now()))
    on conflict (institution_id, kind, source_id) do nothing;
    return new;
end
$$;
create trigger lead_visits_feedback after insert or update of status on public.lead_visits
    for each row execute function private.feedback_on_visit();

create or replace function private.feedback_skip(p_id uuid, p_reason text)
returns void
language sql
security definer
set search_path = ''
as $$
    update public.applicant_feedback_requests set status = 'skipped', skip_reason = p_reason where id = p_id
$$;

-- Sends the due requests: a fresh token (128 bits, stored hashed), the SMS through the gate and the
-- queue, and a timeline line. Anything that stops a send marks the request skipped with the reason.
create or replace function private.feedback_tick()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    r public.applicant_feedback_requests;
    l public.leads;
    cfg jsonb;
    host text := (select value from private.platform_config where key = 'web_host');
    inst_name text;
    inst_slug text;
    v_lang text;
    phone text;
    prov uuid;
    s public.sms_senders;
    pt uuid;
    gate jsonb;
    tok text;
    body text;
    bid uuid;
    mid bigint;
    n integer := 0;
begin
    for r in
        select * from public.applicant_feedback_requests
        where status = 'waiting' and deliver_after <= now()
        order by deliver_after
        limit 200
        for update skip locked
    loop
        cfg := private.setting(r.institution_id, 'applicant_feedback');
        select * into l from public.leads where id = r.lead_id;
        if not coalesce((cfg ->> 'enabled')::boolean, false) then
            perform private.feedback_skip(r.id, 'off');
            continue;
        end if;
        if l.id is null or l.deleted_at is not null or l.merged_into is not null then
            perform private.feedback_skip(r.id, 'lead_gone');
            continue;
        end if;
        -- never after a Not Now for a contact reason (wrong number, unreachable)
        if l.lost_at is not null and exists (select 1 from public.lost_reasons x
                                             where x.id = l.lost_reason_id and x.group_key = 'contact') then
            perform private.feedback_skip(r.id, 'contact');
            continue;
        end if;
        phone := coalesce(public.bd_mobile(l.phone), public.bd_mobile(l.alt_phone));
        if phone is null then
            perform private.feedback_skip(r.id, 'no_number');
            continue;
        end if;
        if host is null then
            perform private.feedback_skip(r.id, 'no_link');
            continue;
        end if;
        prov := private.sms_ready(r.institution_id);
        if prov is null or not coalesce((private.sms_cfg(r.institution_id) ->> 'enabled')::boolean, false) then
            perform private.feedback_skip(r.id, 'sms_off');
            continue;
        end if;
        select * into s from public.sms_senders
        where institution_id = r.institution_id and provider_id = prov and is_active
        order by is_default desc, created_at limit 1;
        if s.id is null then
            perform private.feedback_skip(r.id, 'sms_off');
            continue;
        end if;
        pt := private.contact_point(r.institution_id, 'phone', phone, true);
        -- an opt-out stops feedback requests even where it would let other transactional SMS through
        if private.consent_status(pt, 'sms') in ('opted_out', 'opted_out_all') then
            perform private.feedback_skip(r.id, 'opted_out');
            continue;
        end if;
        gate := private.message_reserve(r.institution_id, pt, 'sms', 'transactional', 'system', r.id::text, 'feedback', now());
        if not coalesce((gate ->> 'allow')::boolean, false) then
            perform private.feedback_skip(r.id, coalesce(gate ->> 'reason', 'blocked'));
            continue;
        end if;

        v_lang := coalesce(private.setting(r.institution_id, 'comms_default_language') #>> '{}', 'bn');
        if v_lang not in ('bn', 'en') then
            v_lang := 'bn';
        end if;
        select i.slug, case when v_lang = 'en' then i.name else coalesce(i.name_bn, i.name) end into inst_slug, inst_name
        from public.institutions i where i.id = r.institution_id;
        tok := rtrim(translate(encode(extensions.gen_random_bytes(16), 'base64'), '+/', '-_'), '=');
        body := left(btrim(replace(replace(replace(replace(cfg ->> ('message_' || v_lang),
            '{feedback_link}', 'https://' || host || '/i/' || inst_slug || '/f/' || tok),
            '{institution_name}', inst_name),
            '{first_name}', coalesce(split_part(btrim(l.name), ' ', 1), '')),
            '{name}', coalesce(btrim(l.name), ''))), 1600);

        select b.id into bid from public.sms_batches b
        where b.institution_id = r.institution_id and b.audience = 'feedback' and b.status = 'sending'
          and b.provider_id = prov and b.sender_ref = s.id
          and b.created_at >= ((now() at time zone private.inst_tz(r.institution_id))::date::timestamp
                               at time zone private.inst_tz(r.institution_id))
        order by b.created_at desc limit 1;
        if bid is null then
            insert into public.sms_batches (institution_id, audience, name, message, sender_ref, sender_text, sender_kind, provider_id)
            values (r.institution_id, 'feedback', 'Applicant feedback', left(cfg ->> ('message_' || v_lang), 1000),
                s.id, s.sender_id, s.kind, prov)
            returning id into bid;
        end if;
        insert into public.sms_messages (institution_id, batch_id, lead_id, name, phone, body, parts, ledger_id, not_before)
        values (r.institution_id, bid, l.id, left(l.name, 120), phone, body, public.sms_parts(body), (gate ->> 'ledger_id')::bigint,
            nullif(gate ->> 'not_before', '')::timestamptz)
        returning id into mid;
        update public.sms_batches set total = total + 1 where id = bid;

        update public.applicant_feedback_requests
        set status = 'sent', token_hash = private.sha256_hex(tok), lang = v_lang, channel = 'sms', message_id = mid,
            sent_at = now(), expires_at = now() + interval '14 days'
        where id = r.id;
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (r.institution_id, r.lead_id, null, 'feedback_sent', jsonb_build_object('kind', r.kind, 'channel', 'sms'));
        n := n + 1;
    end loop;
    return n;
end
$$;

-- ---------------------------------------------------------------------------
-- The public page /i/<slug>/f/<token> (anon). No internal ids and no personal data go out.
-- ---------------------------------------------------------------------------

create or replace function private.feedback_by_token(p_token text)
returns public.applicant_feedback_requests
language sql
stable
security definer
set search_path = ''
as $$
    select r.* from public.applicant_feedback_requests r
    join public.institutions i on i.id = r.institution_id and i.status in ('trial', 'active', 'past_due', 'grace')
    where p_token ~ '^[A-Za-z0-9_-]{16,64}$' and r.token_hash = private.sha256_hex(p_token) and r.status in ('sent', 'answered')
$$;

create or replace function public.public_feedback_info(p_token text)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    r public.applicant_feedback_requests := private.feedback_by_token(p_token);
    cfg jsonb;
    i public.institutions;
    brand jsonb;
begin
    if r.id is null then
        return jsonb_build_object('state', 'invalid');
    end if;
    select * into i from public.institutions where id = r.institution_id;
    brand := coalesce(private.setting(r.institution_id, 'branding'), '{}');
    if r.status = 'answered' then
        return jsonb_strip_nulls(jsonb_build_object('state', 'done', 'institution', i.name, 'institution_bn', i.name_bn));
    end if;
    if r.expires_at <= now() then
        return jsonb_strip_nulls(jsonb_build_object('state', 'expired', 'institution', i.name, 'institution_bn', i.name_bn));
    end if;
    if r.opened_at is null then
        update public.applicant_feedback_requests set opened_at = now() where id = r.id;
    end if;
    cfg := private.setting(r.institution_id, 'applicant_feedback');
    return jsonb_strip_nulls(jsonb_build_object(
        'state', 'open',
        'institution', i.name,
        'institution_bn', i.name_bn,
        'short_name', nullif(brand ->> 'short_name', ''),
        'lang', coalesce(r.lang, 'bn'),
        'question_en', replace(cfg ->> 'question_en', '{institution_name}', i.name),
        'question_bn', replace(cfg ->> 'question_bn', '{institution_name}', coalesce(i.name_bn, i.name)),
        'ask_comment', coalesce((cfg ->> 'ask_comment')::boolean, true)));
end
$$;

-- Single use; ≤ 300 answers per institution per 10 minutes. Errors: invalid, expired, done, busy.
create or replace function public.public_feedback_submit(p_token text, p_rating integer, p_comment text default null,
    p_contact_ok boolean default false)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    r public.applicant_feedback_requests := private.feedback_by_token(p_token);
    cfg jsonb;
    v_comment text := nullif(btrim(coalesce(p_comment, '')), '');
    lvl integer;
    who uuid;
    tl uuid;
    lead_name text;
    host_name text;
begin
    if r.id is null then
        return jsonb_build_object('ok', false, 'error', 'invalid');
    end if;
    if r.status = 'answered' then
        return jsonb_build_object('ok', false, 'error', 'done');
    end if;
    if r.expires_at <= now() then
        return jsonb_build_object('ok', false, 'error', 'expired');
    end if;
    if p_rating is null or p_rating not between 1 and 5 or length(coalesce(v_comment, '')) > 500 then
        return jsonb_build_object('ok', false, 'error', 'invalid');
    end if;
    if (select count(*) from public.public_form_hits where institution_id = r.institution_id and form_key = 'feedback'
        and at > now() - interval '10 minutes') >= 300 then
        return jsonb_build_object('ok', false, 'error', 'busy');
    end if;
    insert into public.public_form_hits (institution_id, form_key) values (r.institution_id, 'feedback');
    cfg := private.setting(r.institution_id, 'applicant_feedback');
    if not coalesce((cfg ->> 'ask_comment')::boolean, true) then
        v_comment := null;
    end if;
    update public.applicant_feedback_requests
    set status = 'answered', rating = p_rating, comment = v_comment, contact_ok = coalesce(p_contact_ok, false),
        submitted_at = now(), opened_at = coalesce(opened_at, now())
    where id = r.id and status = 'sent';
    if not found then
        return jsonb_build_object('ok', false, 'error', 'done');
    end if;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (r.institution_id, r.lead_id, null, 'feedback_received', jsonb_strip_nulls(jsonb_build_object(
        'kind', r.kind, 'rating', p_rating, 'comment', left(v_comment, 200), 'contact_ok', coalesce(p_contact_ok, false))));

    -- a low rating tells the host's Team Lead and the admins
    lvl := coalesce((cfg ->> 'low_alert')::int, 2);
    if lvl > 0 and p_rating <= lvl then
        select name into lead_name from public.leads where id = r.lead_id;
        select coalesce(full_name, '—') into host_name from public.profiles where id = r.host_user_id;
        tl := case when r.host_user_id is not null then private.rule_team_lead(r.institution_id, r.host_user_id) end;
        for who in
            select m.user_id from public.memberships m
            where m.institution_id = r.institution_id and m.status = 'active'
              and (m.user_id = tl or private.user_has_permission(r.institution_id, m.user_id, 'settings.manage'))
        loop
            perform private.notify_i18n(r.institution_id, who, 'applicant_feedback',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '⭐ ' || p_rating || '/5 after the campus visit with ' || coalesce(host_name, '—'),
                        'body', coalesce(lead_name, '') || coalesce(' · ' || left(v_comment, 120), '')),
                    'bn', jsonb_build_object('title', '⭐ ' || p_rating || '/5 · ' || coalesce(host_name, '—') || '-এর সাথে ক্যাম্পাস ভিজিটের পর',
                        'body', coalesce(lead_name, '') || coalesce(' · ' || left(v_comment, 120), ''))),
                jsonb_build_object('lead_id', r.lead_id), 'feedback:' || r.id, false);
        end loop;
    end if;
    return jsonb_build_object('ok', true);
end
$$;

-- ---------------------------------------------------------------------------
-- Settings → Applicant feedback
-- ---------------------------------------------------------------------------

-- The screen: the setting, whether SMS and the link are ready, and the last 30 days (sent, answered,
-- average, 1–5 counts, latest comments on leads the person may see).
create or replace function public.applicant_feedback_settings()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    def public.setting_definitions;
    cur public.app_settings;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Not a member of this institution.' using errcode = '42501';
    end if;
    select * into def from public.setting_definitions where key = 'applicant_feedback';
    select * into cur from public.app_settings where institution_id = inst and key = 'applicant_feedback';
    return jsonb_build_object(
        'value', def.default_value || coalesce(cur.value, '{}'::jsonb),
        'version', coalesce(cur.version, 0),
        'can_edit', public.has_permission('settings.manage'),
        'sms_ready', private.sms_ready(inst) is not null and coalesce((private.sms_cfg(inst) ->> 'enabled')::boolean, false),
        'link_ready', exists (select 1 from private.platform_config where key = 'web_host'),
        'summary', (
            select jsonb_build_object(
                'sent', count(*) filter (where r.status in ('sent', 'answered')),
                'answered', count(*) filter (where r.status = 'answered'),
                'average', round(avg(r.rating), 1),
                'counts', jsonb_build_array(
                    count(*) filter (where r.rating = 1), count(*) filter (where r.rating = 2), count(*) filter (where r.rating = 3),
                    count(*) filter (where r.rating = 4), count(*) filter (where r.rating = 5)))
            from public.applicant_feedback_requests r
            where r.institution_id = inst and r.created_at > now() - interval '30 days'),
        'latest', coalesce((
            select jsonb_agg(x order by x ->> 'at' desc)
            from (
                select jsonb_strip_nulls(jsonb_build_object('lead_id', l.id, 'lead', l.name, 'rating', r.rating,
                    'comment', r.comment, 'contact_ok', r.contact_ok, 'at', r.submitted_at)) as x
                from public.applicant_feedback_requests r
                join public.leads l on l.id = r.lead_id
                where r.institution_id = inst and r.status = 'answered'
                  and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)
                order by r.submitted_at desc
                limit 5) t), '[]'::jsonb));
end
$$;

create or replace function public.applicant_feedback_save(p jsonb, p_version integer)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    v jsonb;
begin
    if not public.has_permission('settings.manage') then
        raise exception 'Only admins can change these settings.' using errcode = '42501';
    end if;
    if jsonb_typeof(p) <> 'object' then
        raise exception 'Settings are not valid.' using errcode = '22023';
    end if;
    v := (select default_value from public.setting_definitions where key = 'applicant_feedback') || p;
    if position('{feedback_link}' in coalesce(v ->> 'message_en', '')) = 0
       or position('{feedback_link}' in coalesce(v ->> 'message_bn', '')) = 0 then
        raise exception 'Both messages must contain {feedback_link}.' using errcode = '22023';
    end if;
    if coalesce((v ->> 'enabled')::boolean, false) then
        if jsonb_array_length(coalesce(v -> 'ask_after', '[]')) = 0 then
            raise exception 'Choose when to ask.' using errcode = '22023';
        end if;
        if private.sms_ready(inst) is null or not coalesce((private.sms_cfg(inst) ->> 'enabled')::boolean, false) then
            raise exception 'Set up SMS first (Settings → SMS), or keep feedback requests off.' using errcode = '22023';
        end if;
    end if;
    perform public.set_setting('applicant_feedback', v, p_version);
    return public.applicant_feedback_settings();
end
$$;

do $$
begin
    if exists (select 1 from pg_extension where extname = 'pg_cron') then
        perform cron.schedule('feedback-tick', '*/5 * * * *', 'select private.feedback_tick()');
    end if;
end
$$;

revoke execute on function private.feedback_due(uuid, text, timestamptz), private.feedback_on_visit(), private.feedback_skip(uuid, text),
    private.feedback_tick(), private.feedback_by_token(text) from public, anon, authenticated;
revoke execute on function public.public_feedback_info(text), public.public_feedback_submit(text, integer, text, boolean) from public;
grant execute on function public.public_feedback_info(text), public.public_feedback_submit(text, integer, text, boolean) to anon, authenticated;
revoke execute on function public.applicant_feedback_settings(), public.applicant_feedback_save(jsonb, integer) from public, anon;
grant execute on function public.applicant_feedback_settings(), public.applicant_feedback_save(jsonb, integer) to authenticated;
