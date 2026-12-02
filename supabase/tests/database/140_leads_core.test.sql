-- Leads core: lists, write rules, visibility, assignment, create / update / delete (spec §2.1–§2.3, §2.10, §2.15, §2.21).
begin;
create extension if not exists pgtap with schema extensions;
select plan(34);

insert into auth.users (id, email) values
    ('a0000000-0000-4000-8000-00000000000a', 'asha@test.invalid'),
    ('c0000000-0000-4000-8000-00000000000c', 'kamal@test.invalid'),
    ('d0000000-0000-4000-8000-00000000000d', 'dina@test.invalid'),
    ('e0000000-0000-4000-8000-00000000000e', 'emon@test.invalid');
insert into public.profiles (id, full_name) values ('a0000000-0000-4000-8000-00000000000a', 'Asha')
on conflict (id) do update set full_name = excluded.full_name;
insert into public.institutions (id, slug, name, status) values
    ('11111111-1111-4111-8111-111111111111', 'test-one', 'Test One', 'active'),
    ('22222222-2222-4222-8222-222222222222', 'test-two', 'Test Two', 'active');
insert into public.memberships (institution_id, user_id, role_key, team_lead_id) values
    ('11111111-1111-4111-8111-111111111111', 'a0000000-0000-4000-8000-00000000000a', 'admin', null),
    ('11111111-1111-4111-8111-111111111111', 'd0000000-0000-4000-8000-00000000000d', 'team_leader', null);
insert into public.memberships (institution_id, user_id, role_key, team_lead_id) values
    ('11111111-1111-4111-8111-111111111111', 'c0000000-0000-4000-8000-00000000000c', 'counsellor', 'd0000000-0000-4000-8000-00000000000d'),
    ('11111111-1111-4111-8111-111111111111', 'e0000000-0000-4000-8000-00000000000e', 'counsellor', null);
insert into public.session_context (session_id, user_id, institution_id) values
    ('5e550000-0000-4000-8000-00000000000a', 'a0000000-0000-4000-8000-00000000000a', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000c', 'c0000000-0000-4000-8000-00000000000c', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000d', 'd0000000-0000-4000-8000-00000000000d', '11111111-1111-4111-8111-111111111111'),
    ('5e550000-0000-4000-8000-00000000000e', 'e0000000-0000-4000-8000-00000000000e', '11111111-1111-4111-8111-111111111111');

create function pg_temp.as_user(p text) returns void language sql as $$
    select set_config('request.jwt.claims', json_build_object('sub', u, 'session_id', s, 'role', 'authenticated', 'aal', 'aal1')::text, true)
    from (values ('asha', 'a0000000-0000-4000-8000-00000000000a', '5e550000-0000-4000-8000-00000000000a'),
                 ('kamal', 'c0000000-0000-4000-8000-00000000000c', '5e550000-0000-4000-8000-00000000000c'),
                 ('dina', 'd0000000-0000-4000-8000-00000000000d', '5e550000-0000-4000-8000-00000000000d'),
                 ('emon', 'e0000000-0000-4000-8000-00000000000e', '5e550000-0000-4000-8000-00000000000e')) v(n, u, s)
    where n = p
$$;

-- Seeded lists
select is((select count(*)::int from public.pipeline_stages where institution_id = '11111111-1111-4111-8111-111111111111'), 10,
    'a new institution gets the ten stages');
select is((select count(*)::int from public.lead_sources where institution_id = '22222222-2222-4222-8222-222222222222'), 9,
    'and the nine sources');
select throws_ok($$delete from public.pipeline_stages where key = 'admitted'$$, '42501', null, 'built-in stages cannot be removed');

-- Phone rules
select is(public.normalize_bd_phone('+880 1711-000001'), '01711000001', 'a mobile is stored as 01…');
select is(public.normalize_bd_phone('02-9123456'), '029123456', 'a landline keeps its digits');
select is(public.normalize_wa_number('+44 7700 900123'), '+447700900123', 'a foreign WhatsApp number keeps its country');
select is(public.normalize_wa_number('+8801711000001'), '01711000001', 'a Bangladesh WhatsApp number becomes 01…');

-- Admin sets up a course and adds leads
select pg_temp.as_user('asha');
set local role authenticated;
select ok(public.lookup_save('courses', null, '{"name": "BBA"}') is not null, 'an admin adds a course');
select throws_ok($$select public.lookup_save('courses', null, '{"name": "CSE", "secret": 1}')$$, '22023', null, 'unknown fields are refused');
select throws_ok($$select public.create_lead('{"name": "No Course", "phone": "01711000009"}')$$, '23514', null,
    'with courses set up, a lead needs one');
create temp table ids (k text primary key, id uuid);
grant all on ids to authenticated;
insert into ids select 'bba', id from public.courses where name = 'BBA';
insert into ids values ('l1', public.create_lead('{"name": "  Rahim   Uddin ", "phone": "01711000001, 01811000002 01911000003"}',
    array[(select id from ids where k = 'bba')], '{}', '7e000000-0000-4000-8000-000000000001'));
select is((select name || '|' || phone || '|' || alt_phone || '|' || array_to_string(extra_phones, ',') from public.leads
           where id = (select id from ids where k = 'l1')), 'Rahim Uddin|01711000001|01811000002|01911000003',
    'the name is tidied and three numbers are split into phone, alt and more');
