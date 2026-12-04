-- Guardians and siblings (§3.1 0.9.2 item 3).
begin;
create extension if not exists pgtap with schema extensions;
select plan(16);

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
create function pg_temp.lead(p text) returns public.leads language sql as $$ select * from public.leads where id = pg_temp.s(p) $$;
grant execute on function pg_temp.lead(text) to authenticated;
select set_config('request.jwt.claims', '{"sub": "a0000000-0000-4000-8000-00000000000a", "session_id": "5e550000-0000-4000-8000-00000000000a", "role": "authenticated", "aal": "aal1"}', true);
set local role authenticated;

-- a guardian typed on the lead becomes the primary guardian
insert into k values ('l1', public.create_lead('{"name": "Ayaan", "phone": "01300000061", "guardian_name": "Rina", "guardian_phone": "01300000069", "guardian_relation": "Mother"}', '{}'));
select is(jsonb_array_length(public.lead_guardians(pg_temp.s('l1')) -> 'guardians'), 1, 'one guardian from the lead');
select ok((public.lead_guardians(pg_temp.s('l1')) -> 'guardians' -> 0 ->> 'is_primary')::boolean, 'the primary one');

-- a second guardian, then make it primary: the lead's columns follow
insert into k values ('g2', public.guardian_save(pg_temp.s('l1'), null, '{"relation": "Father", "name": "Karim", "phone": "+8801300000068", "nid": "1234567890"}'));
select is((select phone from public.lead_guardians where id = pg_temp.s('g2')), '01300000068', 'the phone is cleaned');
select is((pg_temp.lead('l1')).guardian_name, 'Rina', 'the primary stays');
select lives_ok($$select public.guardian_save(pg_temp.s('l1'), pg_temp.s('g2'), '{"relation": "Father", "name": "Karim", "phone": "01300000068", "is_primary": true}')$$,
    'make the father primary');
select is((pg_temp.lead('l1')).guardian_name, 'Karim', 'the lead shows the new primary');
select is((select count(*)::int from public.lead_guardians where lead_id = pg_temp.s('l1') and is_primary), 1, 'one primary');
select throws_ok($$select public.guardian_save(pg_temp.s('l1'), null, '{"name": "X", "nid": "123"}')$$, '22023',
    'An NID has 10, 13 or 17 digits.', 'NID length');
select throws_ok($$select public.guardian_save(pg_temp.s('l1'), null, '{"relation": "Uncle"}')$$, '22023',
    'Please enter a name or a phone number.', 'a name or a phone');

-- editing the lead's guardian fields updates the primary guardian
select lives_ok($$select public.update_lead(pg_temp.s('l1'), '{"guardian_phone": "01300000067"}'::jsonb, (pg_temp.lead('l1')).version)$$, 'edit on the lead form');
select is((select phone from public.lead_guardians where id = pg_temp.s('g2')), '01300000067', 'the primary guardian follows');

-- siblings share a guardian phone
insert into k values ('l2', public.create_lead('{"name": "Ayra", "phone": "01300000062", "guardian_name": "Rina", "guardian_phone": "01300000069"}', '{}'));
select is(public.lead_guardians(pg_temp.s('l2')) -> 'siblings' -> 0 ->> 'name', 'Ayaan', 'a sibling through the mother');
select is(jsonb_array_length(public.lead_guardians(pg_temp.s('l1')) -> 'siblings'), 1, 'and back');

-- removing the primary: the next one becomes primary
select lives_ok($$select public.guardian_delete(pg_temp.s('g2'))$$, 'removed');
select is((pg_temp.lead('l1')).guardian_name, 'Rina', 'the mother is primary again');
select is((select count(*)::int from public.lead_activity where lead_id = pg_temp.s('l1') and action like 'guardian_%'), 3,
    'the timeline has the guardian changes');

select * from finish();
rollback;
