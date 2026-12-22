-- D318: applicants pay with the institution's own gateway account (§6.4.4 6, §3.18).

update public.setting_definitions set schema = jsonb_set(schema, '{properties,payments,properties,gateway,properties,live}', '{"type": "boolean"}')
where key = 'fees';
update public.setting_definitions set
    schema = jsonb_set(schema, '{properties,payment_on}', '{"type": "boolean"}'),
    default_value = default_value || '{"payment_on": true}'
where key = 'self_service';

-- The merchant keys of an institution. Nobody reads them back; only the Edge Functions get them.
-- lint: platform-table fee_gateway_keys
create table private.fee_gateway_keys (
    tenant_id uuid not null references public.institutions (id) on delete cascade,
    gateway text not null,
    keys jsonb not null check (jsonb_typeof(keys) = 'object'),
    hint text,
    updated_at timestamptz not null default now(),
    primary key (tenant_id, gateway)
);
alter table private.fee_gateway_keys enable row level security;
revoke all on private.fee_gateway_keys from public, anon, authenticated;

-- One try to pay a link. The gateway's payment id is in ref (<gateway>:<id>).
create table public.payment_attempts (
    id uuid primary key default gen_random_uuid(),
    institution_id uuid not null references public.institutions (id) on delete cascade,
    link_id uuid not null references public.payment_links (id) on delete cascade,
    gateway text not null check (length(gateway) <= 20),
    live boolean not null,
    ref text not null unique check (length(ref) <= 120),
    amount numeric(12, 2) not null,
    status text not null default 'pending' check (status in ('pending', 'succeeded', 'failed')),
    txn text check (length(txn) <= 100),
    reason text check (length(reason) <= 300),
    created_at timestamptz not null default now(),
    finished_at timestamptz
);
create index payment_attempts_link_idx on public.payment_attempts (link_id, created_at);
create index payment_attempts_inst_idx on public.payment_attempts (institution_id, created_at desc);
alter table public.payment_attempts enable row level security;
revoke all on public.payment_attempts from public, anon, authenticated;

-- The keys each gateway needs. A gateway that is not here has no adapter yet.
create or replace function private.gateway_keys(p_gateway text)
returns text[]
language sql
immutable
set search_path = ''
as $$
    select case p_gateway when 'bkash' then array['app_key', 'app_secret', 'username', 'password'] end
$$;

