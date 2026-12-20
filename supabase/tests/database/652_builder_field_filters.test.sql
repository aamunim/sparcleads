-- Own-field filters and many-choice fields in the Report Builder (D269).
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
select set_config('request.jwt.claims', '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
insert into k values ('l1', public.create_lead('{"name": "Ayaan", "phone": "01300000071"}', '{}'));
insert into k values ('l2', public.create_lead('{"name": "Borna", "phone": "01300000072"}', '{}'));
insert into k values ('l3', public.create_lead('{"name": "Chandni", "phone": "01300000073"}', '{}'));
select public.save_field('lead', 'blood_group', 'dropdown', 'Blood group', 'রক্তের গ্রুপ',
    '{"options": [{"key": "b_pos", "label_en": "B+", "label_bn": "বি+"}]}');
select public.save_field('lead', 'hostel', 'yes_no', 'Needs hostel', 'হোস্টেল লাগবে');
select public.save_field('lead', 'hobbies', 'multi_select', 'Hobbies', 'শখ',
    '{"options": [{"key": "art", "label_en": "Art", "label_bn": "আঁকা"}, {"key": "chess", "label_en": "Chess", "label_bn": "দাবা"}]}');
select public.save_field('student', 'shift', 'dropdown', 'Shift', 'শিফট',
    '{"options": [{"key": "day", "label_en": "Day", "label_bn": "দিবা"}]}');
reset role;
update public.leads set custom = '{"blood_group": "b_pos", "hostel": true, "hobbies": ["art", "chess"]}' where id = (select id from k where name = 'l1');
update public.leads set custom = '{"blood_group": "b_pos", "hostel": false, "hobbies": ["art"]}' where id = (select id from k where name = 'l2');
update public.leads set custom = '{"hobbies": []}' where id = (select id from k where name = 'l3');
create function pg_temp.rep(p_group jsonb, p_fields jsonb) returns jsonb language sql as $$
    select public.builder_report(jsonb_build_object('source', 'leads', 'measure', 'count', 'group_by', p_group,
        'from', current_date - 1, 'to', current_date + 1, 'filters', jsonb_build_object('fields', p_fields))) $$;
grant execute on function pg_temp.rep(jsonb, jsonb) to authenticated;
set local role authenticated;

-- 1. a many-choice field is offered, with its type and choices
select is((select jsonb_build_array(x ->> 'type', jsonb_array_length(x -> 'options'))
    from jsonb_array_elements(public.builder_fields()) x where x ->> 'dim' = 'field:lead.hobbies'),
    '["multi_select", 2]'::jsonb, 'many-choice field with its choices');

-- 2–3. grouped by a many-choice field: a row counts under each choice, the total once
select is((select jsonb_agg(jsonb_build_array(r ->> 'k1', r -> 'l1' ->> 'name', (r ->> 'n')::int) order by r ->> 'k1' nulls last)
    from jsonb_array_elements(pg_temp.rep('["field:lead.hobbies"]', '{}') -> 'rows') r),
    '[["art", "Art", 2], ["chess", "Chess", 1], [null, "—", 1]]'::jsonb, 'each choice is a group, none under —');
select is((pg_temp.rep('["field:lead.hobbies"]', '{}') -> 'total' ->> 'n')::int, 3, 'the total counts each lead once');

-- 4–7. filters by choice, yes / no, many-choice, and two at once
select is((pg_temp.rep('[]', '{"field:lead.blood_group": ["b_pos"]}') -> 'total' ->> 'n')::int, 2, 'filter by a choice');
select is((pg_temp.rep('[]', '{"field:lead.hostel": ["false"]}') -> 'total' ->> 'n')::int, 1, 'filter by yes / no');
select is((pg_temp.rep('[]', '{"field:lead.hobbies": ["chess"]}') -> 'total' ->> 'n')::int, 1, 'filter by one of many choices');
select is((pg_temp.rep('["field:lead.hostel"]', '{"field:lead.blood_group": ["b_pos"], "field:lead.hobbies": ["art"]}')
    -> 'total' ->> 'n')::int, 2, 'two filters together, with a grouping');

-- 8. the result says which own filters it used
select is(pg_temp.rep('[]', '{"field:lead.hostel": ["true"], "field:lead.blood_group": []}') -> 'filters' -> 'fields',
    '{"field:lead.hostel": ["true"]}'::jsonb, 'empty picks are dropped');

-- 9. a field that does not fit the source cannot filter
select throws_ok($$ select pg_temp.rep('[]', '{"field:student.shift": ["day"]}') $$, '22023',
    'That own-field filter does not fit this source.', 'student fields do not filter leads');

select * from finish();
rollback;
