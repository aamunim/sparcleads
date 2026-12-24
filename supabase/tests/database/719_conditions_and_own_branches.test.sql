-- Several conditions on a field (D388), and forms that offer only the branches a member works in (D389).
begin;
create extension if not exists pgtap with schema extensions;
select plan(33);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'), ('b0000000-0000-4000-8000-00000000000b', 'babul@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.branches (id, institution_id, name) values
    ('bbbbbbbb-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Mirpur'),
    ('bbbbbbbb-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'Uttara'),
    ('bbbbbbbb-0000-4000-8000-000000000003', '11111111-1111-4111-8111-111111111111', 'Banani');
insert into public.courses (id, institution_id, name, branch_id) values
    ('cccccccc-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Everywhere', null),
    ('cccccccc-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'In Mirpur', 'bbbbbbbb-0000-4000-8000-000000000001'),
    ('cccccccc-0000-4000-8000-000000000003', '11111111-1111-4111-8111-111111111111', 'In Uttara', 'bbbbbbbb-0000-4000-8000-000000000002');
insert into public.memberships (institution_id, user_id, role_key, scope) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner', '{"branch_ids": ["bbbbbbbb-0000-4000-8000-000000000001"]}'),
    ('11111111-1111-4111-8111-111111111111', 'b0000000-0000-4000-8000-00000000000b', 'admin', '{"branch_ids": ["bbbbbbbb-0000-4000-8000-000000000001"]}');
insert into public.session_context (session_id, user_id, institution_id)
select ('5e550000-0000-4000-8000-00000000000' || right(user_id::text, 1))::uuid, user_id, institution_id from public.memberships;
insert into public.leads (id, institution_id, name, phone) values
    ('1ead0000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Rahim', '01300000001');

-- how conditions add up
create function pg_temp.shows(p_match text, p_values jsonb) returns boolean language sql as $$
    select private.form_shows(jsonb_strip_nulls(jsonb_build_object('key', 'hostel', 'values', '["true"]'::jsonb, 'match', p_match,
        'more', '[{"key": "group", "values": ["sci", "com"]}]'::jsonb)), p_values) $$;
select ok(pg_temp.shows('all', '{"hostel": true, "group": ["art", "sci"]}'), 'All: both hold');
select ok(not pg_temp.shows('all', '{"hostel": true, "group": "art"}'), 'one of them does not');
select ok(not pg_temp.shows(null, '{"hostel": true}'), 'all is meant when nothing is said, and no answer does not hold');
select ok(pg_temp.shows('any', '{"hostel": false, "group": "com"}'), 'Any: the second is enough');
select ok(pg_temp.shows('any', '{"hostel": true}'), 'so is the first');
select ok(not pg_temp.shows('any', '{}'), 'neither is not');
select ok(private.form_shows('{"key": "a", "values": ["x"]}', '{"a": "x"}'), 'One condition is as before');
select ok(not private.form_shows('{"key": "a", "values": ["x"], "more": null}', '{"a": "y"}'), 'also with nothing more');
select ok(private.form_shows(null, '{}'), 'No condition always shows');

create function pg_temp.as_user(p text) returns text language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', p || '0000000-0000-4000-8000-00000000000' || p,
        'session_id', '5e550000-0000-4000-8000-00000000000' || p, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
create function pg_temp.pub(p_cond jsonb) returns integer language sql as $$
    select public.publish_form('add_lead', null, jsonb_build_object('sections', jsonb_build_array(jsonb_build_object('fields', jsonb_build_array(
        '{"key": "name"}'::jsonb, '{"key": "phone"}'::jsonb, '{"key": "rating"}'::jsonb, '{"key": "hostel"}'::jsonb, '{"key": "bus"}'::jsonb,
        jsonb_build_object('key', 'stop', 'required', true, 'show_if', p_cond))))),
        coalesce((select max(version) from public.form_layouts where form_key = 'add_lead'), 0)) $$;
set local role authenticated;
select pg_temp.as_user('a');
select public.save_field('lead', 'hostel', 'yes_no', 'Hostel', 'হোস্টেল');
select public.save_field('lead', 'bus', 'yes_no', 'Bus', 'বাস');
select public.save_field('lead', 'stop', 'text', 'Bus stop', 'স্টপ');

select throws_ok($$select pg_temp.pub('{"key": "bus", "values": ["true"], "match": "some", "more": [{"key": "hostel", "values": ["false"]}]}')$$,
    '22023', 'A field takes 1 to 5 conditions, all or any of them: stop', 'Only all or any');
select throws_ok($$select pg_temp.pub('{"key": "bus", "values": ["true"], "more": "hostel"}')$$,
    '22023', 'A field takes 1 to 5 conditions, all or any of them: stop', 'the others come as a list');
select throws_ok($$select pg_temp.pub(jsonb_build_object('key', 'bus', 'values', '["true"]'::jsonb, 'more',
    (select jsonb_agg('{"key": "hostel", "values": ["true"]}'::jsonb) from generate_series(1, 5))))$$,
    '22023', 'A field takes 1 to 5 conditions, all or any of them: stop', 'five at most');
select throws_ok($$select pg_temp.pub('{"key": "bus", "values": ["true"], "more": [{"key": "bus", "values": ["false"]}]}')$$,
    '22023', 'Use a field once in the conditions of stop', 'a field once');
select throws_ok($$select pg_temp.pub('{"key": "bus", "values": ["true"], "more": [{"key": "hostel", "values": ["maybe"]}]}')$$,
    '22023', 'Pick yes or no.', 'The second is checked like the first');
select throws_ok($$select pg_temp.pub('{"key": "bus", "values": ["true"], "more": [{"key": "stop", "values": ["x"]}]}')$$,
    '22023', 'A field cannot depend on itself: stop', 'it is not the field itself');
select throws_ok($$select pg_temp.pub('{"key": "bus", "values": ["true"], "more": ["hostel"]}')$$, '22023', null, 'nor a bare name');
select ok(pg_temp.pub('{"key": "bus", "values": ["true"], "match": "any", "more": [{"key": "rating", "values": ["hot"]}]}') > 0, 'An own and a built-in field together');
reset role;
select throws_ok($$select private.check_record_custom('11111111-1111-4111-8111-111111111111', 'add_lead', '{"bus": false}', '{"rating": "hot"}')$$,
    '22023', 'Please fill in Bus stop.', 'Any: a hot lead is asked');
select lives_ok($$select private.check_record_custom('11111111-1111-4111-8111-111111111111', 'add_lead', '{"bus": false}', '{"rating": "cold"}')$$, 'a cold one is not');
set local role authenticated;
select ok(pg_temp.pub('{"key": "bus", "values": ["true"], "match": "all", "more": [{"key": "rating", "values": ["hot"]}]}') > 0, 'All of them');
reset role;
select lives_ok($$select private.check_record_custom('11111111-1111-4111-8111-111111111111', 'add_lead', '{"bus": false}', '{"rating": "hot"}')$$, 'then hot alone is not enough');

-- branches
set local role authenticated;
select is(public.my_branches(), null, 'The owner works everywhere, whatever the area says');
select is(public.structure_get() -> 'mine', 'null'::jsonb, 'and the app is told so');
select is(jsonb_array_length(public.admission_form('1ead0000-0000-4000-8000-000000000001') -> 'courses'), 3, 'all classes at admission');
select is(jsonb_array_length(public.admission_form('1ead0000-0000-4000-8000-000000000001') -> 'branches'), 3, 'and all branches');
select pg_temp.as_user('b');
select is(public.my_branches(), array['bbbbbbbb-0000-4000-8000-000000000001']::uuid[], 'A member of Mirpur');
select is(public.structure_get() -> 'mine', '["bbbbbbbb-0000-4000-8000-000000000001"]'::jsonb, 'the app is told');
select is(jsonb_array_length(public.structure_get() -> 'branches'), 3, 'the settings still list every branch');
select is((select jsonb_agg(x ->> 'name' order by x ->> 'name') from jsonb_array_elements(public.admission_form('1ead0000-0000-4000-8000-000000000001') -> 'courses') x),
    '["Everywhere", "In Mirpur"]'::jsonb, 'No class of Uttara at admission');
select is(public.admission_form('1ead0000-0000-4000-8000-000000000001') -> 'branches', 'null'::jsonb, 'one branch is no question');
select throws_ok($$select public.create_lead('{"name": "Karim", "phone": "01300000002", "branch_id": "bbbbbbbb-0000-4000-8000-000000000002"}')$$,
    '42501', 'Pick a branch you work in.', 'The server still refuses another branch');
reset role;
select ok(not has_function_privilege('anon', 'public.my_branches()', 'execute'), 'Not for visitors');
select is((select count(*)::int from public.leads), 1, 'nothing was added on the way');

select * from finish();
rollback;
