-- An intro line for each of a lead's numbers (D224).
begin;
create extension if not exists pgtap with schema extensions;
select plan(7);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key, team_lead_id) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin', null);
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-4000-8000-00000000000a',
    'session_id', '5e550000-0000-4000-8000-00000000000a', 'role', 'authenticated', 'aal', 'aal1')::text, true);
set local role authenticated;

create temp table ids (k text primary key, id uuid);
insert into ids values ('l1', public.create_lead(
    '{"name": "Abdul Hannan", "phone": "01300001234", "phone_intro": "Principal of Badda College",
      "guardian_phone": "01300001235", "guardian_phone_intro": "Elder brother"}'));

select is((select phone_intro from public.leads where id = (select id from ids where k = 'l1')), 'Principal of Badda College',
    'a lead is added with the intro of its own number');
select is((select guardian_phone_intro from public.leads where id = (select id from ids where k = 'l1')), 'Elder brother',
    'and of the guardian''s number');
select is((public.update_lead((select id from ids where k = 'l1'), '{"alt_phone": "01300001236", "alt_phone_intro": "Office"}', 1)) ->> 'ok',
    'true', 'an intro is changed with the lead');
select is((select alt_phone_intro from public.leads where id = (select id from ids where k = 'l1')), 'Office',
    'and kept');
select throws_ok($$select public.create_lead(json_build_object('name', 'Long', 'phone', '01300001237',
    'phone_intro', repeat('x', 201))::jsonb)$$, '23514', null, 'an intro is at most 200 characters');

select is(public.leads_by_numbers(array['+8801300001234', '01300009999']) -> 0 ->> 'name', 'Abdul Hannan',
    'a number that is already a lead is found');
select is(jsonb_array_length(public.leads_by_numbers(array['01300001236', '01300009999'])), 1,
    'by its other number too, and unknown numbers are left out');

select * from finish();
rollback;
