-- The offer letter and the conditions on the applicant's page (D365; the rest of D317).

update public.setting_definitions set
    schema = jsonb_set(schema, '{properties}', (schema -> 'properties') || '{"offer_letter": {"type": "boolean"},
        "offer_terms_bn": {"type": "string", "maxLength": 3000}, "offer_terms_en": {"type": "string", "maxLength": 3000}}'),
    default_value = default_value || '{"offer_letter": false, "offer_terms_bn": "", "offer_terms_en": ""}'
where key = 'self_service';

-- what the applicant had in front of them when they accepted
alter table public.offer_answers add column terms jsonb;

-- {"bn": …, "en": …} without the empty ones; null when there is no text
create or replace function private.offer_terms(p_institution_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select nullif(jsonb_strip_nulls(jsonb_build_object('bn', nullif(btrim(c ->> 'offer_terms_bn'), ''),
        'en', nullif(btrim(c ->> 'offer_terms_en'), ''))), '{}')
    from private.self_cfg(p_institution_id) c
$$;

-- Selected, not declined, and still in time or already accepted; and the institution lets them have it.
create or replace function private.self_offer_letter(p_lead public.leads, p_result text, p_answer text, p_until timestamptz)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce((private.self_cfg(p_lead.institution_id) ->> 'offer_letter')::boolean, false)
        and p_lead.admitted_at is null and p_result is not distinct from 'selected'
        and (p_answer = 'accepted' or (p_answer is null and coalesce(p_until > now(), true)))
        is true
$$;
revoke execute on function private.offer_terms(uuid), private.self_offer_letter(public.leads, text, text, timestamptz)
    from public, anon, authenticated;

create or replace function public.self_offer_answer(p_token text, p_session text, p_accept boolean, p_text text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads := private.self_open_lead(p_token, p_session);
    o record;
    ses public.self_service_sessions;
    v_text text := nullif(left(btrim(regexp_replace(coalesce(p_text, ''), '[[:cntrl:]]+', ' ', 'g')), case when p_accept then 80 else 200 end), '');
    who uuid;
    why public.lost_reasons;
    kind text;
begin
    if l.id is null then
        return jsonb_build_object('ok', false, 'error', 'code');
    end if;
    perform 1 from public.leads where id = l.id for update;
    select * into o from private.self_offer(l.id);
    select s.kind into kind from public.pipeline_stages s where s.id = l.stage_id;
    if p_accept is null or o.test_id is null or o.result <> 'selected' or kind <> 'open' or l.admitted_at is not null
       or not (private.self_cfg(l.institution_id) ->> 'offer_on')::boolean then
        return jsonb_build_object('ok', false, 'error', 'closed');
    end if;
    if o.answer is not null then
        return jsonb_build_object('ok', false, 'error', 'answered');
    end if;
    if o.offer_until <= now() then
        return jsonb_build_object('ok', false, 'error', 'late');
    end if;
    if p_accept and length(coalesce(v_text, '')) < 3 then
        return jsonb_build_object('ok', false, 'error', 'name');
    end if;
    if not p_accept and v_text is null then
        return jsonb_build_object('ok', false, 'error', 'reason');
    end if;
    select x.* into ses from public.self_service_sessions x where x.session_hash = private.sha256_hex(p_session);
    insert into public.offer_answers (institution_id, lead_id, test_id, merit_list_id, answer, typed_name, reason, phone_used, user_agent, terms)
    values (l.institution_id, l.id, o.test_id, o.merit_list_id, case when p_accept then 'accepted' else 'declined' end,
        case when p_accept then v_text end, case when not p_accept then v_text end, ses.phone_used, ses.user_agent,
        case when p_accept then private.offer_terms(l.institution_id) end);
    insert into public.lead_activity (institution_id, lead_id, action, details)
    values (l.institution_id, l.id, case when p_accept then 'self_offer_accepted' else 'self_offer_declined' end,
        jsonb_strip_nulls(jsonb_build_object('test_id', o.test_id, 'test', o.test_name,
            'name', case when p_accept then v_text end, 'reason', case when not p_accept then v_text end)));
    if not p_accept then
        select * into why from public.lost_reasons r
        where r.institution_id = l.institution_id and r.name = 'Declined offer' and r.parent_id is null limit 1;
        if why.id is null then
            insert into public.lost_reasons (institution_id, name, name_bn, group_key, sort_order)
            values (l.institution_id, 'Declined offer', 'ভর্তির প্রস্তাব নেননি', 'not_interested',
                (select coalesce(max(r.sort_order), 0) + 1 from public.lost_reasons r where r.institution_id = l.institution_id))
            returning * into why;
        end if;
        perform set_config('app.pipeline_action', 'on', true);
        perform set_config('app.stage_note', 'Not Now: Declined offer · ' || v_text, true);
        update public.leads set stage_id = private.stage_of_kind(l.institution_id, 'lost'), lost_reason_id = why.id, lost_sub_reason_id = null,
            lost_competitor_id = null, lost_competitor_text = null, lost_at = now(), lost_by = null, lost_note = v_text
        where id = l.id;
        perform set_config('app.stage_note', '', true);
        perform set_config('app.pipeline_action', 'off', true);
        update public.follow_ups set status = 'done', completed_at = now() where lead_id = l.id and status = 'pending';
    end if;
    -- the lead's person and their Team Lead
    for who in
        select l.assigned_to where l.assigned_to is not null
        union
        select m.team_lead_id from public.memberships m
        where m.institution_id = l.institution_id and m.user_id = l.assigned_to and m.team_lead_id is not null
    loop
        perform private.notify_i18n(l.institution_id, who, 'self_service',
            jsonb_build_object('en', jsonb_build_object('title', case when p_accept then '✅ An applicant accepted the offer' else '✕ An applicant declined the offer' end,
                                   'body', l.name || case when p_accept then '' else ' · ' || v_text end),
                               'bn', jsonb_build_object('title', case when p_accept then '✅ আবেদনকারী ভর্তির প্রস্তাব নিয়েছেন' else '✕ আবেদনকারী ভর্তির প্রস্তাব ফিরিয়ে দিয়েছেন' end,
                                   'body', l.name || case when p_accept then '' else ' · ' || v_text end)),
            jsonb_build_object('lead_id', l.id), 'offer:' || o.test_id || ':' || l.id, false);
    end loop;
    return jsonb_build_object('ok', true);
end
$$;

create or replace function public.self_document(p_token text, p_session text, p_key text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    k public.self_service_links := private.self_link(p_token);
    pay public.fee_payments;
    d public.issued_documents;
    l public.leads;
    o record;
begin
    if k.id is null or not private.self_session_ok(k.id, p_session) then
        return null;
    end if;
    -- the offer letter, made on first opening when the institution lets selected applicants have it (D365)
    if p_key = 'offer' then
        select * into l from public.leads where id = k.lead_id;
        select * into o from private.self_offer(l.id);
        if not private.self_offer_letter(l, o.result, o.answer, o.offer_until) then
            return null;
        end if;
        return private.document_make(l.id, 'offer_letter', null, (select x.language from public.issued_documents x
            where x.lead_id = l.id and x.doc_type = 'offer_letter' and x.status = 'valid' order by x.issued_at desc limit 1)) - 'id' - 'logo_path';
    end if;
    select * into pay from public.fee_payments p where p.lead_id = k.lead_id and p.voided_at is null and p.receipt_no is not null
        and private.self_paper_key(k.id, p.id) = p_key;
    if pay.id is not null then
        select * into d from public.issued_documents x where x.payment_id = pay.id;
        return private.document_make(k.lead_id, case pay.kind when 'refund' then 'refund_receipt' else 'receipt' end, pay.id, d.language)
            - 'id' - 'logo_path';
    end if;
    select * into d from public.issued_documents x where x.lead_id = k.lead_id and x.status = 'valid' and x.payment_id is null
        and private.self_paper_key(k.id, x.id) = p_key;
    if d.id is null then
        return null;
    end if;
    return private.document_make(k.lead_id, d.doc_type, d.test_id, d.language) - 'id' - 'logo_path';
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
    code_first boolean;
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
    -- a link from the public form (D333) says nothing about the lead before the code: anyone can type a number there
    code_first := not unlocked and (k.for_phone is not null or coalesce((cfg ->> 'require_otp_all')::boolean, false));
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
        'need_code', code_first,
        'institution', (select name from public.institutions where id = k.institution_id),
        'short_name', nullif(brand ->> 'short_name', ''),
        'phone', nullif(brand ->> 'phone', ''),
        'address', nullif(brand ->> 'address', ''),
        'first_name', case when unlocked or k.for_phone is null then split_part(btrim(l.name), ' ', 1) end,
        'counsellor', (select nullif(split_part(btrim(p.full_name), ' ', 1), '') from public.profiles p where p.id = l.assigned_to
                       and (unlocked or k.for_phone is null)),
        'expires_at', k.expires_at,
        'targets', (select coalesce(jsonb_agg(jsonb_build_object('key', t.key, 'masked', private.mask_phone(t.phone))), '[]')
                    from private.self_link_targets(k) t)));
    if code_first then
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
        'letter', case when unlocked and private.self_offer_letter(l, o.result, o.answer, o.offer_until) then true end,
        'terms', case when unlocked and o.result = 'selected' and o.answer is distinct from 'declined' then private.offer_terms(k.institution_id) end,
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
        'documents', case when unlocked then private.self_documents(k.id, l.id) end,
        'payment', pay,
        'tests', case when unlocked and l.admitted_at is null then tests end,
        'tests_to_book', case when l.admitted_at is null then (select count(*) from jsonb_array_elements(tests) x
            where not x ? 'booked' and x -> 'slots' <> '[]') end,
        'offer', case when l.admitted_at is null then offer end));
end
$$;
