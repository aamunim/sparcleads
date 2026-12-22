-- D333: the applicant's page: receipts and letters to print, "Continue your application" after the public form (§6.4).

update public.setting_definitions set
    schema = jsonb_set(jsonb_set(schema, '{properties,continue_on}', '{"type": "boolean"}'), '{properties,continue_sms}', '{"type": "boolean"}'),
    default_value = default_value || '{"continue_on": true, "continue_sms": false}'
where key = 'self_service';

-- A link made by the public form keeps the number typed there: the code goes only to it, and before the code the page
-- shows nothing about the lead. It lives next to a link sent by staff.
alter table public.self_service_links add column for_phone text;
drop index public.self_service_links_active_key;
create unique index self_service_links_active_key on public.self_service_links (institution_id, lead_id)
    where revoked_at is null and for_phone is null;
create unique index self_service_links_form_key on public.self_service_links (institution_id, lead_id)
    where revoked_at is null and for_phone is not null;

create function private.self_link_targets(k public.self_service_links)
returns table (key text, phone text)
language sql
stable
security definer
set search_path = ''
as $$
    select 't1', k.for_phone where k.for_phone is not null
    union all
    select t.key, t.phone from private.self_targets(k.lead_id) t where k.for_phone is null
$$;

-- What the thank-you page of the apply form gets: {"continue": token}, or {} when it cannot work. A refused entry
-- (p_lead null) gets a token that opens nothing, so a bot learns nothing.
create function private.form_continue(p_institution_id uuid, p_fields jsonb, p_lead uuid, p_phone text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    cfg jsonb := private.self_cfg(p_institution_id);
    tok text := private.random_token();
    l public.leads;
    host text;
begin
    if not private.module_enabled(p_institution_id, 'self_service') or not coalesce((cfg ->> 'continue_on')::boolean, true)
       or private.sms_ready(p_institution_id) is null or nullif(p_fields ->> 'ref', '') is not null then
        return '{}';
    end if;
    if p_lead is null then
        return jsonb_build_object('continue', tok);
    end if;
    select * into l from public.leads where id = p_lead;
    if l.admitted_at < now() - interval '30 days'
       or (l.lost_at is not null and not coalesce((cfg ->> 'keep_after_not_now')::boolean, false)) then
        return jsonb_build_object('continue', tok);
    end if;
    update public.self_service_links set revoked_at = now(), revoke_reason = 'new_link'
    where lead_id = l.id and revoked_at is null and for_phone is not null;
    insert into public.self_service_links (institution_id, lead_id, token_hash, expires_at, for_phone)
    values (l.institution_id, l.id, private.sha256_hex(tok), now() + make_interval(days => (cfg ->> 'expiry_days')::int), p_phone);
    if coalesce((cfg ->> 'continue_sms')::boolean, false) then
        host := (select value from private.platform_config where key = 'web_host');
        if host is not null then
            perform private.self_sms(l.institution_id, l.id, p_phone, 'আপনার আবেদন চালিয়ে যান: https://' || host || '/a/' || tok);
        end if;
    end if;
    return jsonb_build_object('continue', tok);
end
$$;

-- The document itself, for a member (checked by document_issue) or for the applicant (self_document, D333).
create function private.document_make(p_lead uuid, p_doc_type text, p_ref uuid, p_language text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    l public.leads;
    inst uuid;
    lang text;
    tpl jsonb;
    d public.issued_documents;
    pay public.fee_payments;
    tm public.test_marks;
    t public.admission_tests;
    ml jsonb;
    slot public.test_slots;
    np public.number_patterns;
    v_number text;
    v_course uuid;
    brand jsonb;
    tz text;
    neg jsonb;
    vals jsonb;
begin
    select * into l from public.leads where id = p_lead;
    inst := l.institution_id;
    brand := coalesce(private.setting(inst, 'message_templates') -> 'institute', '{}');
    tz := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    lang := coalesce(p_language, case when private.setting(inst, 'language_defaults') ->> 'ui' = 'en' then 'en' else 'bn' end);
    if lang not in ('bn', 'en') then
        lang := 'bn';
    end if;
    v_course := coalesce(l.admitted_course_id, l.pipeline_course_id, l.course_ids[1]);

    if p_doc_type in ('receipt', 'refund_receipt') then
        select * into pay from public.fee_payments where id = p_ref and institution_id = inst and lead_id = l.id
            and kind = case when p_doc_type = 'receipt' then 'payment' else 'refund' end;
        if pay.id is null then
            raise exception 'Payment not found.' using errcode = 'P0002';
        end if;
        v_course := coalesce(pay.course_id, v_course);
        select * into d from public.issued_documents where institution_id = inst and payment_id = pay.id;
        v_number := pay.receipt_no;
    elsif p_doc_type = 'admit_card' then
        select * into tm from public.test_marks where test_id = p_ref and lead_id = l.id and institution_id = inst;
        if tm.lead_id is null then
            raise exception 'This lead is not registered for the test.' using errcode = 'P0002';
        end if;
        select * into t from public.admission_tests where id = tm.test_id;
        v_course := t.course_id;
        select * into d from public.issued_documents where institution_id = inst and doc_type = 'admit_card'
            and test_id = t.id and lead_id = l.id and status = 'valid';
        v_number := tm.admit_card_no;
    else
        if p_doc_type = 'admission_confirmation' and l.admitted_at is null then
            raise exception 'This lead is not admitted.' using errcode = '55000';
        end if;
        select * into d from public.issued_documents where institution_id = inst and doc_type = p_doc_type
            and lead_id = l.id and status = 'valid' order by issued_at desc limit 1;
    end if;

    if d.id is null then
        if v_number is null then
            select * into np from public.number_patterns where institution_id = inst and doc_type = p_doc_type;
            if np.id is null then
                -- the built-in pattern, counted like a saved one
                insert into public.number_patterns (institution_id, doc_type, pattern, scope)
                values (inst, p_doc_type, private.number_default(p_doc_type), 'year')
                on conflict (institution_id, doc_type) do nothing;
                select * into np from public.number_patterns where institution_id = inst and doc_type = p_doc_type;
            end if;
            v_number := (private.number_next(np, now(), v_course, true))[1];
        end if;
        insert into public.issued_documents (institution_id, doc_type, number, lead_id, payment_id, test_id, template_version,
            language, verify_token, holder_initial, status, voided_at)
        values (inst, p_doc_type, v_number, l.id, pay.id, t.id,
            (select version from public.document_templates where institution_id = inst and doc_type = p_doc_type and language = lang),
            lang, private.random_token(), upper(left(btrim(l.name), 1)),
            case when pay.voided_at is not null then 'void' else 'valid' end, pay.voided_at)
        returning * into d;
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, l.id, auth.uid(), 'document_issued', jsonb_build_object('document_id', d.id, 'doc_type', p_doc_type,
            'number', d.number));
    end if;

    select coalesce((select jsonb_build_object('page', x.page, 'copies', x.copies, 'blocks', x.blocks, 'version', x.version,
                        'language', x.language)
                     from public.document_templates x where x.institution_id = inst and x.doc_type = p_doc_type and x.language = lang),
                    private.document_default(p_doc_type, lang)) into tpl;
    if t.id is null and p_doc_type in ('offer_letter', 'seat_offer_letter') then
        -- the newest test this lead sat with a published merit list, for {merit_rank} and {offer_until}
        select * into t from public.admission_tests x where x.institution_id = inst
            and exists (select 1 from public.test_marks m where m.test_id = x.id and m.lead_id = l.id)
        order by x.held_at desc nulls last limit 1;
        select * into tm from public.test_marks where test_id = t.id and lead_id = l.id;
    end if;
    select * into slot from public.test_slots where id = tm.slot_id;
    if t.id is not null then
        select jsonb_build_object('rank', r ->> 'rank', 'marks', r ->> 'marks', 'offer_until', m.offer_until) into ml
        from public.merit_lists m cross join lateral jsonb_array_elements(m.list) r
        where m.test_id = t.id and m.is_current and r ->> 'lead_id' = l.id::text limit 1;
    end if;
    select private.neg_numbers(n.id) into neg from public.lead_negotiations n where n.lead_id = l.id and n.course_id = v_course;

    vals := jsonb_build_object(
        'name', l.name, 'first_name', split_part(btrim(l.name), ' ', 1), 'student_id', coalesce(l.student_ref, ''),
        'course', coalesce((select name from public.courses where id = v_course), ''),
        'course_bn', coalesce((select coalesce(name_bn, name) from public.courses where id = v_course), ''),
        'batch', coalesce((select name from public.batches where id = l.admitted_batch_id), ''),
        'year', coalesce((select name from public.academic_years where id = l.academic_year_id), ''),
        'institute', coalesce(nullif(brand ->> 'name', ''), (select name from public.institutions where id = inst)),
        'address', coalesce(brand ->> 'address', ''), 'office_phone', coalesce(brand ->> 'phone', ''),
        'my_name', coalesce((select full_name from public.profiles where id = coalesce(auth.uid(), d.issued_by)), ''),
        'doc_number', d.number, 'issued_date', to_char(d.issued_at at time zone tz, 'DD Mon YYYY'),
        'amount', coalesce(pay.amount, 0), 'receipt_no', coalesce(pay.receipt_no, ''), 'method', coalesce(pay.method, ''),
        'txn_id', coalesce(pay.txn_id, ''), 'paid_at', coalesce(to_char(pay.paid_at at time zone tz, 'DD Mon YYYY'), ''),
        'received_by', coalesce((select full_name from public.profiles where id = pay.received_by), ''),
        'fee_full', coalesce(neg ->> 'full', ''), 'fee_discount', coalesce(neg ->> 'discount', ''),
        'fee_final', coalesce(neg ->> 'final', ''), 'fee_paid', coalesce(l.fee_paid::text, ''), 'fee_due', coalesce(l.fee_due::text, ''),
        'admit_card_no', coalesce(tm.admit_card_no, ''), 'test_name', coalesce(t.name, ''),
        'test_at', coalesce(to_char(coalesce(slot.starts_at, t.held_at) at time zone tz, 'DD Mon YYYY HH12:MI AM'), ''), 'test_centre', coalesce(slot.place, t.centre, ''),
        'test_room', coalesce(tm.room, ''), 'merit_rank', coalesce(ml ->> 'rank', ''), 'merit_marks', coalesce(ml ->> 'marks', ''),
        'offer_until', coalesce(to_char((ml ->> 'offer_until')::timestamptz at time zone tz, 'DD Mon YYYY'), ''));
    return jsonb_build_object('id', d.id, 'doc_type', d.doc_type, 'number', d.number, 'status', d.status,
        'issued_at', d.issued_at, 'verify_token', d.verify_token, 'template', tpl, 'values', vals,
        'logo_path', (select case when b ? 'logo_path' then 'branding/' || inst || '/' || (b ->> 'logo_path') end
                      from (select private.setting(inst, 'branding') as b) x),
        'tables', jsonb_build_object(
            'payments', coalesce((select jsonb_agg(jsonb_build_object('receipt_no', x.receipt_no, 'kind', x.kind, 'amount', x.amount,
                    'method', x.method, 'paid_at', x.paid_at) order by x.paid_at)
                from public.fee_payments x where x.lead_id = l.id and x.voided_at is null), '[]'),
            'fees', coalesce(neg -> 'items', '[]'),
            'totals', jsonb_build_object('full', neg -> 'full', 'discount', neg -> 'discount', 'final', neg -> 'final',
                'paid', l.fee_paid, 'due', l.fee_due)));
end
$$;

-- What the applicant may open: every receipt, and the letters and cards the office has issued.
create function private.self_documents(p_link uuid, p_lead uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select coalesce(jsonb_agg(jsonb_build_object('key', x.key, 'type', x.type, 'number', x.number, 'at', x.at, 'amount', x.amount)
        order by x.at desc), '[]')
    from (
        select private.self_paper_key(p_link, p.id) as key, case p.kind when 'refund' then 'refund_receipt' else 'receipt' end as type,
            p.receipt_no as number, p.paid_at as at, p.amount
        from public.fee_payments p where p.lead_id = p_lead and p.voided_at is null and p.receipt_no is not null
        union all
        select private.self_paper_key(p_link, d.id), d.doc_type, d.number, d.issued_at, null
        from public.issued_documents d where d.lead_id = p_lead and d.status = 'valid' and d.payment_id is null) x
$$;

-- One of them, to show and print. Null when it is not there or the browser is not unlocked.
create function public.self_document(p_token text, p_session text, p_key text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    k public.self_service_links := private.self_link(p_token);
    pay public.fee_payments;
    d public.issued_documents;
begin
    if k.id is null or not private.self_session_ok(k.id, p_session) then
        return null;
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

create or replace function public.document_issue(p_doc_type text, p_lead_id uuid, p_ref uuid default null, p_language text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    if inst is null or not public.is_active_member() then
        raise exception 'Your account is not active.' using errcode = '42501';
    end if;
    if p_doc_type not in ('receipt', 'refund_receipt', 'offer_letter', 'admission_confirmation', 'admit_card',
                          'waitlist_letter', 'seat_offer_letter') then
        raise exception 'Unknown document type.' using errcode = '22023';
    end if;
    select * into l from public.leads where id = p_lead_id and institution_id = inst and deleted_at is null and merged_into is null;
    if l.id is null or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return private.document_make(l.id, p_doc_type, p_ref, p_language);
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
    select t.phone into v_phone from private.self_link_targets(k) t where t.key = p_target;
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
    select * into k from public.self_service_links where lead_id = l.id and revoked_at is null and expires_at > now()
    order by for_phone is null desc, created_at desc limit 1;
    return jsonb_build_object(
        'on', private.module_enabled(inst, 'self_service'),
        'can_send', public.can_write() and public.can_edit_lead(inst, l.assigned_to),
        'active', k.id is not null,
        'from_form', k.for_phone is not null,
        'created_at', k.created_at,
        'expires_at', k.expires_at,
        'last_opened_at', k.last_opened_at,
        'opens', coalesce(k.opens, 0),
        'form', (select case when f.submitted_at is not null then 'submitted' else 'draft' end from public.self_forms f
                 where f.lead_id = l.id and f.saved_at is not null),
        'form_at', (select coalesce(f.submitted_at, f.saved_at) from public.self_forms f where f.lead_id = l.id),
        'files_waiting', (select count(*) from public.lead_paper_files f where f.lead_id = l.id and f.status = 'waiting'),
        'sessions', (select coalesce(jsonb_agg(jsonb_build_object('at', s.otp_verified_at, 'phone', s.phone_used,
                         'device', s.user_agent, 'active', s.ended_at is null and s.expires_at > now()) order by s.otp_verified_at desc), '[]')
                     from (select s.* from public.self_service_sessions s join public.self_service_links x on x.id = s.link_id
                           where x.lead_id = l.id order by s.otp_verified_at desc limit 20) s));
end
$$;

create or replace function public.public_submit(
    p_form_token text, p_fields jsonb, p_honeypot text default null, p_device_hash text default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    parts text[];
    sig_ok boolean;
    inst uuid;
    v_form text;
    issued timestamptz;
    prot jsonb;
    phone text;
    email text;
    scored jsonb;
    v_score integer;
    v_status text;
    entry uuid;
    fill numeric;
    ok constant jsonb := jsonb_build_object('ok', true);
    code text;
    pt uuid;
    ver uuid;
    led jsonb;
    lead uuid;
begin
    parts := string_to_array(split_part(p_form_token, '.', 1), ':');
    sig_ok := cardinality(parts) = 4 and private.form_token_sign(split_part(p_form_token, '.', 1)) = p_form_token;
    if not sig_ok then
        return jsonb_build_object('ok', false, 'error', 'expired');
    end if;
    inst := parts[1]::uuid;
    v_form := parts[2];
    issued := to_timestamp(parts[3]::bigint);
    if issued < now() - interval '2 hours' then
        return jsonb_build_object('ok', false, 'error', 'expired');
    end if;
    if not exists (select 1 from public.institutions where id = inst and status in ('trial', 'active', 'past_due', 'grace')) then
        return jsonb_build_object('ok', false, 'error', 'closed');
    end if;
    if jsonb_typeof(p_fields) <> 'object' or pg_column_size(p_fields) > 16384 then
        return jsonb_build_object('ok', false, 'error', 'invalid');
    end if;
    prot := private.form_protection(inst, v_form);
    phone := public.bd_mobile(p_fields ->> 'phone');
    email := nullif(lower(btrim(coalesce(p_fields ->> 'email', ''))), '');
    if phone is null or length(btrim(coalesce(p_fields ->> 'name', ''))) = 0 then
        return jsonb_build_object('ok', false, 'error', 'invalid');
    end if;

    -- limits: platform circuit breaker, this form, this number, this device
    if (select count(*) from public.public_form_hits where at > now() - interval '10 minutes') >= 5000 then
        return jsonb_build_object('ok', false, 'error', 'busy');
    end if;
    if (select count(*) from public.public_form_hits where institution_id = inst and form_key = v_form
        and at > now() - interval '10 minutes') >= (prot ->> 'per_form_10min')::int then
        return jsonb_build_object('ok', false, 'error', 'busy');
    end if;
    insert into public.public_form_hits (institution_id, form_key) values (inst, v_form);
    if (select count(*) from public.public_form_entries where institution_id = inst and phone_norm = phone
        and created_at > now() - interval '1 hour') >= (prot ->> 'per_number_hour')::int then
        return jsonb_build_object('ok', false, 'error', 'too_many');
    end if;
    -- above the device limit the entry still counts as doubtful (shared networks), it is not refused
    fill := extract(epoch from now() - issued);

    -- bots learn nothing: the same answer as success
    if coalesce(p_honeypot, '') <> '' or fill < (prot ->> 'min_fill_seconds')::numeric then
        insert into public.public_form_entries (institution_id, form_key, fields, phone_norm, score, reasons, status, device_hash)
        values (inst, v_form, p_fields, phone, 100, array[case when coalesce(p_honeypot, '') <> '' then 'trap' else 'too_fast' end],
            'dropped', p_device_hash);
        return ok || case when v_form = 'public_apply' then private.form_continue(inst, p_fields, null, phone) else '{}' end;
    end if;
    if private.is_blocked(inst, 'phone', phone) or (email is not null and private.is_blocked(inst, 'email', email))
       or (p_device_hash is not null and private.is_blocked(inst, 'device_hash', p_device_hash)) then
        insert into public.public_form_entries (institution_id, form_key, fields, phone_norm, score, reasons, status, device_hash)
        values (inst, v_form, p_fields, phone, 100, array['blocked'], 'dropped', p_device_hash);
        return ok || case when v_form = 'public_apply' then private.form_continue(inst, p_fields, null, phone) else '{}' end;
    end if;

    scored := private.form_score(inst, v_form, p_fields, p_device_hash, fill, prot);
    v_score := (scored ->> 'score')::int;
    if (select count(*) from public.public_form_entries where institution_id = inst and device_hash = p_device_hash
        and created_at > now() - interval '1 hour') >= (prot ->> 'per_device_hour')::int then
        v_score := greatest(v_score, (prot ->> 'doubtful_from')::int);
        scored := jsonb_set(scored, '{reasons}', (scored -> 'reasons') || '"device_limit"');
    end if;
    v_status := case
        when v_score >= (prot ->> 'junk_from')::int then case prot ->> 'junk_action' when 'hold' then 'held' else 'dropped' end
        when v_score >= (prot ->> 'doubtful_from')::int then case prot ->> 'doubtful_action'
            when 'accept' then 'accepted' when 'code' then 'pending_code' else 'held' end
        when prot ->> 'sms_code' = 'always' then 'pending_code'
        else 'accepted' end;
    -- codes need an SMS company and stay under the daily limit; otherwise the entry waits for review
    if v_status = 'pending_code' and (not private.sms_provider_ready(inst)
        or (select coalesce(sum(sent_count), 0) from public.form_verifications where institution_id = inst
            and created_at > now() - interval '1 day') >= (prot ->> 'codes_per_day')::int) then
        v_status := 'held';
    end if;
    insert into public.public_form_entries (institution_id, form_key, fields, phone_norm, score, reasons, status, device_hash)
    values (inst, v_form, p_fields, phone, v_score, array(select jsonb_array_elements_text(scored -> 'reasons')), v_status, p_device_hash)
    returning id into entry;

    -- the person ticked the consent box on an apply form (a referred friend's number gets none)
    if v_form = 'public_apply' and coalesce((p_fields ->> 'consent')::boolean, false) then
        pt := private.contact_point(inst, 'phone', phone);
        perform private.consent_apply(inst, pt, ch, 'opt_in', 'public_form', 'form_entry:' || entry,
            nullif(p_fields ->> 'consent_version_id', '')::uuid, null, p_device_hash)
        from unnest(coalesce((select t.channels from public.consent_texts t where t.institution_id = inst and t.form_key = v_form
                              order by t.version desc limit 1), array['sms', 'whatsapp'])) as ch;
    end if;

    if v_status = 'pending_code' then
        code := lpad((floor(random() * 1000000))::int::text, 6, '0');
        pt := private.contact_point(inst, 'phone', phone);
        led := private.message_reserve(inst, pt, 'sms', 'transactional', 'system', 'form_code:' || entry, 'form_code');
        -- the code goes out by SMS now; if it cannot (blocked number, no sender) the entry waits for review
        if not coalesce((led ->> 'allow')::boolean, false)
           or not private.form_code_send(inst, phone, code, (led ->> 'ledger_id')::bigint) then
            update public.public_form_entries set status = 'held', reasons = array_append(reasons, 'code_not_sent') where id = entry;
            return ok;
        end if;
        insert into public.form_verifications (institution_id, entry_id, phone_norm, code_hash, expires_at, ledger_id)
        values (inst, entry, phone, private.sha256_hex(entry::text || ':' || code), now() + interval '10 minutes',
            (led ->> 'ledger_id')::bigint)
        returning id into ver;
        return jsonb_build_object('ok', true, 'need_code', true, 'verification_id', ver,
            'masked', left(phone, 3) || '•••••' || right(phone, 3));
    end if;
    if v_status = 'accepted' then
        lead := private.form_entry_accepted(entry);
        update public.public_form_entries set lead_id = lead where id = entry;
        if v_form = 'public_apply' and lead is not null then
            return ok || private.form_continue(inst, p_fields, lead, phone);
        end if;
    end if;
    return ok;
end
$$;

create or replace function public.public_verify_code(p_verification_id uuid, p_code text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
    v public.form_verifications;
    lead uuid;
    e public.public_form_entries;
begin
    select * into v from public.form_verifications where id = p_verification_id for update;
    if v.id is null or v.expires_at < now() or v.tries >= 5 then
        return jsonb_build_object('ok', false, 'error', 'expired');
    end if;
    if private.sha256_hex(v.entry_id::text || ':' || btrim(translate(coalesce(p_code, ''), '০১২৩৪৫৬৭৮৯', '0123456789'))) <> v.code_hash then
        update public.form_verifications set tries = tries + 1 where id = v.id;
        return jsonb_build_object('ok', false, 'error', 'wrong_code', 'tries_left', 4 - v.tries);
    end if;
    update public.form_verifications set tries = 5 where id = v.id;
    update public.public_form_entries set status = 'accepted', verified_phone_at = now()
    where id = v.entry_id and status = 'pending_code';
    lead := private.form_entry_accepted(v.entry_id);
    update public.public_form_entries set lead_id = lead where id = v.entry_id returning * into e;
    return jsonb_build_object('ok', true) || case when e.form_key = 'public_apply' and lead is not null
        then private.form_continue(e.institution_id, e.fields, lead, e.phone_norm) else '{}' end;
end
$$;

revoke all on function private.self_link_targets(public.self_service_links), private.form_continue(uuid, jsonb, uuid, text),
    private.document_make(uuid, text, uuid, text), private.self_documents(uuid, uuid) from public, anon, authenticated;
revoke all on function public.self_document(text, text, text) from public;
grant execute on function public.self_document(text, text, text) to anon, authenticated;
