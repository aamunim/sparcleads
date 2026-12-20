-- Own fields in the Report Builder (D262): choice and yes/no fields as a "group by", by record and source.
begin;
create extension if not exists pgtap with schema extensions;
select plan(6);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;
select set_config('request.jwt.claims', '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
insert into k values ('l1', public.create_lead('{"name": "Ayaan", "phone": "01300000061"}', '{}'));

insert into k values ('l2', public.create_lead('{"name": "Borna", "phone": "01300000062"}', '{}'));
insert into k values ('l3', public.create_lead('{"name": "Chandni", "phone": "01300000063"}', '{}'));
select public.save_field('lead', 'blood_group', 'dropdown', 'Blood group', 'রক্তের গ্রুপ',
    '{"options": [{"key": "b_pos", "label_en": "B+", "label_bn": "বি+"}]}');
select public.save_field('lead', 'hostel', 'yes_no', 'Needs hostel', 'হোস্টেল লাগবে');
select public.save_field('lead', 'school', 'text', 'School', 'স্কুল');
select public.save_field('student', 'shift', 'dropdown', 'Shift', 'শিফট',
    '{"options": [{"key": "day", "label_en": "Day", "label_bn": "দিবা"}]}');
select public.save_field('payment', 'paid_by', 'dropdown', 'Paid by', 'কে দিলেন',
    '{"options": [{"key": "father", "label_en": "Father", "label_bn": "বাবা"}]}');
reset role;
update public.leads set custom = '{"blood_group": "b_pos", "hostel": true}' where id in (select id from k where name in ('l1', 'l2'));
insert into public.fee_payments (institution_id, lead_id, kind, receipt_no, amount, method, custom) values
    ('11111111-1111-4111-8111-111111111111', (select id from k where name = 'l1'), 'payment', 'R-0001', 5000, 'Cash', '{"paid_by": "father"}');
create function pg_temp.rep(p_source text, p_dim text) returns jsonb language sql as $$
    select public.builder_report(jsonb_build_object('source', p_source, 'measure', 'count', 'group_by', jsonb_build_array(p_dim),
        'from', current_date - 1, 'to', current_date + 1)) $$;
grant execute on function pg_temp.rep(text, text) to authenticated;
set local role authenticated;

-- 1. choice and yes / no fields are offered, text is not
select is((select array_agg(x ->> 'dim' order by n) from jsonb_array_elements(public.builder_fields()) with ordinality t(x, n)),
    array['field:lead.blood_group', 'field:lead.hostel', 'field:student.shift', 'field:payment.paid_by'], 'the fields to group by');

-- 2–3. leads grouped by a choice and by yes / no
select is((select jsonb_agg(jsonb_build_array(r ->> 'k1', r -> 'l1' ->> 'name', (r ->> 'n')::int) order by r ->> 'k1' nulls last)
    from jsonb_array_elements(pg_temp.rep('leads', 'field:lead.blood_group') -> 'rows') r),
    '[["b_pos", "B+", 2], [null, "—", 1]]'::jsonb, 'grouped by blood group, the rest under —');
select is(pg_temp.rep('leads', 'field:lead.hostel') -> 'rows' -> 0 -> 'l1', '{"name": "Yes", "name_bn": "হ্যাঁ"}'::jsonb,
    'yes / no reads as words');

-- 4–5. records fit their sources
select throws_ok($$ select pg_temp.rep('leads', 'field:student.shift') $$, '22023', 'Choose different things to group by.',
    'student fields are not for the leads source');
select is(pg_temp.rep('payments', 'field:payment.paid_by') -> 'rows' -> 0 -> 'l1' ->> 'name', 'Father', 'payments by an own payment field');

-- 6. a text field cannot group
select throws_ok($$ select pg_temp.rep('leads', 'field:lead.school') $$, '22023', 'Choose different things to group by.',
    'a text field cannot group');

select * from finish();
rollback;
