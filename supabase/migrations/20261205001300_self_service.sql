-- 6-C: the applicant self-service link (spec §6.4, decisions D202). Staff send a secret link
-- /a/<token>; the applicant or guardian sees the status of the application without logging in
-- (steps, what is still to do, the office's contact) and, after a 6-digit SMS code, the papers
-- list and the payment link. It ends at Admission confirmed (Product boundary).
-- Not built yet (D202): form completion, paper upload, test booking, offer acceptance, in-page
-- gateway payment and downloads; the apply page's "Continue your application".

insert into public.setting_definitions (key, schema, default_value, description, write_permission) values
    ('self_service',
     '{"type": "object", "additionalProperties": false, "properties": {
        "expiry_days": {"type": "integer", "minimum": 7, "maximum": 90},
        "require_otp_all": {"type": "boolean"},
        "keep_after_not_now": {"type": "boolean"},
        "otp_per_day": {"type": "integer", "minimum": 0, "maximum": 5000}}}',
     '{"expiry_days": 30, "require_otp_all": false, "keep_after_not_now": false, "otp_per_day": 200}',
     'Applicant self-service link (§6.4): link life, OTP for everything, keep after Not Now, OTP SMS per day.',
     'settings.manage');

-- OTP messages go through the SMS company in use, one message per batch
alter table public.sms_batches drop constraint sms_batches_audience_check;
alter table public.sms_batches add constraint sms_batches_audience_check check (audience in ('leads', 'test', 'otp'));

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.self_service_links (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    lead_id uuid not null references public.leads (id) on delete cascade,
    token_hash text not null unique,
    created_by uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now(),
    expires_at timestamptz not null,
    revoked_at timestamptz,
    revoked_by uuid references auth.users (id) on delete set null,
    revoke_reason text check (revoke_reason in ('staff', 'new_link', 'deleted', 'merged', 'not_now', 'expired', 'admitted')),
    last_opened_at timestamptz,
    opens integer not null default 0,
    otp_locked_until timestamptz
);
-- one active link per lead
create unique index self_service_links_active_key on public.self_service_links (institution_id, lead_id) where revoked_at is null;
create index self_service_links_lead_idx on public.self_service_links (lead_id, created_at desc);
alter table public.self_service_links enable row level security;

create table public.self_service_sessions (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    link_id uuid not null references public.self_service_links (id) on delete cascade,
    session_hash text not null unique,
    phone_used text,
    user_agent text check (length(user_agent) <= 300),
    otp_verified_at timestamptz not null default now(),
    expires_at timestamptz not null,
    ended_at timestamptz
);
create index self_service_sessions_link_idx on public.self_service_sessions (link_id, otp_verified_at desc);
alter table public.self_service_sessions enable row level security;

create table public.self_service_otps (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    link_id uuid not null references public.self_service_links (id) on delete cascade,
    code_hash text not null,
    sent_to text not null,
    sent_at timestamptz not null default now(),
    expires_at timestamptz not null,
    tries integer not null default 0,
    used_at timestamptz
);
create index self_service_otps_link_idx on public.self_service_otps (link_id, sent_at desc);
create index self_service_otps_inst_idx on public.self_service_otps (institution_id, sent_at desc);
alter table public.self_service_otps enable row level security;

-- staff read their institution's rows through the RPCs below only
revoke all on public.self_service_links, public.self_service_sessions, public.self_service_otps from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

