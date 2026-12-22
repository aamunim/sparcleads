-- Rollback of 20270217000100_fee_gateway. The merchant keys and the list of tries are lost; payments and receipts stay.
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
        'gateway_ready', private.gateway_cfg(k.institution_id) is not null)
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
    return jsonb_build_object('online', g is not null, 'gateway', case when g is null then null else private.gateway_label(g) end,
        'can_create', g is not null and public.can_take_payment() and public.can_write(),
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

drop function public.fee_pay_finish(text, text, numeric, text, text);
drop function public.fee_pay_lookup(text);
drop function public.fee_pay_started(text, text, boolean, text, numeric);
drop function public.fee_pay_begin(text);
drop function private.fee_pay_number(uuid);
drop function public.self_pay_start(text, text);
drop function private.fee_due(uuid);
drop function public.fee_gateway_save(jsonb);
drop function public.fee_gateway_get();
drop function private.fee_gateway_admin();
drop function private.fee_gateway_live(uuid);
drop function private.fee_gateway_ready(uuid);
drop function private.gateway_keys(text);
drop table public.payment_attempts;
drop table private.fee_gateway_keys;
update public.app_settings set value = value - 'payment_on' where key = 'self_service';
update public.app_settings set value = value #- '{payments,gateway,live}' where key = 'fees';
update public.setting_definitions set schema = schema #- '{properties,payment_on}', default_value = default_value - 'payment_on'
where key = 'self_service';
update public.setting_definitions set schema = schema #- '{properties,payments,properties,gateway,properties,live}' where key = 'fees';