create or replace function private.fee_gateway_ready(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select private.module_enabled(p_institution_id, 'online_payment') and exists (select 1 from private.fee_gateway_keys x
        where x.tenant_id = p_institution_id and x.gateway = private.gateway_cfg(p_institution_id) ->> 'provider'
          and private.gateway_keys(x.gateway) is not null)
$$;

-- Applicants are only asked to pay on their own page when the money is real.
create or replace function private.fee_gateway_live(p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select private.fee_gateway_ready(p_institution_id) and coalesce((private.gateway_cfg(p_institution_id) ->> 'live')::boolean, false)
$$;

create or replace function private.fee_gateway_admin()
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
        raise exception 'Only admins can change online payment.' using errcode = '42501';
    end if;
    return inst;
end
$$;

-- Settings, Online payment: what is set, without the keys, and the last tries.
create or replace function public.fee_gateway_get()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := private.fee_gateway_admin();
    g jsonb := private.gateway_cfg(inst);
begin
    return jsonb_build_object(
        'provider', g ->> 'provider', 'label', g ->> 'label', 'live', coalesce((g ->> 'live')::boolean, false),
        'link_hours', coalesce((g ->> 'link_hours')::int, 72), 'ready', private.fee_gateway_ready(inst),
        'can_edit', public.can_write(), 'module_on', private.module_enabled(inst, 'online_payment'),
        'gateways', (select jsonb_agg(jsonb_build_object('key', p, 'name', private.gateway_label(jsonb_build_object('provider', p)),
                'fields', to_jsonb(private.gateway_keys(p)),
                'hint', (select x.hint from private.fee_gateway_keys x where x.tenant_id = inst and x.gateway = p)) order by o)
            from unnest(array['bkash', 'nagad', 'sslcommerz']) with ordinality u(p, o) where private.gateway_keys(p) is not null),
        'recent', coalesce((select jsonb_agg(jsonb_build_object('at', a.created_at, 'lead_id', a.lead_id, 'lead', a.lead, 'amount', a.amount,
                'status', a.status, 'reason', a.reason, 'live', a.live) order by a.created_at desc)
            from (select x.*, l.id as lead_id, l.name as lead from public.payment_attempts x join public.payment_links k on k.id = x.link_id
                  join public.leads l on l.id = k.lead_id where x.institution_id = inst order by x.created_at desc limit 20) a), '[]'));
end
$$;

-- {provider, label, live, link_hours, keys: {…}}. Keys left empty keep the stored ones. provider null turns online payment off.
create or replace function public.fee_gateway_save(p jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := private.fee_gateway_admin();
    v_gw text := nullif(p ->> 'provider', '');
    need text[] := private.gateway_keys(v_gw);
    v_new jsonb;
    v_all jsonb;
    cur public.app_settings;
    v_fees jsonb;
begin
    if not public.can_write() then
        raise exception 'This institution is read-only.' using errcode = '42501';
    end if;
    v_fees := private.fee_cfg(inst);
    select * into cur from public.app_settings where institution_id = inst and key = 'fees';
    if v_gw is null then
        delete from private.fee_gateway_keys where tenant_id = inst;
        perform public.set_setting('fees', v_fees #- '{payments,gateway}', coalesce(cur.version, 0));
        return;
    end if;
    if need is null then
        raise exception 'This gateway can''t be used yet.' using errcode = '22023';
    end if;
    select coalesce(jsonb_object_agg(e.key, btrim(e.value)), '{}') into v_new
    from jsonb_each_text(coalesce(p -> 'keys', '{}')) e where e.key = any (need) and btrim(coalesce(e.value, '')) <> '';
    if exists (select 1 from jsonb_each_text(v_new) e where length(e.value) > 4000) then
        raise exception 'A key is too long.' using errcode = '22023';
    end if;
    v_all := coalesce((select x.keys from private.fee_gateway_keys x where x.tenant_id = inst and x.gateway = v_gw), '{}') || v_new;
    if not v_all ?& need then
        raise exception 'Please fill in every key.' using errcode = '22023';
    end if;
    insert into private.fee_gateway_keys (tenant_id, gateway, keys, hint)
    values (inst, v_gw, v_all, '…' || right(v_all ->> need[1], 4))
    on conflict (tenant_id, gateway) do update set keys = excluded.keys, hint = excluded.hint, updated_at = now();
    perform public.set_setting('fees', jsonb_set(jsonb_set(v_fees, '{payments}', coalesce(v_fees -> 'payments', '{}')), '{payments,gateway}',
        jsonb_strip_nulls(jsonb_build_object('provider', v_gw, 'label', nullif(left(btrim(coalesce(p ->> 'label', '')), 30), ''),
            'live', coalesce((p ->> 'live')::boolean, false),
            'link_hours', least(greatest(coalesce((p ->> 'link_hours')::int, 72), 1), 168)))), coalesce(cur.version, 0));
    if v_new <> '{}' then
        perform private.audit(inst, 'fees.gateway_keys', 'setting', v_gw, null, jsonb_build_object('gateway', v_gw, 'keys_changed', true));
    end if;
end
$$;

-- What a lead still has to pay before or at the admission, less the links already open.
create or replace function private.fee_due(p_lead_id uuid)
returns table (course_id uuid, due numeric, head text)
language sql
stable
security definer
set search_path = ''
as $$
    select c.id, (private.neg_numbers(n.id) ->> 'final')::numeric - private.lead_paid(l.id, c.id)
            - coalesce((select sum(k.amount) from public.payment_links k
                        where k.lead_id = l.id and k.course_id = c.id and k.status = 'open' and k.expires_at > now()), 0),
        case when l.admitted_at is null then 'Form fee' else 'Admission fee' end
    from public.leads l
    join public.courses c on c.id = coalesce(l.admitted_course_id, (private.lead_main_neg(l.id)).course_id)
    join public.lead_negotiations n on n.lead_id = l.id and n.course_id = c.id
    where l.id = p_lead_id and private.stage_kind(l.stage_id) in ('open', 'won')
$$;

-- The applicant pays what is due from their own page: a link is made (or the open one used) and its token returned.
create or replace function public.self_pay_start(p_token text, p_session text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads;
    ses_link public.self_service_links := private.self_link(p_token);
    d record;
    v_token text;
begin
    -- also after the admission, while the link lives, so this does not use self_open_lead
    if ses_link.id is null or not private.self_session_ok(ses_link.id, p_session) then
        return jsonb_build_object('ok', false, 'error', 'code');
    end if;
    select * into l from public.leads where id = ses_link.lead_id for update;
    select x.token into v_token from public.payment_links x where x.lead_id = l.id and x.status = 'open' and x.expires_at > now()
    order by x.created_at desc limit 1;
    if v_token is not null then
        return jsonb_build_object('ok', true, 'pay', v_token);
    end if;
    select * into d from private.fee_due(l.id);
    if not private.fee_gateway_live(l.institution_id) or not (private.self_cfg(l.institution_id) ->> 'payment_on')::boolean
       or coalesce(d.due, 0) <= 0 then
        return jsonb_build_object('ok', false, 'error', 'closed');
    end if;
    insert into public.payment_links (institution_id, lead_id, course_id, head, amount, token, expires_at)
    values (l.institution_id, l.id, d.course_id, d.head, d.due, private.random_token(), now() + interval '24 hours')
    returning token into v_token;
    insert into public.lead_activity (institution_id, lead_id, action, details)
    values (l.institution_id, l.id, 'self_payment_started', jsonb_build_object('amount', d.due, 'head', d.head));
    return jsonb_build_object('ok', true, 'pay', v_token);
end
$$;

-- For the Edge Function fee-pay: is this link payable, and with which keys.
create or replace function public.fee_pay_begin(p_token text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    k public.payment_links;
    g jsonb;
begin
    select * into k from public.payment_links where token = p_token and status = 'open' and expires_at > now();
    if k.id is null then
        raise exception 'Unknown payment link.' using errcode = 'P0002';
    end if;
    if not private.fee_gateway_ready(k.institution_id) then
        raise exception 'Online payment is turned off.' using errcode = '22023';
    end if;
    if (select count(*) from public.payment_attempts a where a.link_id = k.id and a.created_at > now() - interval '1 hour') >= 10 then
        raise exception 'Too many tries for this link. Wait an hour or pay at the office.' using errcode = '54000';
    end if;
    g := private.gateway_cfg(k.institution_id);
    return jsonb_build_object('number', private.fee_pay_number(k.id), 'amount', k.amount, 'gateway', g ->> 'provider',
        'live', coalesce((g ->> 'live')::boolean, false),
        'keys', (select x.keys from private.fee_gateway_keys x where x.tenant_id = k.institution_id and x.gateway = g ->> 'provider'));
end
$$;

-- The number the gateway shows for this link.
create or replace function private.fee_pay_number(p_link uuid)
returns text
language sql
immutable
set search_path = ''
as $$
    select 'PL' || upper(left(replace(p_link::text, '-', ''), 14))
$$;

create or replace function public.fee_pay_started(p_token text, p_gateway text, p_live boolean, p_ref text, p_amount numeric)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if split_part(p_ref, ':', 1) <> p_gateway then
        raise exception 'Bad reference.' using errcode = '22023';
    end if;
    insert into public.payment_attempts (institution_id, link_id, gateway, live, ref, amount)
    select k.institution_id, k.id, p_gateway, p_live, p_ref, p_amount from public.payment_links k where k.token = p_token;
end
$$;

-- The payer is back: which link this was, and the keys to ask the gateway with.
create or replace function public.fee_pay_lookup(p_ref text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('token', k.token, 'number', private.fee_pay_number(k.id), 'amount', a.amount, 'status', a.status,
        'live', a.live, 'keys', x.keys)
    from public.payment_attempts a
    join public.payment_links k on k.id = a.link_id
    left join private.fee_gateway_keys x on x.tenant_id = a.institution_id and x.gateway = a.gateway
    where a.ref = p_ref
$$;

-- What the gateway said when we asked it. A payment is recorded once; money that came twice goes to the admins.
create or replace function public.fee_pay_finish(p_ref text, p_status text, p_amount numeric, p_txn text, p_reason text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
    a public.payment_attempts;
    k public.payment_links;
    who uuid;
    v_name text;
begin
    select * into a from public.payment_attempts where ref = p_ref for update;
    if a.id is null or p_status not in ('succeeded', 'failed', 'pending') then
        raise exception 'Unknown payment.' using errcode = 'P0002';
    end if;
    if a.status = 'succeeded' then
        return 'succeeded';
    end if;
    update public.payment_attempts set status = p_status, txn = left(p_txn, 100), reason = left(p_reason, 300),
        finished_at = case when p_status <> 'pending' then now() end
    where id = a.id;
    if p_status <> 'succeeded' then
        return p_status;
    end if;
    select * into k from public.payment_links where id = a.link_id for update;
    if not a.live then
        -- a test payment never makes a receipt
        update public.payment_attempts set reason = 'Test payment: no receipt.' where id = a.id;
        return 'succeeded';
    end if;
    if k.status in ('paid', 'review') and k.gateway_txn is distinct from btrim(p_txn) then
        update public.payment_attempts set reason = 'Paid twice: this link was already paid.' where id = a.id;
        select name into v_name from public.leads where id = k.lead_id;
        for who in
            select m.user_id from public.memberships m join public.roles r on r.institution_id = m.institution_id and r.key = m.role_key
            where m.institution_id = k.institution_id and m.status = 'active' and r.acts_as = 'admin'
        loop
            perform private.notify_i18n(k.institution_id, who, 'payment_link',
                jsonb_build_object(
                    'en', jsonb_build_object('title', '⚠ Paid twice online: ' || v_name,
                        'body', '৳' || p_amount || ' (' || a.gateway || ' ' || btrim(p_txn) || ') came in for a link that was already paid. Give it back or record it.'),
                    'bn', jsonb_build_object('title', '⚠ অনলাইনে দুবার পরিশোধ: ' || v_name,
                        'body', 'আগে পরিশোধ হওয়া লিংকে আবার ৳' || p_amount || ' এসেছে (' || a.gateway || ' ' || btrim(p_txn) || ')। ফেরত দিন বা হিসাবে তুলুন।')),
                jsonb_build_object('lead_id', k.lead_id), 'paylink-twice:' || a.id, true);
        end loop;
        return 'succeeded';
    end if;
    perform private.payment_link_settle(k.token, a.gateway, p_txn, p_amount);
    return 'succeeded';
end
$$;

create or replace function public.payment_link_public(p_token text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('institution', i.name, 'initial', upper(left(btrim(l.name), 1)), 'head', k.head, 'amount', k.amount,
        'status', case when k.status = 'open' and k.expires_at <= now() then 'expired' else k.status end,
        'expires_at', k.expires_at, 'gateway', private.gateway_label(private.gateway_cfg(k.institution_id)),
        'provider', private.gateway_cfg(k.institution_id) ->> 'provider',
        'test', not coalesce((private.gateway_cfg(k.institution_id) ->> 'live')::boolean, false),
        'gateway_ready', private.fee_gateway_ready(k.institution_id))
    from public.payment_links k
    join public.institutions i on i.id = k.institution_id
    join public.leads l on l.id = k.lead_id
    where k.token = p_token and length(p_token) between 20 and 64
$$;

create or replace function public.lead_payment_links(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    l public.leads := private.fee_lead(p_lead_id);
    g jsonb := private.gateway_cfg(l.institution_id);
begin
    return jsonb_build_object('online', g is not null, 'ready', private.fee_gateway_ready(l.institution_id), 'gateway', case when g is null then null else private.gateway_label(g) end,
        'can_create', private.fee_gateway_ready(l.institution_id) and public.can_take_payment() and public.can_write(),
        'rows', coalesce((select jsonb_agg(private.payment_link_row(k) order by k.created_at desc)
            from public.payment_links k where k.lead_id = l.id), '[]'));
end
$$;

create or replace function public.payment_link_create(p_lead_id uuid, p_amount numeric default null, p_head text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.fee_lead(p_lead_id);
    g jsonb := private.gateway_cfg(l.institution_id);
    v_course uuid;
    v_due numeric;
    v_amount numeric;
    v_open numeric;
    k public.payment_links;
begin
    if not (public.can_take_payment() and public.can_write()) then
        raise exception 'You can''t take payments.' using errcode = '42501';
    end if;
    if g is null then
        raise exception 'Online payment is not set up for this institution yet.' using errcode = '55000';
    end if;
    if not private.fee_gateway_ready(l.institution_id) then
        raise exception 'Add the gateway keys in Settings, Online payment first.' using errcode = '55000';
    end if;
    if private.stage_kind(l.stage_id) not in ('open', 'won') then
        raise exception 'This lead is closed. Payments are taken from open leads and admitted students.' using errcode = '55000';
    end if;
    v_course := coalesce(l.admitted_course_id, (private.lead_main_neg(l.id)).course_id);
    if v_course is null then
        raise exception 'Start the fee talk for a course first.' using errcode = '55000';
    end if;
    v_due := (private.neg_numbers((select id from public.lead_negotiations where lead_id = l.id and course_id = v_course)) ->> 'final')::numeric
        - private.lead_paid(l.id, v_course);
    select coalesce(sum(amount), 0) into v_open from public.payment_links
    where lead_id = l.id and course_id = v_course and status = 'open' and expires_at > now();
    v_amount := coalesce(p_amount, v_due - v_open);
    if v_amount is null or v_amount <= 0 then
        raise exception 'Nothing is due.' using errcode = '22023';
    end if;
    if v_amount + v_open > v_due then
        raise exception 'That is more than the amount due (৳%), counting open links.', greatest(v_due - v_open, 0) using errcode = '22023';
    end if;
    insert into public.payment_links (institution_id, lead_id, course_id, head, amount, token, expires_at, created_by)
    values (l.institution_id, l.id, v_course,
        coalesce(nullif(left(btrim(p_head), 60), ''), case when l.admitted_at is null then 'Form fee' else 'Admission fee' end),
        v_amount, private.random_token(), now() + make_interval(hours => coalesce((g ->> 'link_hours')::int, 72)), auth.uid())
    returning * into k;
    insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
    values (l.institution_id, l.id, auth.uid(), 'payment_link_sent', jsonb_build_object('link_id', k.id, 'amount', k.amount, 'head', k.head));
    return private.payment_link_row(k);
end
$$;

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
    can_upload boolean;
    tests jsonb;
    form public.self_forms;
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
    can_upload := unlocked and l.admitted_at is null and (cfg ->> 'papers_on')::boolean;
    -- what is still to do; the papers and the payment need an unlocked browser
    select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object('name', p.name, 'name_bn', p.name_bn,
               'about', p.description,
               'key', case when can_upload and lp.status is null then private.self_paper_key(k.id, p.id) end,
               'reason', case when lp.status is null and f.waiting = 0 then f.reason end,
               'files', case when unlocked and lp.status is null then f.files end,
               'state', coalesce(lp.status, case when f.waiting > 0 then 'waiting' when f.reason is not null then 'rejected'
                   when p.is_required then 'missing' else 'optional' end))) order by p.sort_order, p.name), '[]')
    into papers
    from public.admission_papers p
    left join public.lead_papers lp on lp.paper_id = p.id and lp.lead_id = l.id 
    left join lateral (
        select count(*) filter (where x.status = 'waiting') as waiting,
            (array_agg(x.reject_reason order by x.created_at desc) filter (where x.status = 'rejected'))[1] as reason,
            jsonb_agg(jsonb_build_object('key', private.self_paper_key(k.id, x.id), 'name', x.name) order by x.created_at)
                filter (where x.status = 'waiting') as files
        from public.lead_paper_files x where x.lead_id = l.id and x.paper_id = p.id) f on true
    where p.institution_id = k.institution_id and p.is_active
      and (cardinality(p.course_ids) = 0 or p.course_ids && l.course_ids or course = any (p.course_ids));
    select jsonb_build_object('head', x.head, 'amount', x.amount, 'expires_at', x.expires_at,
               'token', case when unlocked then x.token end)
    into pay
    from public.payment_links x where x.lead_id = l.id and x.status = 'open' and x.expires_at > now()
    order by x.created_at desc limit 1;
    if pay is null and private.fee_gateway_live(k.institution_id) and (cfg ->> 'payment_on')::boolean then
        -- nothing was sent: the applicant can pay what is due from here
        select jsonb_build_object('head', d.head, 'amount', d.due, 'can_start', unlocked) into pay
        from private.fee_due(l.id) d where d.due > 0;
    end if;
    select jsonb_build_object('result', o.result, 'confirm_by', o.offer_until, 'answer', o.answer,
        'can_answer', unlocked and o.result = 'selected' and o.answer is null and (cfg ->> 'offer_on')::boolean
            and coalesce(o.offer_until > now(), true),
        'late', o.answer is null and o.offer_until <= now(),
        'test', case when unlocked then o.test_name end,
        'fee', case when unlocked then l.fee_final end, 'discount', case when unlocked and l.fee_discount > 0 then l.fee_discount end)
    into offer
    from private.self_offer(l.id) o;
    tests := private.self_tests(k.id, l.id);
    select * into form from public.self_forms where lead_id = l.id;
    return out || jsonb_strip_nulls(jsonb_build_object(
        'form', case when l.admitted_at is null and (cfg ->> 'form_on')::boolean then
            case when form.submitted_at is not null then 'submitted' when form.saved_at is not null then 'draft' else 'todo' end end,
        'papers_missing', (select count(*) from jsonb_array_elements(papers) e where e ->> 'state' in ('missing', 'rejected')),
        'papers', case when unlocked then papers end,
        'payment', pay,
        'tests', case when unlocked and l.admitted_at is null then tests end,
        'tests_to_book', case when l.admitted_at is null then (select count(*) from jsonb_array_elements(tests) x
            where not x ? 'booked' and x -> 'slots' <> '[]') end,
        'offer', case when l.admitted_at is null then offer end));
end
$$;

revoke all on function private.gateway_keys(text), private.fee_gateway_ready(uuid), private.fee_gateway_live(uuid),
    private.fee_gateway_admin(), private.fee_due(uuid),
    private.fee_pay_number(uuid) from public, anon, authenticated;
revoke all on function public.fee_gateway_get(), public.fee_gateway_save(jsonb) from public, anon;
grant execute on function public.fee_gateway_get(), public.fee_gateway_save(jsonb) to authenticated;
revoke all on function public.self_pay_start(text, text) from public;
grant execute on function public.self_pay_start(text, text) to anon, authenticated;
revoke all on function public.fee_pay_begin(text), public.fee_pay_started(text, text, boolean, text, numeric), public.fee_pay_lookup(text),
    public.fee_pay_finish(text, text, numeric, text, text) from public, anon, authenticated;
grant execute on function public.fee_pay_begin(text), public.fee_pay_started(text, text, boolean, text, numeric), public.fee_pay_lookup(text),
    public.fee_pay_finish(text, text, numeric, text, text) to service_role;
