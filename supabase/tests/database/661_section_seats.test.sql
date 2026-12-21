-- Seat limit per section (D295): a section may have its own seats; admitting to a full one is refused unless
-- overbooking is allowed, and the structure and the admission sheet show seats per section.
begin;
create extension if not exists pgtap with schema extensions;
select plan(9);

insert into auth.users (id, email) values ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid');
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active');
insert into public.memberships (institution_id, user_id, role_key) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'owner');
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111');
insert into public.courses (id, institution_id, name) values
    ('cccccccc-0000-4000-8000-000000000006', '11111111-1111-4111-8111-111111111111', 'Class Six');
insert into public.batches (id, institution_id, course_id, name) values
    ('dddddddd-0000-4000-8000-000000000006', '11111111-1111-4111-8111-111111111111', 'cccccccc-0000-4000-8000-000000000006', 'Main');
insert into public.batch_sections (id, institution_id, batch_id, name) values
    ('5ec00000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111', 'dddddddd-0000-4000-8000-000000000006', 'A'),
    ('5ec00000-0000-4000-8000-00000000000b', '11111111-1111-4111-8111-111111111111', 'dddddddd-0000-4000-8000-000000000006', 'B');

create temp table k (name text primary key, id uuid);
grant all on k to authenticated;
create function pg_temp.s(p text) returns uuid language sql as $$ select id from k where name = p $$;
grant execute on function pg_temp.s(text) to authenticated;

set local role authenticated;
select set_config('request.jwt.claims', json_build_object('sub', 'a0000000-0000-4000-8000-00000000000a',
    'session_id', '5e550000-0000-4000-8000-00000000000a', 'role', 'authenticated', 'aal', 'aal1')::text, true);
insert into k values ('l1', public.create_lead('{"name": "Rahim", "phone": "01300000301"}', array['cccccccc-0000-4000-8000-000000000006'::uuid]));
insert into k values ('l2', public.create_lead('{"name": "Karim", "phone": "01300000302"}', array['cccccccc-0000-4000-8000-000000000006'::uuid]));
insert into k values ('l3', public.create_lead('{"name": "Tasnim", "phone": "01300000303"}', array['cccccccc-0000-4000-8000-000000000006'::uuid]));

select lives_ok($$select public.section_set_seats('5ec00000-0000-4000-8000-00000000000a', 1)$$, 'an admin sets a section''s seats');
select throws_ok($$select public.section_set_seats('5ec00000-0000-4000-8000-00000000000a', 0)$$, '22023', null, 'zero seats is refused');
select is((select (s ->> 'seats')::int from jsonb_array_elements(public.structure_get() -> 'sections') s where s ->> 'name' = 'A'),
    1, 'the structure shows the seats');

select lives_ok($$select public.mark_admitted(pg_temp.s('l1'), 'cccccccc-0000-4000-8000-000000000006',
    'dddddddd-0000-4000-8000-000000000006', p_section_id => '5ec00000-0000-4000-8000-00000000000a')$$, 'the first seat is taken');
select is((select (s ->> 'left')::int from jsonb_array_elements(public.admission_batches('cccccccc-0000-4000-8000-000000000006') -> 0 -> 'sections') s
           where s ->> 'name' = 'A'), 0, 'the sheet shows no seat left');
select throws_ok($$select public.mark_admitted(pg_temp.s('l2'), 'cccccccc-0000-4000-8000-000000000006',
    'dddddddd-0000-4000-8000-000000000006', p_section_id => '5ec00000-0000-4000-8000-00000000000a')$$, '55000', null,
    'a full section refuses the next student');
select lives_ok($$select public.mark_admitted(pg_temp.s('l2'), 'cccccccc-0000-4000-8000-000000000006',
    'dddddddd-0000-4000-8000-000000000006', p_section_id => '5ec00000-0000-4000-8000-00000000000b')$$,
    'a section without a limit takes them');

select public.set_setting('admission', '{"allow_overbooking": true}', 0);
select lives_ok($$select public.mark_admitted(pg_temp.s('l3'), 'cccccccc-0000-4000-8000-000000000006',
    'dddddddd-0000-4000-8000-000000000006', p_section_id => '5ec00000-0000-4000-8000-00000000000a')$$,
    'with overbooking allowed the full section takes one more');

select lives_ok($$select public.section_set_seats('5ec00000-0000-4000-8000-00000000000a', null)$$, 'and the limit can be cleared');

select * from finish();
rollback;