create or replace function private.self_cfg(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select (select default_value from public.setting_definitions where key = 'self_service')
        || coalesce(private.setting(p_institution_id, 'self_service'), '{}')
$$;

create or replace function private.mask_phone(p_phone text)
returns text
language sql
immutable
set search_path = ''
as $$
    select case when p_phone is null then null else left(p_phone, 3) || '•••••' || right(p_phone, 3) end
$$;

-- The active link for a raw token, or null (unknown, revoked, expired, module off, institution closed).
create or replace function private.self_link(p_token text)
returns public.self_service_links
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    k public.self_service_links;
begin
    if p_token is null or p_token !~ '^[A-Za-z0-9_-]{32,64}$' then
        return null;
    end if;
    select * into k from public.self_service_links
    where token_hash = private.sha256_hex(p_token) and revoked_at is null and expires_at > now();
    if k.id is null or not private.module_enabled(k.institution_id, 'self_service')
       or not exists (select 1 from public.institutions where id = k.institution_id and status in ('trial', 'active', 'past_due', 'grace')) then
        return null;
    end if;
    return k;
end
$$;

-- Numbers a code can go to: the applicant's and the guardians', each once.
create or replace function private.self_targets(p_lead uuid)
returns table (key text, phone text)
language sql
stable
security definer
set search_path = ''
as $$
    with n as (
        select 1 as o, public.bd_mobile(l.phone) as p from public.leads l where l.id = p_lead
        union all
        select 2, public.bd_mobile(l.guardian_phone) from public.leads l where l.id = p_lead
        union all
        select 3 + g.sort_order, public.bd_mobile(g.phone) from public.lead_guardians g where g.lead_id = p_lead
    ), d as (
        select distinct on (p) o, p from n where p is not null order by p, o
    )
    select 't' || row_number() over (order by o), p from d order by o
$$;

create or replace function private.self_session_ok(p_link uuid, p_session text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select p_session is not null and exists (
        select 1 from public.self_service_sessions s
        where s.link_id = p_link and s.session_hash = private.sha256_hex(p_session)
          and s.ended_at is null and s.expires_at > now())
$$;

-- One SMS through the SMS company in use and its default sender; false when SMS is not set up.
create or replace function private.self_sms(p_institution_id uuid, p_lead uuid, p_phone text, p_body text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    prov uuid := private.sms_ready(p_institution_id);
    s public.sms_senders;
    bid uuid;
    mid bigint;
begin
    if prov is null then
        return false;
    end if;
    select * into s from public.sms_senders where institution_id = p_institution_id and provider_id = prov and is_active
    order by is_default desc, created_at limit 1;
    if s.id is null then
        return false;
    end if;
    insert into public.sms_batches (institution_id, audience, name, message, sender_ref, sender_text, sender_kind, provider_id, total)
    values (p_institution_id, 'otp', 'Self-service code', p_body, s.id, s.sender_id, s.kind, prov, 1)
    returning id into bid;
    insert into public.sms_messages (institution_id, batch_id, lead_id, phone, body, parts)
    values (p_institution_id, bid, p_lead, p_phone, p_body, public.sms_parts(p_body))
    returning id into mid;
    perform private.sms_dispatch(mid);
    return true;
end
$$;

create or replace function private.self_revoke(p_lead uuid, p_reason text)
returns void
language sql
security definer
set search_path = ''
as $$
    update public.self_service_links set revoked_at = now(), revoked_by = auth.uid(), revoke_reason = p_reason
    where lead_id = p_lead and revoked_at is null
$$;

-- Deleting, merging away or (unless the setting keeps it) Not Now ends the link.
create or replace function private.leads_self_service_revoke()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    if new.deleted_at is not null and old.deleted_at is null then
        perform private.self_revoke(new.id, 'deleted');
    elsif new.merged_into is not null and old.merged_into is null then
        perform private.self_revoke(new.id, 'merged');
    elsif new.lost_at is not null and old.lost_at is null
          and not coalesce((private.self_cfg(new.institution_id) ->> 'keep_after_not_now')::boolean, false) then
        perform private.self_revoke(new.id, 'not_now');
    end if;
    return null;
end
$$;
create trigger leads_self_service_revoke after update of deleted_at, merged_into, lost_at on public.leads
    for each row execute function private.leads_self_service_revoke();

-- Daily: expired links, and links 30 days after the admission.
create or replace function private.self_service_expire()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    n integer;
    m integer;
begin
    update public.self_service_links set revoked_at = now(), revoke_reason = 'expired'
    where revoked_at is null and expires_at <= now();
    get diagnostics n = row_count;
    update public.self_service_links k set revoked_at = now(), revoke_reason = 'admitted'
    from public.leads l
    where k.lead_id = l.id and k.revoked_at is null and l.admitted_at < now() - interval '30 days';
    get diagnostics m = row_count;
    delete from public.self_service_otps where sent_at < now() - interval '7 days';
    delete from public.self_service_sessions where expires_at < now() - interval '90 days';
    return n + m;
end
$$;

do $$
begin
    if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
        create extension if not exists pg_cron;
        perform cron.schedule('self-service-expire', '15 21 * * *', 'select private.self_service_expire()');
    end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Staff
-- ---------------------------------------------------------------------------

create or replace function private.self_staff_lead(p_lead uuid)
returns public.leads
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    l public.leads;
begin
    select * into l from public.leads
    where id = p_lead and institution_id = public.current_institution_id() and deleted_at is null and merged_into is null;
    if l.id is null or not public.can_write() or not public.can_edit_lead(l.institution_id, l.assigned_to) then
        raise exception 'You cannot change this lead.' using errcode = '42501';
    end if;
    if not private.module_enabled(l.institution_id, 'self_service') then
        raise exception 'Applicant self-service is switched off.' using errcode = '22023';
    end if;
    return l;
end
$$;

-- A new link (the old one stops working). The token is returned once and kept only hashed.
create or replace function public.self_link_issue(p_lead uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.self_staff_lead(p_lead);
    tok text := private.random_token();
    exp timestamptz := now() + make_interval(days => (private.self_cfg(l.institution_id) ->> 'expiry_days')::int);
begin
    if l.admitted_at is not null and l.admitted_at < now() - interval '30 days' then
        raise exception 'This admission was confirmed more than 30 days ago.' using errcode = '22023';
    end if;
    perform private.self_revoke(l.id, 'new_link');
    insert into public.self_service_links (institution_id, lead_id, token_hash, created_by, expires_at)
    values (l.institution_id, l.id, private.sha256_hex(tok), auth.uid(), exp);
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (l.institution_id, l.id, auth.uid(), 'self_link_sent', jsonb_build_object('expires_at', exp));
    return jsonb_build_object('token', tok, 'expires_at', exp);
end
$$;

create or replace function public.self_link_revoke(p_lead uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.self_staff_lead(p_lead);
begin
    if exists (select 1 from public.self_service_links where lead_id = l.id and revoked_at is null) then
        perform private.self_revoke(l.id, 'staff');
        insert into public.lead_activity (institution_id, lead_id, user_id, action)
        values (l.institution_id, l.id, auth.uid(), 'self_link_revoked');
    end if;
end
$$;

-- End every unlocked browser of the active link (they need a new code).
create or replace function public.self_sessions_end(p_lead uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.self_staff_lead(p_lead);
    n integer;
begin
    update public.self_service_sessions s set ended_at = now()
    from public.self_service_links k
    where s.link_id = k.id and k.lead_id = l.id and s.ended_at is null;
    get diagnostics n = row_count;
    return n;
end
$$;

-- The lead page card: active or not, last opened, expiry, the last 20 unlocked browsers.
create or replace function public.self_link_status(p_lead uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
    k public.self_service_links;
begin
    select * into l from public.leads where id = p_lead and institution_id = inst and deleted_at is null;
    if l.id is null or not public.is_active_member() then
        raise exception 'This lead is not available.' using errcode = 'P0002';
    end if;
    select * into k from public.self_service_links where lead_id = l.id and revoked_at is null and expires_at > now();
    return jsonb_build_object(
        'on', private.module_enabled(inst, 'self_service'),
        'can_send', public.can_write() and public.can_edit_lead(inst, l.assigned_to),
        'active', k.id is not null,
        'created_at', k.created_at,
        'expires_at', k.expires_at,
        'last_opened_at', k.last_opened_at,
        'opens', coalesce(k.opens, 0),
        'sessions', (select coalesce(jsonb_agg(jsonb_build_object('at', s.otp_verified_at, 'phone', s.phone_used,
                         'device', s.user_agent, 'active', s.ended_at is null and s.expires_at > now()) order by s.otp_verified_at desc), '[]')
                     from (select s.* from public.self_service_sessions s join public.self_service_links x on x.id = s.link_id
                           where x.lead_id = l.id order by s.otp_verified_at desc limit 20) s));
end
$$;

-- ---------------------------------------------------------------------------
-- The applicant (anon)
-- ---------------------------------------------------------------------------

-- The status page. Without an unlocked browser it shows only the first name and step names
-- (unless the institution wants a code for everything); with one, the papers and the payment link.
create or replace function public.self_info(p_token text, p_session text default null, p_user_agent text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    k public.self_service_links := private.self_link(p_token);
    l public.leads;
    cfg jsonb;
    unlocked boolean;
    brand jsonb;
    cur public.pipeline_stages;
    course uuid;
    papers jsonb;
    pay jsonb;
    offer jsonb;
    out jsonb;
begin
    if k.id is null then
        return jsonb_build_object('active', false);
    end if;
    select * into l from public.leads where id = k.lead_id;
    cfg := private.self_cfg(k.institution_id);
    unlocked := private.self_session_ok(k.id, p_session);
    -- link previews only look; they are not counted as opens
    if coalesce(p_user_agent, '') !~* '(whatsapp|facebookexternalhit|bot|preview|slack|telegram)' then
        update public.self_service_links set opens = opens + 1, last_opened_at = now() where id = k.id;
        if k.last_opened_at is null
           or (k.last_opened_at at time zone 'Asia/Dhaka')::date < (now() at time zone 'Asia/Dhaka')::date then
            insert into public.lead_activity (institution_id, lead_id, action, details)
            values (k.institution_id, l.id, 'self_opened', '{}');
        end if;
    end if;
    brand := coalesce(private.setting(k.institution_id, 'branding'), '{}');
    select * into cur from public.pipeline_stages where id = l.stage_id;
    course := coalesce(l.admitted_course_id, l.pipeline_course_id, l.course_ids[1]);
    out := jsonb_strip_nulls(jsonb_build_object(
        'active', true,
        'unlocked', unlocked,
        'need_code', coalesce((cfg ->> 'require_otp_all')::boolean, false) and not unlocked,
        'institution', (select name from public.institutions where id = k.institution_id),
        'short_name', nullif(brand ->> 'short_name', ''),
        'phone', nullif(brand ->> 'phone', ''),
        'address', nullif(brand ->> 'address', ''),
        'first_name', split_part(btrim(l.name), ' ', 1),
        'counsellor', (select nullif(split_part(btrim(p.full_name), ' ', 1), '') from public.profiles p where p.id = l.assigned_to),
        'expires_at', k.expires_at,
        'targets', (select coalesce(jsonb_agg(jsonb_build_object('key', t.key, 'masked', private.mask_phone(t.phone))), '[]')
                    from private.self_targets(l.id) t)));
    if coalesce((cfg ->> 'require_otp_all')::boolean, false) and not unlocked then
        return out;
    end if;
    out := out || jsonb_strip_nulls(jsonb_build_object(
        'course', (select jsonb_build_object('name', c.name, 'name_bn', c.name_bn) from public.courses c where c.id = course),
        'year', (select y.name from public.academic_years y where y.id = l.academic_year_id),
        'admitted', l.admitted_at is not null and l.cancelled_at is null,
        'student_ref', case when unlocked and l.admitted_at is not null then l.student_ref end,
        'steps', (select coalesce(jsonb_agg(jsonb_build_object('name', s.name, 'name_bn', s.name_bn,
                      'state', case when l.admitted_at is not null or s.sort_order < cur.sort_order then 'done'
                                    when s.id = cur.id then 'current' else 'todo' end) order by s.sort_order), '[]')
                  from public.pipeline_stages s
                  where s.institution_id = k.institution_id and s.is_active and s.kind in ('open', 'won')
                    and (s.course_ids is null or cardinality(s.course_ids) = 0 or l.pipeline_course_id = any (s.course_ids)))));
    -- what is still to do; the papers and the payment need an unlocked browser
    select coalesce(jsonb_agg(jsonb_build_object('name', p.name, 'name_bn', p.name_bn,
               'state', coalesce(lp.status, case when p.is_required then 'missing' else 'optional' end)) order by p.sort_order, p.name), '[]')
    into papers
    from public.admission_papers p
    left join public.lead_papers lp on lp.paper_id = p.id and lp.lead_id = l.id and lp.returned_at is null
    where p.institution_id = k.institution_id and p.is_active
      and (cardinality(p.course_ids) = 0 or p.course_ids && l.course_ids or course = any (p.course_ids));
    select jsonb_build_object('head', x.head, 'amount', x.amount, 'expires_at', x.expires_at,
               'token', case when unlocked then x.token end)
    into pay
    from public.payment_links x where x.lead_id = l.id and x.status = 'open' and x.expires_at > now()
    order by x.created_at desc limit 1;
    select jsonb_build_object('result', e ->> 'status', 'confirm_by', m.offer_until)
    into offer
    from public.merit_lists m cross join lateral jsonb_array_elements(m.list) e
    where m.institution_id = k.institution_id and m.is_current and e ->> 'lead_id' = l.id::text
      and e ->> 'status' in ('selected', 'waitlist')
    order by m.published_at desc limit 1;
    return out || jsonb_strip_nulls(jsonb_build_object(
        'papers_missing', (select count(*) from jsonb_array_elements(papers) e where e ->> 'state' = 'missing'),
        'papers', case when unlocked then papers end,
        'payment', pay,
        'offer', case when l.admitted_at is null then offer end));
end
$$;

-- Send a code to one of the masked numbers. 3 an hour and 6 a day per link; a daily cap per institution.
create or replace function public.self_request_otp(p_token text, p_target text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    k public.self_service_links := private.self_link(p_token);
    v_phone text;
    code text;
    inst_name text;
begin
    if k.id is null then
        return jsonb_build_object('ok', false, 'error', 'inactive');
    end if;
    if k.otp_locked_until > now() then
        return jsonb_build_object('ok', false, 'error', 'locked');
    end if;
    select t.phone into v_phone from private.self_targets(k.lead_id) t where t.key = p_target;
    if v_phone is null then
        return jsonb_build_object('ok', false, 'error', 'no_phone');
    end if;
    if (select count(*) from public.self_service_otps where link_id = k.id and sent_at > now() - interval '1 hour') >= 3
       or (select count(*) from public.self_service_otps where link_id = k.id and sent_at > now() - interval '1 day') >= 6 then
        return jsonb_build_object('ok', false, 'error', 'too_many');
    end if;
    if (select count(*) from public.self_service_otps where institution_id = k.institution_id and sent_at > now() - interval '1 day')
       >= (private.self_cfg(k.institution_id) ->> 'otp_per_day')::int then
        return jsonb_build_object('ok', false, 'error', 'call_office');
    end if;
    code := lpad((floor(random() * 1000000))::int::text, 6, '0');
    select coalesce(nullif(private.setting(k.institution_id, 'branding') ->> 'short_name', ''), name) into inst_name
    from public.institutions where id = k.institution_id;
    if not private.self_sms(k.institution_id, k.lead_id, v_phone, code || ' — ' || inst_name || ' আবেদনের কোড। ৫ মিনিট কাজ করবে। কাউকে দেবেন না।') then
        return jsonb_build_object('ok', false, 'error', 'call_office');
    end if;
    insert into public.self_service_otps (institution_id, link_id, code_hash, sent_to, expires_at)
    values (k.institution_id, k.id, private.sha256_hex(k.id::text || ':' || code), private.mask_phone(v_phone), now() + interval '5 minutes');
    return jsonb_build_object('ok', true, 'masked', private.mask_phone(v_phone));
end
$$;

-- The code unlocks this browser for 24 hours: the session secret goes into an HttpOnly cookie.
-- 5 wrong tries lock the link's codes for 30 minutes. Each unlock extends the link's life.
create or replace function public.self_verify_otp(p_token text, p_code text, p_user_agent text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    k public.self_service_links := private.self_link(p_token);
    o public.self_service_otps;
    v_code text := translate(coalesce(p_code, ''), '০১২৩৪৫৬৭৮৯', '0123456789');
    sess text;
    cfg jsonb;
begin
    if k.id is null then
        return jsonb_build_object('ok', false, 'error', 'inactive');
    end if;
    if k.otp_locked_until > now() then
        return jsonb_build_object('ok', false, 'error', 'locked');
    end if;
    select * into o from public.self_service_otps
    where link_id = k.id and used_at is null and expires_at > now() order by sent_at desc limit 1 for update;
    if o.id is null then
        return jsonb_build_object('ok', false, 'error', 'expired');
    end if;
    if o.code_hash <> private.sha256_hex(k.id::text || ':' || btrim(v_code)) then
        update public.self_service_otps set tries = tries + 1 where id = o.id;
        if (select coalesce(sum(tries), 0) from public.self_service_otps where link_id = k.id and sent_at > now() - interval '30 minutes') >= 5 then
            update public.self_service_links set otp_locked_until = now() + interval '30 minutes' where id = k.id;
            return jsonb_build_object('ok', false, 'error', 'locked');
        end if;
        return jsonb_build_object('ok', false, 'error', 'wrong');
    end if;
    update public.self_service_otps set used_at = now() where id = o.id;
    sess := private.random_token();
    insert into public.self_service_sessions (institution_id, link_id, session_hash, phone_used, user_agent, expires_at)
    values (k.institution_id, k.id, private.sha256_hex(sess), o.sent_to, left(p_user_agent, 300), now() + interval '24 hours');
    cfg := private.self_cfg(k.institution_id);
    update public.self_service_links
    set expires_at = least(greatest(expires_at, now() + make_interval(days => (cfg ->> 'expiry_days')::int)),
                           created_at + interval '180 days')
    where id = k.id;
    insert into public.lead_activity (institution_id, lead_id, action, details)
    values (k.institution_id, k.lead_id, 'self_unlocked', jsonb_build_object('phone', o.sent_to));
    return jsonb_build_object('ok', true, 'session', sess, 'expires_at', now() + interval '24 hours');
end
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke all on function private.self_cfg(uuid), private.mask_phone(text), private.self_link(text), private.self_targets(uuid),
    private.self_session_ok(uuid, text), private.self_sms(uuid, uuid, text, text), private.self_revoke(uuid, text),
    private.leads_self_service_revoke(), private.self_service_expire(), private.self_staff_lead(uuid)
    from public, anon, authenticated;
revoke all on function public.self_link_issue(uuid), public.self_link_revoke(uuid), public.self_sessions_end(uuid),
    public.self_link_status(uuid) from public, anon;
grant execute on function public.self_link_issue(uuid), public.self_link_revoke(uuid), public.self_sessions_end(uuid),
    public.self_link_status(uuid) to authenticated;
revoke all on function public.self_info(text, text, text), public.self_request_otp(text, text),
    public.self_verify_otp(text, text, text) from public;
grant execute on function public.self_info(text, text, text), public.self_request_otp(text, text),
    public.self_verify_otp(text, text, text) to anon, authenticated;
