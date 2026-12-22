-- Grouping the leads list, one course's pipeline, and views that keep a grouping (D308).
begin;
create extension if not exists pgtap with schema extensions;
select plan(12);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
update public.profiles set full_name = 'Asha' where id = 'a0000000-0000-4000-8000-00000000000a';
insert into public.institutions (id, slug, name, status) values ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
insert into public.courses (id, institution_id, name) values
    ('c0a50000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'BBA'),
    ('c0a50000-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'CSE');
insert into public.leads (institution_id, name, phone, stage_id, rating, assigned_to)
select '11111111-1111-4111-8111-111111111111', v.name, v.phone,
    (select id from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111' and key = 'new'),
    v.rating, v.owner::uuid
from (values ('Anik', '01300000201', 'warm', null), ('Borna', '01300000202', 'hot', 'a0000000-0000-4000-8000-00000000000a'),
             ('Chandan', '01300000203', null, null), ('Dina', '01300000204', 'hot', null)) v (name, phone, rating, owner);
update public.leads set course_ids = '{c0a50000-0000-4000-8000-000000000002}', pipeline_course_id = 'c0a50000-0000-4000-8000-000000000002'
where name in ('Anik', 'Dina');
update public.leads set course_ids = '{c0a50000-0000-4000-8000-000000000001}', pipeline_course_id = 'c0a50000-0000-4000-8000-000000000001'
where name = 'Borna';

select set_config('request.jwt.claims', '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;
create function pg_temp.names(p jsonb) returns text language sql as $$
    select string_agg(r ->> 'name', ' ' order by n) from jsonb_array_elements(public.leads_list(p) -> 'rows') with ordinality x (r, n)
$$;

select is(pg_temp.names('{"sort": "name"}'), 'Anik Borna Chandan Dina', 'without a group the order is the sort');
select is(public.leads_list('{}') #> '{rows,0,group_n}', 'null'::jsonb, 'and there is no group count');
select is(pg_temp.names('{"sort": "name", "group": "rating"}'), 'Borna Dina Anik Chandan', 'hot, warm, then not rated; each by name');
select is((public.leads_list('{"sort": "name", "group": "rating"}') #>> '{rows,0,group_n}')::int, 2, 'the group''s size');
select is((public.leads_list('{"sort": "name", "group": "rating", "limit": 1}') #>> '{rows,0,group_n}')::int, 2, 'also when the page is shorter');
select is(pg_temp.names('{"sort": "name", "group": "course"}'), 'Borna Anik Dina Chandan', 'by course name, none last');
select is(public.leads_list('{"sort": "name", "group": "assigned_to"}') #>> '{rows,0,group_label}', 'Asha', 'a person''s name comes along');
select is(pg_temp.names('{"sort": "name", "group": "source"}'), 'Anik Borna Chandan Dina', 'one group when nobody has a source');
select is(pg_temp.names('{"sort": "name", "group": "nonsense"}'), 'Anik Borna Chandan Dina', 'an unknown group is left out');
select is(pg_temp.names('{"sort": "name", "pipeline_course": "c0a50000-0000-4000-8000-000000000002"}'), 'Anik Dina',
    'one course''s pipeline');

select public.saved_filter_save(null, 'By stage', '{}', false, null, null, 'stage');
select is(public.list_views() #>> '{views,0,group_by}', 'stage', 'a view keeps its grouping');
select throws_ok($$select public.saved_filter_save(null, 'X', '{}', false, null, null, 'phone')$$, '23514', null, 'only known groups');

select * from finish();
rollback;
