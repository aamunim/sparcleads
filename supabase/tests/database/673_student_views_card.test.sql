-- Views and card design of the Students list (D309).
begin;
create extension if not exists pgtap with schema extensions;
select plan(12);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
select set_config('request.jwt.claims', '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
create temp table v (name text primary key, id uuid);

insert into v values ('lead', public.saved_filter_save(null, 'Late', '{}', true, null, 'score'));
insert into v values ('student', public.saved_filter_save(null, 'Fee due', '{"chip": "fee_due"}', true, null, 'fee_due', null, 'students'));
select is(jsonb_path_query_array(public.list_views(), '$.views[*].name'), '["Late"]'::jsonb, 'without a list: leads only, as older apps ask');
select is(jsonb_path_query_array(public.list_views('students'), '$.views[*].name'), '["Fee due"]'::jsonb, 'the students list has its own views');
select is(public.list_views('students') #>> '{views,0,sort}', 'fee_due', 'with the students sort');
select is(jsonb_path_query_array(public.lead_filter_settings(), '$.shared[*].name'), '["Late"]'::jsonb, 'Lead filters names lead views only');
select throws_ok($$select public.saved_filter_save(null, 'X', '{}', false, null, 'fee_due')$$, '23514', null, 'a students sort is not for leads');
select throws_ok($$select public.saved_filter_save(null, 'X', '{}', false, null, 'score', null, 'students')$$, '23514', null, 'nor the other way round');
select throws_ok($$select public.saved_filter_save(null, 'X', '{}', false, null, null, null, 'nope')$$, '23514', null, 'only known lists');
select throws_ok(format($$select public.saved_filter_save(%L, 'X', '{}', false)$$, (select id from v where name = 'student')),
    '22023', null, 'a view stays with its list');
select lives_ok(format($$select public.saved_filter_save(%L, 'Fee', '{}', true, null, null, null, 'students')$$, (select id from v where name = 'student')),
    'and can be changed there');

select lives_ok($$select public.set_setting('student_card_design', '{"facts": ["guardian"], "marks": [], "actions": ["call", "whatsapp"]}', 0)$$,
    'an admin saves the card design');
select throws_ok($$select public.set_setting('student_card_design', '{"facts": ["nid"], "marks": [], "actions": []}', 1)$$, '22023', null, 'only known facts');

reset role;
insert into public.courses (id, institution_id, name) values ('c0a50000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'BBA');
insert into public.leads (institution_id, name, phone, stage_id, guardian_name, admitted_at, admitted_course_id)
select '11111111-1111-4111-8111-111111111111', 'Anik', '01300000301', s.id, 'Abdul Karim', now(), 'c0a50000-0000-4000-8000-000000000001'
from public.pipeline_stages s where s.institution_id = '11111111-1111-4111-8111-111111111111' and s.key = 'new';
set local role authenticated;
select is(public.students_list('{}') #>> '{rows,0,guardian}', 'Abdul Karim', 'a row carries the guardian');

select * from finish();
rollback;
