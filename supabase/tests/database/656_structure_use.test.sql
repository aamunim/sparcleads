-- Institution structure in use (D289): the lead list filters by branch (the lead's own branch or a class in
-- it) and by department (its classes).
begin;
create extension if not exists pgtap with schema extensions;
select plan(8);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('e0000000-0000-4000-8000-00000000000e', 'emon@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner'),
    ('11111111-1111-4111-8111-111111111111', 'e0000000-0000-4000-8000-00000000000e', 'counsellor');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
insert into public.branches (id, institution_id, name, code) values
    ('bbbbbbbb-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'Mirpur', 'MIR'),
    ('bbbbbbbb-0000-4000-8000-000000000002', '11111111-1111-4111-8111-111111111111', 'Uttara', 'UTT');

insert into public.leads (institution_id, name, phone, stage_id, branch_id)
select '11111111-1111-4111-8111-111111111111', v.name, v.phone, s.id, v.branch::uuid
from (values ('Nusrat', '01300000102', 'bbbbbbbb-0000-4000-8000-000000000002'), ('Lima', '01300000104', null)) v(name, phone, branch)
join public.pipeline_stages s on s.institution_id = '11111111-1111-4111-8111-111111111111' and s.key = 'new';

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;

select is((select array_agg(f ->> 'key' order by n) from public.setting_definitions,
        jsonb_array_elements(default_value -> 'fields') with ordinality as x (f, n) where key = 'lead_filters')
        [8:10], array['source', 'branch', 'department'], 'the filter sheet offers branch and department before the class');

select set_config('request.jwt.claims',
    '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;

insert into k values ('bangla', public.department_save(null, 'bbbbbbbb-0000-4000-8000-000000000001', 'Bangla version', null,
    null, true, array['Class 6']));
insert into k select 'c6', id from public.courses where department_id = pg_temp.s('bangla');
insert into k values ('c9', public.class_save(null, 'Class 9', 'bbbbbbbb-0000-4000-8000-000000000002', null));

-- one lead by class in Mirpur, one by class in Uttara; the two without a class are made directly (the form asks for one)
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000101"}'::jsonb, array[pg_temp.s('c6')]));
insert into k values ('l3', public.create_lead('{"name": "Sumon", "phone": "01300000103"}'::jsonb, array[pg_temp.s('c9')]));

select is((public.leads_list()) ->> 'total', '4', 'all four leads without a filter');
select is((public.leads_list('{"branch_ids": ["bbbbbbbb-0000-4000-8000-000000000001"]}')) #>> '{rows,0,name}', 'Rahim',
    'a branch finds a lead by its class');
select is((public.leads_list('{"branch_ids": ["bbbbbbbb-0000-4000-8000-000000000001"]}')) ->> 'total', '1', 'only that lead in Mirpur');
select is((public.leads_list('{"branch_ids": ["bbbbbbbb-0000-4000-8000-000000000002"], "sort": "name"}')) ->> 'total', '2',
    'Uttara has the lead with its branch and the lead with its class');
select is((public.leads_list(jsonb_build_object('department_ids', jsonb_build_array(pg_temp.s('bangla'))))) #>> '{rows,0,name}',
    'Rahim', 'a department finds leads by its classes');
select is((public.leads_list(jsonb_build_object('department_ids', jsonb_build_array(pg_temp.s('bangla'))))) ->> 'total', '1',
    'and only those');

select public.member_scope_save('e0000000-0000-4000-8000-00000000000e', array['bbbbbbbb-0000-4000-8000-000000000002'::uuid], null);
select is((select m -> 'branch_ids' ->> 0 from jsonb_array_elements(public.members_list() -> 'members') m
           where m ->> 'user_id' = 'e0000000-0000-4000-8000-00000000000e'), 'bbbbbbbb-0000-4000-8000-000000000002',
    'the members list shows a member''s branch limit');

select * from finish();
rollback;