select is(public.create_lead('{"name": "Rahim Uddin", "phone": "01711000001"}', array[(select id from ids where k = 'bba')], '{}',
    '7e000000-0000-4000-8000-000000000001'), (select id from ids where k = 'l1'), 'a repeated request makes no second lead');
select is((select assigned_to from public.leads where id = (select id from ids where k = 'l1')), null,
    'an admin''s lead stays unassigned by default');
select is((select s.key from public.leads l join public.pipeline_stages s on s.id = l.stage_id where l.id = (select id from ids where k = 'l1')),
    'new', 'a new lead starts in New');
select throws_ok($$select public.create_lead('{"name": "X"}', array[(select id from ids where k = 'bba')])$$, '23514', null,
    'a lead needs a phone, WhatsApp number or username');
select throws_ok($$select public.create_lead(('{"name": "X", "phone": "01711000008", "stage_id": "'
    || (select id from public.pipeline_stages where key = 'admitted' and institution_id = '11111111-1111-4111-8111-111111111111') || '"}')::jsonb,
    array[(select id from ids where k = 'bba')])$$, '22023', null, 'Admitted is not set from the form');

-- A counsellor's own lead
select pg_temp.as_user('kamal');
insert into ids values ('l2', public.create_lead('{"name": "Karim", "phone": "01711000002"}', array[(select id from ids where k = 'bba')]));
select is((select assigned_to from public.leads where id = (select id from ids where k = 'l2')), 'c0000000-0000-4000-8000-00000000000c'::uuid,
    'a counsellor gets the leads they add');
select is((select count(*)::int from public.leads), 1, 'and sees only their own');
select throws_ok($$select public.lead_get((select id from ids where k = 'l1'))$$, 'P0002', null, 'another lead does not open');
select is((public.update_lead((select id from ids where k = 'l2'), '{"rating": "hot"}', 99)) ->> 'conflict', 'true',
    'a stale version is a conflict, not an overwrite');
select is((public.update_lead((select id from ids where k = 'l2'), ('{"rating": "hot", "source_id": "'
    || (select id from public.lead_sources where key = 'facebook' and institution_id = '11111111-1111-4111-8111-111111111111') || '"}')::jsonb,
    (select version from public.leads where id = (select id from ids where k = 'l2')))) ->> 'ok', 'true', 'the counsellor changes it');
select throws_ok($$select public.update_lead((select id from ids where k = 'l2'), ('{"source_id": "'
    || (select id from public.lead_sources where key = 'website' and institution_id = '11111111-1111-4111-8111-111111111111') || '"}')::jsonb,
    (select version from public.leads where id = (select id from ids where k = 'l2')))$$, '42501', null, 'but not its source once set');
select throws_ok($$select public.update_lead((select id from ids where k = 'l2'), '{"assigned_to": "e0000000-0000-4000-8000-00000000000e"}',
    (select version from public.leads where id = (select id from ids where k = 'l2')))$$, '42501', null, 'nor give it away');
select throws_ok($$select public.delete_leads(array[(select id from ids where k = 'l2')])$$, '42501', null, 'nor delete it');
select ok((select count(*) from public.lead_activity where lead_id = (select id from ids where k = 'l2')) >= 3,
    'created, rating and fields are on the timeline');

-- The team leader sees the team's leads, another counsellor does not
select pg_temp.as_user('dina');
select is((select count(*)::int from public.leads), 1, 'a team leader sees the team''s lead');
select pg_temp.as_user('emon');
select is((select count(*)::int from public.leads), 0, 'another counsellor sees nothing');

-- Admin: reassign, notify, delete, restore, shared mode
select pg_temp.as_user('asha');
select is((public.update_lead((select id from ids where k = 'l1'), '{"assigned_to": "e0000000-0000-4000-8000-00000000000e"}',
    (select version from public.leads where id = (select id from ids where k = 'l1')))) ->> 'ok', 'true', 'an admin gives a lead to Emon');
reset role;
select ok(exists (select 1 from public.notifications where user_id = 'e0000000-0000-4000-8000-00000000000e' and kind = 'assigned'),
    'Emon is told');
set local role authenticated;
select is(public.delete_leads(array[(select id from ids where k = 'l1')]), 1, 'an admin deletes a lead');
select is(public.delete_leads(array[(select id from ids where k = 'l1')], true), 1, 'and restores it');
reset role;
update public.app_settings set value = value where false;
insert into public.app_settings (institution_id, key, value)
values ('11111111-1111-4111-8111-111111111111', 'assignment', '{"enabled": false}');
set local role authenticated;
select pg_temp.as_user('emon');
select is((select count(*)::int from public.leads), 2, 'with assignment off everyone sees every lead');

-- Forms create leads
reset role;
select set_config('request.jwt.claims', '', true);
insert into public.public_form_entries (id, institution_id, form_key, fields, phone_norm, status)
values ('f0000000-0000-4000-8000-000000000001', '11111111-1111-4111-8111-111111111111', 'public_apply',
        '{"name": "Web Person", "phone": "01711000077"}', '01711000077', 'accepted');
select ok(private.form_entry_accepted('f0000000-0000-4000-8000-000000000001') is not null, 'an accepted form entry becomes a lead');
select is(private.form_entry_accepted('f0000000-0000-4000-8000-000000000001'),
    (select id from public.leads where phone = '01711000077'), 'the same number again adds a line, not a lead');

select * from finish();
rollback;
