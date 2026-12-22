-- Rollback of 20270216000100_self_booking_offer. The times of the tests and the answers to offers are lost; candidates and their admit cards stay.
create or replace function private.test_seat(p_test_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    t public.admission_tests;
begin
    select * into t from public.admission_tests where id = p_test_id;
    update public.test_marks m set room = s.room
    from (
        select x.id, (select r ->> 'name' from jsonb_array_elements(t.rooms) with ordinality q(r, o)
                      where x.n <= (select sum((r2 ->> 'seats')::int) from jsonb_array_elements(t.rooms) with ordinality q2(r2, o2) where o2 <= o)
                      order by o limit 1) as room
        from (select id, row_number() over (order by length(admit_card_no), admit_card_no) as n from public.test_marks where test_id = t.id) x
    ) s where m.id = s.id and m.room is distinct from s.room;
end
$$;

create or replace function public.test_candidates_add(p_test_id uuid, p_lead_ids uuid[])
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    t public.admission_tests := private.test_manage(p_test_id);
    l public.leads;
    v_next integer;
    n integer := 0;
begin
    if t.status <> 'draft' then
        raise exception 'The merit list is published. Unpublish it to add candidates.' using errcode = '55000';
    end if;
    select coalesce(max(substring(admit_card_no from length(t.card_prefix) + 1)::int), 0) into v_next
    from public.test_marks where test_id = t.id and substring(admit_card_no from length(t.card_prefix) + 1) ~ '^[0-9]{1,9}$';
    for l in select * from public.leads where id = any (p_lead_ids) and institution_id = inst
             and deleted_at is null and merged_into is null order by name, id loop
        if not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
            raise exception 'Lead not found.' using errcode = 'P0002';
        end if;
        continue when exists (select 1 from public.test_marks where test_id = t.id and lead_id = l.id);
        v_next := v_next + 1;
        insert into public.test_marks (institution_id, test_id, lead_id, admit_card_no)
        values (inst, t.id, l.id, t.card_prefix || lpad(v_next::text, 4, '0'));
        insert into public.lead_activity (institution_id, lead_id, user_id, action, details)
        values (inst, l.id, auth.uid(), 'test_registered', jsonb_build_object('test_id', t.id, 'test', t.name,
            'admit_card_no', t.card_prefix || lpad(v_next::text, 4, '0')));
        n := n + 1;
    end loop;
    if t.capacity is not null and (select count(*) from public.test_marks where test_id = t.id) > t.capacity
       or jsonb_array_length(t.rooms) > 0
          and (select count(*) from public.test_marks where test_id = t.id) > (select sum((r ->> 'seats')::int) from jsonb_array_elements(t.rooms) r) then
        raise exception 'The test is full.' using errcode = '55000';
    end if;
    perform private.test_seat(t.id);
    return n;
end
$$;

create or replace function private.test_row(t public.admission_tests)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
    select jsonb_build_object('id', t.id, 'name', t.name, 'held_at', t.held_at, 'centre', t.centre, 'rooms', t.rooms,
        'capacity', t.capacity, 'total_marks', t.total_marks, 'tie_rule', t.tie_rule, 'card_prefix', t.card_prefix,
        'status', t.status, 'public_token', t.public_token,
        'course_id', t.course_id, 'course', c.name, 'course_bn', c.name_bn, 'academic_year_id', t.academic_year_id, 'year', y.name,
        'counts', (select jsonb_build_object('candidates', count(*), 'marked', count(*) filter (where m.marks is not null),
                'absent', count(*) filter (where m.absent)) from public.test_marks m where m.test_id = t.id),
        'merit', (select jsonb_build_object('id', ml.id, 'cut_off', ml.cut_off, 'seats', ml.seats, 'waitlist', ml.waitlist,
                'offer_until', ml.offer_until, 'published_at', ml.published_at,
                'selected', (select count(*) from jsonb_array_elements(ml.list) x where x ->> 'status' = 'selected'),
                'waiting', (select count(*) from jsonb_array_elements(ml.list) x where x ->> 'status' = 'waitlist'))
            from public.merit_lists ml where ml.test_id = t.id and ml.is_current))
    from public.courses c
    left join public.academic_years y on y.id = t.academic_year_id
    where c.id = t.course_id
$$;

create or replace function public.test_get(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    t public.admission_tests;
    v_merit jsonb;
begin
    select * into t from public.admission_tests where id = p_id and institution_id = inst;
    if t.id is null or not public.is_active_member() then
        raise exception 'Test not found.' using errcode = 'P0002';
    end if;
    select list into v_merit from public.merit_lists where test_id = t.id and is_current;
    return private.test_row(t) || jsonb_build_object(
        'can_manage', public.has_permission('tests.manage') and public.can_write(),
        'can_mark', (public.has_permission('tests.marks_entry') or public.has_permission('tests.manage')) and public.can_write(),
        'candidates', coalesce((select jsonb_agg(jsonb_build_object('lead_id', m.lead_id, 'lead', l.name, 'phone', l.phone,
                'admit_card_no', m.admit_card_no, 'room', m.room, 'marks', m.marks, 'absent', m.absent,
                'rank', r.rank, 'status', x ->> 'status', 'wait_no', (x ->> 'wait_no')::int)
                order by r.rank nulls last, length(m.admit_card_no), m.admit_card_no)
            from public.test_marks m
            join public.leads l on l.id = m.lead_id
            left join private.test_rank(t.id) r on r.lead_id = m.lead_id
            left join lateral (select y from jsonb_array_elements(coalesce(v_merit, '[]')) y where y ->> 'lead_id' = m.lead_id::text) z(x) on true
            where m.test_id = t.id
              and public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at)), '[]'));
end
$$;

create or replace function public.lead_selection(p_lead_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
    inst uuid := public.current_institution_id();
    l public.leads;
begin
    select * into l from public.leads where id = p_lead_id and institution_id = inst;
    if l.id is null or not public.is_active_member()
       or not public.lead_visible(inst, l.assigned_to, l.created_by, l.course_ids, l.deleted_at, l.merged_into, l.banked_at) then
        raise exception 'Lead not found.' using errcode = 'P0002';
    end if;
    return jsonb_build_object(
        'can_edit', public.can_edit_lead(inst, l.assigned_to) and public.can_write() and l.deleted_at is null,
        'lotteries', coalesce((select jsonb_agg(jsonb_build_object('entry_id', e.id, 'lottery_id', lt.id, 'name', lt.name,
                'status', lt.status, 'serial', e.serial, 'quota', e.quota, 'won_quota', e.won_quota,
                'result', case when lt.status in ('published', 'closed') then e.result else 'pending' end,
                'wait_no', case when lt.status in ('published', 'closed') then e.wait_no end, 'confirm_by', e.confirm_by)
                order by lt.created_at desc)
            from public.lottery_entries e join public.lotteries lt on lt.id = e.lottery_id where e.lead_id = l.id), '[]'),
        'tests', coalesce((select jsonb_agg(jsonb_build_object('test_id', t.id, 'name', t.name, 'held_at', t.held_at,
                'centre', t.centre, 'room', m.room, 'admit_card_no', m.admit_card_no, 'marks', m.marks, 'absent', m.absent,
                'total_marks', t.total_marks, 'status', t.status,
                'merit', (select x from public.merit_lists ml, jsonb_array_elements(ml.list) x
                          where ml.test_id = t.id and ml.is_current and x ->> 'lead_id' = l.id::text),
                'offer_until', (select ml.offer_until from public.merit_lists ml where ml.test_id = t.id and ml.is_current))
                order by t.held_at desc nulls first)
            from public.test_marks m join public.admission_tests t on t.id = m.test_id where m.lead_id = l.id), '[]'),
        'applications', coalesce((select jsonb_agg(private.external_app_row(a) order by a.created_at)
            from public.external_applications a where a.lead_id = l.id), '[]'));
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
    lang text;
    tpl jsonb;
    d public.issued_documents;
    pay public.fee_payments;
    tm public.test_marks;
    t public.admission_tests;
    ml jsonb;
    np public.number_patterns;
    v_number text;
    v_course uuid;
    brand jsonb := coalesce(private.setting(inst, 'message_templates') -> 'institute', '{}');
    tz text := coalesce((select time_zone from public.institutions where id = inst), 'Asia/Dhaka');
    neg jsonb;
    vals jsonb;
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
        'my_name', coalesce((select full_name from public.profiles where id = auth.uid()), ''),
        'doc_number', d.number, 'issued_date', to_char(d.issued_at at time zone tz, 'DD Mon YYYY'),
        'amount', coalesce(pay.amount, 0), 'receipt_no', coalesce(pay.receipt_no, ''), 'method', coalesce(pay.method, ''),
        'txn_id', coalesce(pay.txn_id, ''), 'paid_at', coalesce(to_char(pay.paid_at at time zone tz, 'DD Mon YYYY'), ''),
        'received_by', coalesce((select full_name from public.profiles where id = pay.received_by), ''),
        'fee_full', coalesce(neg ->> 'full', ''), 'fee_discount', coalesce(neg ->> 'discount', ''),
        'fee_final', coalesce(neg ->> 'final', ''), 'fee_paid', coalesce(l.fee_paid::text, ''), 'fee_due', coalesce(l.fee_due::text, ''),
        'admit_card_no', coalesce(tm.admit_card_no, ''), 'test_name', coalesce(t.name, ''),
        'test_at', coalesce(to_char(t.held_at at time zone tz, 'DD Mon YYYY HH12:MI AM'), ''), 'test_centre', coalesce(t.centre, ''),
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
    select jsonb_build_object('result', e ->> 'status', 'confirm_by', m.offer_until)
    into offer
    from public.merit_lists m cross join lateral jsonb_array_elements(m.list) e
    where m.institution_id = k.institution_id and m.is_current and e ->> 'lead_id' = l.id::text
      and e ->> 'status' in ('selected', 'waitlist')
    order by m.published_at desc limit 1;
    select * into form from public.self_forms where lead_id = l.id;
    return out || jsonb_strip_nulls(jsonb_build_object(
        'form', case when l.admitted_at is null and (cfg ->> 'form_on')::boolean then
            case when form.submitted_at is not null then 'submitted' when form.saved_at is not null then 'draft' else 'todo' end end,
        'papers_missing', (select count(*) from jsonb_array_elements(papers) e where e ->> 'state' in ('missing', 'rejected')),
        'papers', case when unlocked then papers end,
        'payment', pay,
        'offer', case when l.admitted_at is null then offer end));
end
$$;

drop function public.self_offer_answer(text, text, boolean, text);
drop function private.self_offer(uuid);
drop function public.self_cancel_slot(text, text, text);
drop function public.self_book_slot(text, text, text);
drop function private.self_tests(uuid, uuid);
drop function public.test_slots_save(uuid, jsonb);
drop table public.offer_answers;
alter table public.test_marks drop column self_booked;
alter table public.test_marks drop column slot_id;
drop table public.test_slots;
alter table public.admission_tests drop column change_hours;
alter table public.admission_tests drop column booking_open;
update public.app_settings set value = value - 'offer_on' where key = 'self_service';
update public.setting_definitions set schema = schema #- '{properties,offer_on}', default_value = default_value - 'offer_on'
where key = 'self_service';
